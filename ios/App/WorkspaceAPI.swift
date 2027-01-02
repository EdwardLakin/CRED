import Foundation
import WebKit
import UIKit
import PDFKit
import CryptoKit

struct LinkedWorkspace: Codable, Equatable {
    let organizationID: UUID
    let userID: UUID
    let name: String
    var scope: AccountScope { AccountScope(organizationID: organizationID, userID: userID) }
}

private struct PhotoUpload: Codable {
    let id: UUID
    let size: Int
    let digest: String
    var video: Bool? = nil
}

private struct SyncRequest: Encodable {
    let op: String
    var supportsVideo: Bool = true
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
    var approval: SignedReceipt?
    var baseID: UUID?
    var assetVersion: UUID?
}

private struct ReceiptResponse: Decodable {
    let approval: SignedReceipt?
    let pdf: URL?
    let ink: URL?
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
        config.timeoutIntervalForResource = 180
        session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    private func call<T: Decodable>(_ payload: SyncRequest) async throws -> T {
        var body = payload
        body.userID = account?.userID
        body.organizationID = account?.organizationID
        let data = try await authenticated("api/ios/v1/sync", body: JSONEncoder().encode(body), timeout: body.op == "read" ? 20 : 60)
        return try JSONDecoder().decode(T.self, from: data)
    }

    func webReport(_ id: UUID) async throws -> PDFDocument {
        guard let account, try await identity().scope == account.scope,
              let row = try await list(approved: true).first(where: { $0.id == id }) else { throw SyncFailure.access }
        let data = try await authenticated("api/dashboard/sessions/\(id.uuidString.lowercased())/report-pdf")
        guard let pdf = PDFDocument(data: data), pdf.pageCount > 0 else { throw SyncFailure.missing }
        try Task.checkCancellation()
        try account.scope.archive(under: deviceArchive.directory).cache(data, for: row)
        return pdf
    }

    func archivedSessions() async throws -> [SessionChoice] {
        let response: [String:[SessionChoice]] = try await call(SyncRequest(op: "archived"))
        guard let rows = response["sessions"] else { throw SyncFailure.temporary }
        return rows
    }

    func setArchived(_ archived: Bool, row: SessionChoice) async throws {
        guard let version = row.version else { throw SyncFailure.conflict }
        let ack: [String:Bool] = try await call(SyncRequest(op: archived ? "archive" : "restore",
                                                         session: row.id, version: version))
        guard ack["archived"] == archived else { throw SyncFailure.conflict }
    }

    func deleteReport(_ row: SessionChoice) async throws {
        let ack: [String:Bool] = try await call(SyncRequest(op: "delete", session: row.id, version: row.version))
        guard ack["deleted"] == true else { throw SyncFailure.conflict }
    }

