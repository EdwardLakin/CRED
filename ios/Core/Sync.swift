import Foundation

// The inspection index is the outbox. A saved edit and its last acknowledged
// web state are always committed together in one protected atomic write.
struct WebItem: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var note: String
    var severity: Severity?
    var videos: [VideoClip]?
    var clips: [VideoClip] { videos ?? [] }
    var photos: [UUID]
    var form: Bool
    var voice: Bool
    var at: Int64
    var version: String?

    init(_ item: Finding) {
        id = item.id
        name = item.step?.rawValue ?? item.name ?? ""
        note = item.note
        severity = item.severity
        videos = item.videos
        photos = item.photoIDs.map { item.displayed($0) }
        form = item.isForm == true
        voice = item.transcript != nil
        at = Int64((item.recordedAt?.timeIntervalSince1970 ?? 0) * 1000)
    }

    func matches(_ other: Self) -> Bool {
        id == other.id && name == other.name && note == other.note &&
        severity == other.severity && clips == other.clips && photos == other.photos && form == other.form
    }

    func finding(previous: Finding?) -> Finding {
        var item = previous ?? Finding(id: id, recordedAt: Date(timeIntervalSince1970: Double(at) / 1000))
        if item.step == nil { item.name = name }
        item.clips = clips
        item.note = note
        item.severity = severity
        item.isForm = form
        let existing = WebItem(item).photos
        item.photoIDs.append(contentsOf: photos.dropFirst(existing.count))
        return item
    }
}

struct WebSnapshot: Codable, Equatable {
    let id: UUID
    var title: String
    var customer: String
    let date: Int64
    var items: [WebItem]
    var revision: String?
    var approval: SignedReceipt?
}

struct SyncMutation: Equatable {
    let item: WebItem
    let newPhotos: [UUID]
    var newVideos: [VideoClip] = []
    let version: String?
}

enum SyncFailure: LocalizedError, Equatable {
    case conflict, unsupported, missing, access, temporary, deployment, refused(String)
    var errorDescription: String? {
        switch self {
        case .conflict: return "Different edits on the phone and web. Both copies are kept. Review before retrying."
        case .unsupported: return "An existing title, order or attachment changed. Both copies are kept. Restore the previous layout to sync."
        case .missing: return "A file is missing or could not be verified. The inspection is still on this device."
        case .access: return "Sign in again with the same CRED account."
        case .temporary: return "Waiting for a connection. Changes are saved locally."
        case .deployment: return "The CRED sync service is not available on this web deployment."
        case .refused(let message): return message
        }
    }
}

extension Inspection {
    var webItems: [WebItem] { findings.map(WebItem.init) }
    var canShareReport: Bool {
        guard findings.contains(where: { !$0.clips.isEmpty }) else { return true }
        guard let copy = signature?.copyID, let approval = web?.approval else { return false }
        return copy == approval.id && !editingRevision && !needsSync
    }

    var needsSync: Bool { !editingRevision && (evidencePending || approvalPending || assetPending) }
    var evidencePending: Bool {
        guard let web else { return true }
        return web.items.count != findings.count || !zip(web.items,webItems).allSatisfy { $0.matches($1) }
    }

