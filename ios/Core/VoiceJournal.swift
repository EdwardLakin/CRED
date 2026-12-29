import Foundation

// Only voiced finding deltas are available after first device unlock. The
// full inspection index, photos, signatures and manual drafts remain protected
// while locked. No audio or ambient transcript is persisted.
struct VoiceJournal: Codable, Equatable {
    struct Change: Codable, Equatable {
        let before: Finding?
        var after: Finding
    }
    let inspectionID: UUID
    var pending: Finding?
    var changes: [Change] = []
    var isEmpty: Bool { pending == nil && changes.isEmpty }
    var requiredFiles: [UUID] { (pending?.requiredFiles ?? []) + changes.flatMap { $0.after.requiredFiles } }

    mutating func confirm(in inspection: Inspection) throws {
        guard let draft = pending, draft.hasEvidence, !inspection.isApproved,
              !inspection.needsPhoto || !draft.photoIDs.isEmpty else { throw CocoaError(.fileWriteUnknown) }
        var next = try projected(inspection)
        next.save(draft)
        guard let saved = next.findings.first(where: { $0.id == draft.id }) else { throw CocoaError(.fileWriteUnknown) }
        if let i = changes.firstIndex(where: { $0.after.id == saved.id }) { changes[i].after = saved }
        else { changes.append(Change(before: inspection.findings.first(where: { $0.id == saved.id }), after: saved)) }
        pending = nil
    }

    func projected(_ inspection: Inspection) throws -> Inspection {
        guard inspection.id == inspectionID else { throw CocoaError(.fileReadCorruptFile) }
        var next = inspection
        for change in changes {
            let current = next.findings.first { $0.id == change.after.id }
            if current == change.after { continue }
            guard !next.isApproved, current == change.before else { throw SyncFailure.conflict }
            next.save(change.after)
            guard next.findings.contains(change.after) else { throw SyncFailure.conflict }
        }
        return next
    }
}

extension Archive {
    func voiceJournalURL(_ id: UUID) -> URL { directory.appendingPathComponent("voice-\(id.uuidString).json") }
    func voiceJournal(_ id: UUID) throws -> VoiceJournal? {
        let url = voiceJournalURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let journal = try JSONDecoder().decode(VoiceJournal.self, from: Data(contentsOf: url))
        guard journal.inspectionID == id else { throw CocoaError(.fileReadCorruptFile) }
        return journal
    }
    func writeVoiceJournal(_ journal: VoiceJournal) throws {
        let url = voiceJournalURL(journal.inspectionID)
        if journal.isEmpty {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        } else {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(journal).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
    func flushVoiceJournal(_ id: UUID, jobs: inout [Inspection]) throws {
        guard var journal = try voiceJournal(id), !journal.changes.isEmpty,
              let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        let next = try journal.projected(jobs[index])
        try checkFiles(next)
        var copy = jobs
        copy[index] = next
        try write(copy)
        jobs = copy
        journal.changes = []
        try writeVoiceJournal(journal)
    }
}