    func revision(_ id: UUID, archive: Archive, preferences: Preferences) async throws -> Inspection {
        guard let account, archive.directory == account.scope.archive(under: deviceArchive.directory).directory
        else { throw SyncFailure.access }
        let source: WebSnapshot = try await call(SyncRequest(op: "revision", session: id))
        guard source.id == id, !source.items.isEmpty else { throw SyncFailure.conflict }
        var job = Inspection(id: id, asset: source.title, customer: source.customer, inspector: preferences.inspector)
        job.findings = source.items.map { $0.finding(previous: nil) }
        preferences.applyingDefaults(to: &job)
        let staging = Archive(directory: archive.directory.appendingPathComponent(UUID().uuidString))
        try FileManager.default.createDirectory(at: staging.directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging.directory) }
        for photo in Set(source.items.flatMap(\.photos)) {
            try Task.checkCancellation()
            try await download(photo, job: id, archive: staging)
        }
        try Task.checkCancellation()
        for clip in job.findings.flatMap(\.clips) {
            try await download(clip.id, job: id, archive: staging, video: true)
        }
        job = try await syncAssets(job, archive: staging, readOnly: true)
        return try archive.revision(of: job, source: staging) { data in
            if data.starts(with: [0xff,0xd8]) { return data }
            guard let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.95) else { throw SyncFailure.missing }
            return jpeg
        }
    }

    private func authenticated(_ path: String, body: Data? = nil, timeout: TimeInterval = 60) async throws -> Data {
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
        var request = URLRequest(url: Self.site.appendingPathComponent(path))
        request.httpMethod = body == nil ? "GET" : "POST"
        request.allHTTPHeaderFields = HTTPCookie.requestHeaderFields(with: cookies)
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        request.setValue("1", forHTTPHeaderField: "X-CRED-iOS")
        request.httpBody = body
        request.timeoutInterval = timeout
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
        case 200: return bytes
        case 401: throw SyncFailure.access
        case 300..<400, 404, 405: throw SyncFailure.deployment
        case 500...599, 429: throw SyncFailure.temporary
        default:
            let problem = try? JSONDecoder().decode([String:String].self, from: bytes)
            throw SyncFailure.refused(problem?["error"] ?? "Web sync paused.")
        }
    }

    func reportAllowance() async -> ReportAllowance? {
        guard let account,
              let bytes = try? await authenticated("api/billing/entitlement", timeout: 5),
              let usage = try? JSONDecoder().decode(ReportAllowance.self, from: bytes),
              usage.matches(user: account.userID, organization: account.organizationID) else { return nil }
        return usage
    }

    func identity() async throws -> LinkedWorkspace { try await call(SyncRequest(op: "identity")) }

    func list(approved: Bool = false) async throws -> [SessionChoice] {
        let response: [String:[SessionChoice]] = try await call(SyncRequest(op: approved ? "finals" : "list"))
        return response["sessions"] ?? []
    }

    func read(_ id: UUID) async throws -> WebSnapshot {
        try await call(SyncRequest(op: "read", session: id))
    }

    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func upload(_ id: UUID, job: UUID, archive: Archive, video: Bool = false) async throws -> PhotoUpload {
        let url = video ? archive.movie(id) : archive.photo(id)
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !data.isEmpty else { throw SyncFailure.missing }
        let file = PhotoUpload(id: id, size: data.count, digest: digest(data), video: video ? true : nil)
        let ticket: Transfer = try await call(SyncRequest(op: video ? "videoUpload" : "upload", session: job, file: file))
        if ticket.exists != true {
            guard let signed = ticket.url, signed.scheme == "https" else { throw SyncFailure.missing }
            var request = URLRequest(url: signed)
            request.httpMethod = "PUT"
            request.setValue(video ? "video/mp4" : "image/jpeg", forHTTPHeaderField: "Content-Type")
            request.setValue("false", forHTTPHeaderField: "x-upsert")
            let (_, response) = try await session.upload(for: request, fromFile: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
            else { throw SyncFailure.temporary }
        }
        return file
    }

    private func download(_ id: UUID, job: UUID, archive: Archive, video: Bool = false) async throws {
        let ticket: Transfer = try await call(SyncRequest(op: "download", session: job, photo: id))
        guard let url = ticket.url, url.scheme == "https", let size = ticket.size,
              size > 0, size <= 50 * 1024 * 1024 else { throw SyncFailure.missing }
        let target = video ? archive.movie(id) : archive.photo(id)
        if video && (ticket.digest == nil || size > VideoClip.maxBytes) { throw SyncFailure.missing }
        if let existing = try? Data(contentsOf: target), let hash = ticket.digest,
           existing.count == size, digest(existing) == hash {
            if video { try await ClipCodec.poster(id, archive) }
            return
        }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count == size,
              ticket.digest.map({ digest(data) == $0 }) ?? true, video || UIImage(data: data) != nil
        else { throw SyncFailure.missing }
        if FileManager.default.fileExists(atPath: target.path) {
            guard try Data(contentsOf: target) == data else { throw SyncFailure.conflict }
        } else {
            try data.write(to: target, options: [.atomic, .completeFileProtection])
        }
        if video { try await ClipCodec.poster(id, archive) }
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
            for clip in change.newVideos {
                files.append(try await upload(clip.id, job: job.id, archive: archive, video: true))
            }
            let result: [String:Bool] = try await call(SyncRequest(op: change.item.clips.isEmpty ? "put" : "videoPut", session: job.id,
                files: files, value: change.item, version: change.version))
            guard result["ok"] == true else { throw SyncFailure.conflict }
        }
        if !mutations.isEmpty { remote = try await read(job.id) }
        var next = try prepared.accepting(remote)
        let local = Set(job.webItems.flatMap(\.photos))
        for id in remote.items.flatMap(\.photos) where !local.contains(id) || !FileManager.default.fileExists(atPath: archive.photo(id).path) {
            try await download(id, job: job.id, archive: archive)
        }
        let knownClips = Set(job.findings.flatMap(\.clips).map(\.id))
        for clip in next.findings.flatMap(\.clips) where !knownClips.contains(clip.id) ||
            !FileManager.default.fileExists(atPath: archive.movie(clip.id).path) ||
            !FileManager.default.fileExists(atPath: archive.poster(clip.id).path) {
            try await download(clip.id, job: job.id, archive: archive, video: true)
        }
        try archive.checkFiles(next)
        next = try await syncAssets(next, archive: archive)
        var prior = next
        prior.web = job.web
        let action = try prior.approvalTransfer(remote: remote)
        switch action {
        case .publish:
            guard let signature = job.signature, let id = signature.copyID,
                  let revision = remote.revision else { throw SyncFailure.conflict }
            let pdf = try Data(contentsOf: archive.signedPDF(id), options: .mappedIfSafe)
            let approval = SignedReceipt(id: id, revision: revision, signer: job.inspector,
                signedAt: Int64(signature.date.timeIntervalSince1970 * 1000),
                pdfHash: digest(pdf), inkHash: digest(signature.image), pdfSize: pdf.count, inkSize: signature.image.count)
            let tickets: ReceiptResponse = try await call(SyncRequest(op: "prepare", session: job.id,
                approval: approval, baseID: job.web?.approval?.id, assetVersion: next.assetBaseline?.version))
            if tickets.approval == nil {
                try await sendSigned(tickets.pdf, data: pdf, type: "application/pdf")
                try await sendSigned(tickets.ink, data: signature.image, type: "image/png")
                let ack: ReceiptResponse = try await call(SyncRequest(op: "approve", session: job.id,
                    approval: approval, baseID: job.web?.approval?.id, assetVersion: next.assetBaseline?.version))
                guard ack.approval == approval else { throw SyncFailure.conflict }
            } else if tickets.approval != approval { throw SyncFailure.conflict }
            next.web?.approval = approval
        case .restore(let approval):
            let links: ReceiptResponse = try await call(SyncRequest(op: "retrieve", session: job.id, approval: approval))
            guard links.approval == approval else { throw SyncFailure.conflict }
            let pdf = try await signedData(links.pdf, size: approval.pdfSize, hash: approval.pdfHash)
            let ink = try await signedData(links.ink, size: approval.inkSize, hash: approval.inkHash)
            guard UIImage(data: ink) != nil, PDFDocument(data: pdf) != nil else { throw SyncFailure.missing }
            try next.restoreApproval(approval, ink: ink)
            try pdf.write(to: archive.signedPDF(approval.id), options: [.atomic, .completeFileProtection])
        case .none:
            if let receipt = remote.approval, job.signature?.copyID == receipt.id {
                guard let ink = job.signature?.image, digest(ink) == receipt.inkHash else { throw SyncFailure.conflict }
                let url = archive.signedPDF(receipt.id)
                if FileManager.default.fileExists(atPath: url.path) {
                    let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
                    guard digest(bytes) == receipt.pdfHash else { throw SyncFailure.conflict }
                } else {
                    let links: ReceiptResponse = try await call(SyncRequest(op: "retrieve", session: job.id, approval: receipt))
                    guard links.approval == receipt else { throw SyncFailure.conflict }
                    let bytes = try await signedData(links.pdf, size: receipt.pdfSize, hash: receipt.pdfHash)
                    guard PDFDocument(data: bytes) != nil else { throw SyncFailure.missing }
                    try bytes.write(to: url, options: [.atomic, .completeFileProtection])
                }
            }
        }
        return next
    }

    private func sendSigned(_ url: URL?, data: Data, type: String) async throws {
        guard let url else { return } // Already staged before an interrupted commit.
        guard url.scheme == "https" else { throw SyncFailure.access }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        request.setValue("false", forHTTPHeaderField: "x-upsert")
        let (_, response) = try await session.upload(for: request, from: data)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
        else { throw SyncFailure.temporary }
    }

    private func signedData(_ url: URL?, size: Int, hash: String) async throws -> Data {
        guard let url, url.scheme == "https" else { throw SyncFailure.access }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count == size,
              digest(data) == hash else { throw SyncFailure.missing }
        return data
    }
}

