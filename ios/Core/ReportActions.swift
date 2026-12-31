import Foundation

extension Archive {
    // Revisions must have independent upload keys, even for unchanged photos.
    func revision(of original: Inspection, source: Archive? = nil, convert: (Data) throws -> Data = { $0 }) throws -> Inspection {
        let origin = source ?? self
        var draft = original.approvalDraft(inspector: original.inspector)
        draft.id = UUID()
        draft.revisionOf = original.id
        draft.web = nil
        draft.assetBaseline = nil
        draft.date = Date()
        draft.asset = String(original.asset.prefix(168)) + " (revised)"
        var copies: [URL] = []
        func duplicate(_ source: UUID) throws -> UUID {
            let id = UUID()
            let data = try convert(Data(contentsOf: origin.photo(source)))
            guard !data.isEmpty else { throw SyncFailure.missing }
            try data.write(to: photo(id), options: [.atomic, .completeFileProtection])
            copies.append(photo(id))
            return id
        }
        do {
            if var profile = original.profile {
                profile.cover = try profile.cover.map(duplicate)
                profile.labels = try profile.labels.map(duplicate)
                profile.queuedVIN = nil
                profile.summary = ""
                profile.summarySource = nil
                draft.profile = profile
            }
            draft.findings = try original.findings.map { item in
                var next = item
                next.id = UUID()
                next.clips = try item.clips.map { clip in
                    let copy = VideoClip()
                    for (source, target) in [(origin.movie(clip.id), movie(copy.id)), (origin.poster(clip.id), poster(copy.id))] {
                        try FileManager.default.copyItem(at: source, to: target)
                        copies.append(target)
                    }
                    return copy
                }
                next.photoIDs = []
                next.markedCopies = nil
                for source in item.photoIDs {
                    let id = try duplicate(source)
                    next.photoIDs.append(id)
                    if let mark = item.markedCopies?[source] { next.mark(id, copy: try duplicate(mark)) }
                }
                return next
            }
            return draft
        } catch {
            for file in copies { try? FileManager.default.removeItem(at: file) }
            throw error
        }
    }

    func deleteInspection(_ id: UUID, from jobs: inout [Inspection]) throws {
        guard let job = jobs.first(where: { $0.id == id }) else { return }
        let remaining = jobs.filter { $0.id != id }
        let pending = try recover(id)
        let voice = try voiceJournal(id)
        try write(remaining)
        jobs = remaining
        let retained = Set(remaining.flatMap { ($0.profile?.files ?? []) + $0.findings.flatMap(\.requiredFiles) })
        let kept = Set(remaining.flatMap(\.findings).flatMap(\.clips).map(\.id))
        let drafts = [pending?.item, voice?.pending].compactMap { $0 }
        let all = job.findings + drafts + (voice?.changes.map(\.after) ?? [])
        for clip in all.flatMap(\.clips) where !kept.contains(clip.id) { eraseClip(clip.id) }
        let extra = job.profile?.files ?? []
        let files = extra + job.findings.flatMap(\.requiredFiles) + (pending?.item.requiredFiles ?? []) + (voice?.requiredFiles ?? [])
        for file in Set(files).subtracting(retained) { try? FileManager.default.removeItem(at: photo(file)) }
        if let copy = job.signature?.copyID { try? FileManager.default.removeItem(at: signedPDF(copy)) }
        try? clearDraft(id)
        try? FileManager.default.removeItem(at: voiceJournalURL(id))
        try? FileManager.default.removeItem(at: attemptURL(id))
    }

    var reportDirectory: URL { directory.appendingPathComponent("web-reports") }
    func cachedPDF(_ id: UUID) -> URL { reportDirectory.appendingPathComponent(id.uuidString + ".pdf") }
    private func metadata(_ id: UUID) -> URL { reportDirectory.appendingPathComponent(id.uuidString + ".json") }

    func savedReports() -> [SessionChoice] {
        let files = (try? FileManager.default.contentsOfDirectory(at: reportDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url in
            guard url.pathExtension == "json", let data = try? Data(contentsOf: url),
                  let row = try? JSONDecoder().decode(SessionChoice.self, from: data),
                  FileManager.default.fileExists(atPath: cachedPDF(row.id).path) else { return nil }
            return row
        }.sorted { $0.title < $1.title }
    }

    func cache(_ data: Data, for row: SessionChoice) throws {
        try FileManager.default.createDirectory(at: reportDirectory, withIntermediateDirectories: true)
        try data.write(to: cachedPDF(row.id), options: [.atomic, .completeFileProtection])
        try JSONEncoder().encode(row).write(to: metadata(row.id), options: [.atomic, .completeFileProtection])
    }

    func evict(_ id: UUID) {
        for file in [metadata(id), cachedPDF(id)] { try? FileManager.default.removeItem(at: file) }
    }
}