    func syncPlan(against remote: WebSnapshot) throws -> [SyncMutation] {
        guard remote.id == id, remote.title == asset, remote.customer == customer,
              Set(remote.items.map(\.id)).count == remote.items.count else { throw SyncFailure.conflict }
        let baseline = web?.items ?? []
        let local = webItems
        let expected = baseline.map(\.id)
        guard local.map(\.id).starts(with: expected), remote.items.map(\.id).starts(with: expected) else {
            throw SyncFailure.unsupported
        }
        let sharedOrder = local.filter { entry in remote.items.contains { $0.id == entry.id } }.map(\.id)
        guard remote.items.map(\.id).starts(with: sharedOrder), local.map(\.id).starts(with: sharedOrder) else {
            throw SyncFailure.conflict
        }
        if remote.items.count > sharedOrder.count && (isApproved || local.count > sharedOrder.count) {
            throw SyncFailure.conflict
        }
        var changes: [SyncMutation] = []
        for item in local {
            guard let other = remote.items.first(where: { $0.id == item.id }) else {
                changes.append(SyncMutation(item: item, newPhotos: item.photos, newVideos: item.clips, version: nil))
                continue
            }
            if other.matches(item) { continue } // also recovers an acknowledgement lost after a write
            guard let base = baseline.first(where: { $0.id == item.id }) else { throw SyncFailure.conflict }
            if item.matches(base) && !isApproved {
                guard other.clips.starts(with: base.clips), other.photos.starts(with: base.photos), other.form == base.form,
                      (findings.first { $0.id == item.id }?.step == nil || item.name == other.name)
                else { throw SyncFailure.unsupported }
                continue
            }
            guard other.matches(base), other.version != nil else { throw SyncFailure.conflict }
            guard item.name == base.name, item.form == base.form, item.photos.starts(with: base.photos),
                  item.clips.starts(with: base.clips), !base.photos.isEmpty || !base.clips.isEmpty || item.photos.isEmpty else { throw SyncFailure.unsupported }
            changes.append(SyncMutation(item: item, newPhotos: Array(item.photos.dropFirst(base.photos.count)),
                                        newVideos: Array(item.clips.dropFirst(base.clips.count)), version: other.version))
        }
        if !changes.isEmpty, let published = remote.approval, published != web?.approval {
            throw SyncFailure.conflict
        }
        return changes
    }

    func accepting(_ verified: WebSnapshot) throws -> Inspection {
        guard try syncPlan(against: verified).isEmpty else { throw SyncFailure.conflict }
        var result = self
        for remote in verified.items {
            let previous = findings.first { $0.id == remote.id }
            if let previous, WebItem(previous).matches(remote) { continue }
            let updated = remote.finding(previous: previous)
            guard updated.hasEvidence, !needsPhoto || !updated.photoIDs.isEmpty else { throw SyncFailure.unsupported }
            result.save(updated)
        }
        result.web = verified
        guard !result.evidencePending else { throw SyncFailure.conflict }
        return result
    }
}

extension Archive {
    func applyVerified(_ next: Inspection, replacing before: Inspection?, jobs: inout [Inspection]) throws {
        guard jobs.first(where: { $0.id == next.id }) == before, try recover(next.id) == nil else {
            throw SyncFailure.conflict
        }
        try checkFiles(next)
        var copy = jobs
        if let i = copy.firstIndex(where: { $0.id == next.id }) { copy[i] = next }
        else { copy.append(next) }
        try write(copy)
        jobs = copy
        try? FileManager.default.removeItem(at: attemptURL(next.id))
    }
}

// A crash after the server commits but before we receive the response can be
// followed by more offline edits. Adopt only rows that exactly match what this
// device attempted, never an unrelated newer web version.
extension Archive {
    func attemptURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("pending-\(id.uuidString).json")
    }

    func remember(_ job: Inspection) throws {
        try JSONEncoder().encode(job.webItems).write(to: attemptURL(job.id),
                                                    options: [.atomic, .completeFileProtection])
    }

    func recoverAcknowledgements(for job: Inspection, remote: WebSnapshot) throws -> Inspection {
        let url = attemptURL(job.id)
        guard FileManager.default.fileExists(atPath: url.path), job.id == remote.id else { return job }
        let sent = try JSONDecoder().decode([WebItem].self, from: Data(contentsOf: url))
        var known = job.web?.items ?? []
        for (offset, row) in remote.items.enumerated() {
            guard offset < sent.count, sent[offset].matches(row), offset <= known.count else { continue }
            if offset == known.count { known.append(row) }
            else if known[offset].id == row.id { known[offset] = row }
        }
        var copy = job
        var baseline = remote
        // A matching evidence row acknowledges only that row, never another
        // inspector's signature or the revision we have not yet verified.
        baseline.approval = job.web?.approval
        baseline.revision = job.web?.revision
        baseline.items = known
        copy.web = baseline
        return copy
    }
}