private struct SettingsRequest: Encodable {
    let userID: UUID
    let organizationID: UUID
    let revision: String?
    let value: SharedSettings?
}

extension WorkspaceAPI {
    func settings(replacing snapshot: SettingsSnapshot? = nil, with value: SharedSettings? = nil) async throws -> SettingsSnapshot {
        guard let account else { throw SyncFailure.access }
        let request = SettingsRequest(userID: account.userID, organizationID: account.organizationID,
                                      revision: snapshot?.revision, value: value)
        let bytes = try await authenticated("api/ios/v1/preferences", body: JSONEncoder().encode(request))
        let result = try JSONDecoder().decode(SettingsSnapshot.self, from: bytes)
        if let logo = result.value.business.logo, UIImage(data: logo) == nil { throw SettingsError.logo }
        return result
    }
}

private struct AssetRequest: Encodable {
    let op: String
    let session: UUID
    let organizationID: UUID
    let userID: UUID
    var version: UUID?
    var receipt: UUID?
    var file: PhotoUpload?
    var value: CloudValue?
}
private struct CloudValue: Codable {
    let inspector: String
    let profile: AssetProfile?
    let files: [PhotoUpload]
}
private struct AssetResponse: Decodable {
    var version: UUID?
    var value: CloudValue?
    var links: [String: URL]?
    var url: URL?
    var exists: Bool?
}

