import Foundation
import WebKit
import UIKit
import CryptoKit

struct LinkedWorkspace: Codable, Equatable {
    let organizationID: UUID
    let userID: UUID
    let name: String
    var scope: AccountScope { AccountScope(organizationID: organizationID, userID: userID) }
}

struct SessionChoice: Codable, Identifiable {
    let id: UUID
    let title: String
}

private struct PhotoUpload: Encodable {
    let id: UUID
    let size: Int
    let digest: String
}

private struct SyncRequest: Encodable {
    let op: String
    var userID: UUID?
    var organizationID: UUID?
    var session: UUID?
    var title: String?
    var customer: String?
    var date: Int64?
    var photo: UUID?
    var file: PhotoUpload?
    var files: [PhotoUpload]?
    var value: WebItem?
    var version: String?
}

private struct Transfer: Decodable {
    let url: URL?
    let exists: Bool?
    let size: Int?
    let digest: String?
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

// Only the first-party API receives the web sign-in cookies. Signed object URLs
// are short lived, never persisted and use a separate cookieless request.
@MainActor
final class WorkspaceAPI {
    nonisolated static let site = URL(string: "https://cred.profixiq.com")!
    private let session: URLSession
    let account: LinkedWorkspace?

    init(_ account: LinkedWorkspace?) {
        self.account = account
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 60
        session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    private func call<T: Decodable>(_ payload: SyncRequest) async throws -> T {
        try Task.checkCancellation()
        let store = WKWebsiteDataStore.default().httpCookieStore
        let storedCookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            store.getAllCookies { continuation.resume(returning: $0) }
        }
        let cookies = storedCookies.filter {
            ["cred.profixiq.com", ".cred.profixiq.com", ".profixiq.com"].contains($0.domain)
            && $0.path == "/" && $0.name.hasPrefix("sb-")
        }
        guard !cookies.isEmpty else { throw SyncFailure.access }
        var body = payload
        body.userID = account?.userID
        body.organizationID = account?.organizationID
        var request = URLRequest(url: Self.site.appendingPathComponent("api/ios/v1/sync"))
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = HTTPCookie.requestHeaderFields(with: cookies)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "X-CRED-iOS")
        request.httpBody = try JSONEncoder().encode(body)
        let (bytes, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw SyncFailure.temporary }
        if let fields = http.allHeaderFields as? [String:String] {
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: Self.site)
                where cookie.name.hasPrefix("sb-") {
                await store.setCookie(cookie)
            }
        }
        switch http.statusCode {
        case 200: return try JSONDecoder().decode(T.self, from: bytes)
        case 401: throw SyncFailure.access
        case 300..<400, 404, 405: throw SyncFailure.deployment
        case 500...599, 429: throw SyncFailure.temporary
        default:
            let problem = try? JSONDecoder().decode([String:String].self, from: bytes)
            throw SyncFailure.refused(problem?["error"] ?? "Web sync paused.")
        }
    }

    func identity() async throws -> LinkedWorkspace { try await call(SyncRequest(op: "identity")) }

    func list() async throws -> [SessionChoice] {
        let response: [String:[SessionChoice]] = try await call(SyncRequest(op: "list"))
        return response["sessions"] ?? []
    }

    func read(_ id: UUID) async throws -> WebSnapshot {
        try await call(SyncRequest(op: "read", session: id))
    }

    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func upload(_ id: UUID, job: UUID, archive: Archive) async throws -> PhotoUpload {
        let url = archive.photo(id)
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !data.isEmpty else { throw SyncFailure.missing }
        let file = PhotoUpload(id: id, size: data.count, digest: digest(data))
        let ticket: Transfer = try await call(SyncRequest(op: "upload", session: job, file: file))
        if ticket.exists != true {
            guard let signed = ticket.url, signed.scheme == "https" else { throw SyncFailure.missing }
            var request = URLRequest(url: signed)
            request.httpMethod = "PUT"
            request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
            request.setValue("false", forHTTPHeaderField: "x-upsert")
            let (_, response) = try await session.upload(for: request, fromFile: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
            else { throw SyncFailure.temporary }
        }
        return file
    }

    private func download(_ id: UUID, job: UUID, archive: Archive) async throws {
        let ticket: Transfer = try await call(SyncRequest(op: "download", session: job, photo: id))
        guard let url = ticket.url, url.scheme == "https", let size = ticket.size,
              size > 0, size <= 50 * 1024 * 1024 else { throw SyncFailure.missing }
        let target = archive.photo(id)
        if let existing = try? Data(contentsOf: target), let hash = ticket.digest,
           existing.count == size, digest(existing) == hash { return }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count == size,
              ticket.digest.map({ digest(data) == $0 }) ?? true, UIImage(data: data) != nil
        else { throw SyncFailure.missing }
        if FileManager.default.fileExists(atPath: target.path) {
            guard try Data(contentsOf: target) == data else { throw SyncFailure.conflict }
        } else {
            try data.write(to: target, options: [.atomic, .completeFileProtection])
        }
    }

    func reconcile(_ job: Inspection, archive: Archive, importing: WebSnapshot? = nil) async throws -> Inspection {
        guard let account, archive.directory == account.scope.archive(under: deviceArchive.directory).directory
        else { throw SyncFailure.access }
        try FileManager.default.createDirectory(at: archive.directory, withIntermediateDirectories: true)
        var remote: WebSnapshot
        if let importing { remote = importing }
        else if job.web == nil {
            remote = try await call(SyncRequest(op: "open", session: job.id, title: job.asset,
                customer: job.customer, date: Int64(job.date.timeIntervalSince1970 * 1000)))
        } else { remote = try await read(job.id) }
        let prepared = try archive.recoverAcknowledgements(for: job, remote: remote)
        let mutations = try prepared.syncPlan(against: remote)
        if !mutations.isEmpty {
            try archive.checkFiles(job)
            try Task.checkCancellation()
            try archive.remember(job)
        }
        for change in mutations {
            var files: [PhotoUpload] = []
            for id in change.newPhotos { files.append(try await upload(id, job: job.id, archive: archive)) }
            let result: [String:Bool] = try await call(SyncRequest(op: "put", session: job.id,
                files: files, value: change.item, version: change.version))
            guard result["ok"] == true else { throw SyncFailure.conflict }
        }
        if !mutations.isEmpty { remote = try await read(job.id) }
        let next = try prepared.accepting(remote)
        let local = Set(job.webItems.flatMap(\.photos))
        for id in remote.items.flatMap(\.photos) where !local.contains(id) || !FileManager.default.fileExists(atPath: archive.photo(id).path) {
            try await download(id, job: job.id, archive: archive)
        }
        try archive.checkFiles(next)
        return next
    }
}