extension WorkspaceAPI {
    private func assetCall(_ request: AssetRequest) async throws -> AssetResponse {
        let bytes = try await authenticated("api/inspection-assets", body: JSONEncoder().encode(request), timeout: 100)
        return try JSONDecoder().decode(AssetResponse.self, from: bytes)
    }

    private func syncAssets(_ job: Inspection, archive: Archive, readOnly: Bool = false) async throws -> Inspection {
        guard let account else { throw SyncFailure.access }
        let link = AssetRequest(op: "read", session: job.id, organizationID: account.organizationID, userID: account.userID)
        var query = link
        if (job.profile?.files ?? []).allSatisfy({ FileManager.default.fileExists(atPath: archive.photo($0).path) }) {
            query.version = job.assetBaseline?.version
        }
        let remote = try await assetCall(query)
        var next = job
        if let value = remote.value {
            next.profile = value.profile
            next.inspector = value.inspector
        }
        let direction = try job.assetDirection(version: remote.version, details: remote.value == nil ? nil : CloudDetails(next))
        if direction == .send {
            guard !readOnly else { throw SyncFailure.conflict }
            var change = AssetRequest(op: "save", session: job.id, organizationID: account.organizationID,
                userID: account.userID, version: remote.version, receipt: job.web?.approval?.id)
            var files = [PhotoUpload]()
            for id in job.profile?.files ?? [] {
                try Task.checkCancellation()
                if let known = remote.value?.files.first(where: { $0.id == id }) {
                    files.append(known)
                    continue
                }
                let bytes = try Data(contentsOf: archive.photo(id), options: .mappedIfSafe)
                let file = PhotoUpload(id: id, size: bytes.count, digest: digest(bytes))
                let ticket = try await assetCall(AssetRequest(op: "upload", session: job.id, organizationID: account.organizationID,
                    userID: account.userID, version: remote.version, receipt: change.receipt, file: file))
                guard ticket.exists == true || ticket.url != nil else { throw SyncFailure.missing }
                try await sendSigned(ticket.url, data: bytes, type: "image/jpeg")
                files.append(file)
            }
            let details = CloudDetails(job)
            change.value = CloudValue(inspector: details.inspector, profile: details.profile, files: files)
            let saved = try await assetCall(change)
            guard let version = saved.version else { throw SyncFailure.conflict }
            next = job
            next.assetBaseline = AssetBaseline(version: version, details: details)
            return next
        }
        guard let value = remote.value, let version = remote.version else { return job }
        let ids = value.profile?.files ?? []
        guard ids.count == value.files.count, Set(ids) == Set(value.files.map(\.id)),
              Set(ids).isDisjoint(with: job.findings.flatMap(\.requiredFiles)) else { throw SyncFailure.conflict }
        for file in value.files {
            let url = archive.photo(file.id)
            if FileManager.default.fileExists(atPath: url.path) {
                if job.assetBaseline?.version != version {
                    let existing = try Data(contentsOf: url, options: .mappedIfSafe)
                    guard digest(existing) == file.digest else { throw SyncFailure.conflict }
                }
                continue
            }
            let data = try await signedData(remote.links?[file.id.uuidString.lowercased()], size: file.size, hash: file.digest)
            guard UIImage(data: data) != nil else { throw SyncFailure.missing }
            try Task.checkCancellation()
            try data.write(to: url, options: [.withoutOverwriting, .completeFileProtection])
        }
        if direction == .keep { next = job }
        next.assetBaseline = AssetBaseline(version: version, details: CloudDetails(next))
        return next
    }
}
