import Foundation

struct SessionChoice: Codable, Identifiable {
    let id: UUID
    let title: String
    var version: String?
    var signed: Bool?
    var modified: Int64?
}

extension InspectionFilter {
    func webRows(drafts: [SessionChoice], approved: [SessionChoice],
                 saved: Set<UUID>, savedApproved: Set<UUID> = [], query: String) -> [SessionChoice] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<UUID>()
        // If approval happens between requests, the read-only report wins.
        let locked = Set(approved.map(\.id))
        let editable = drafts.filter { !locked.contains($0.id) && !saved.contains($0.id) }
        // A local draft cannot substitute for a web-approved PDF.
        let reports = approved.filter { !savedApproved.contains($0.id) }
        let rows = editable.filter { row in
            self == .all || (row.signed == true) == (self == .approved)
        } + (self == .drafts ? [] : reports)
        return rows.filter { seen.insert($0.id).inserted &&
            (term.isEmpty || $0.title.localizedStandardContains(term)) }
    }
}

struct RefreshPolicy {
    private var completed: TimeInterval?
    private var online: Bool?

    mutating func networkChanged(available: Bool) -> Bool {
        defer { online = available }
        return online == false && available
    }

    mutating func finished(at time: TimeInterval) { completed = time }
    mutating func invalidate() { completed = nil }

    func wait(at time: TimeInterval) -> TimeInterval {
        guard let completed else { return 0 }
        return max(0, 300 - (time - completed))
    }
}

enum InspectionTab: String, CaseIterable {
    case all = "All", drafts = "In Progress", approved = "Completed", archived = "Archived"

    var filter: InspectionFilter {
        switch self {
        case .all, .archived: return .all
        case .drafts: return .drafts
        case .approved: return .approved
        }
    }

    func visible(_ jobs: [Inspection], hidden: Set<UUID>, query: String) -> [Inspection] {
        filter.results(in: jobs.filter { job in
            !hidden.contains(job.id) && (job.locallyArchived == true) == (self == .archived)
        }, query: query)
    }

    func remote(drafts: [SessionChoice], reports: [SessionChoice], archived: [SessionChoice],
                jobs: [Inspection], query: String) -> [SessionChoice] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if self == .archived {
            return archived.filter { term.isEmpty || $0.title.localizedStandardContains(term) }
        }
        let hidden = Set(archived.map(\.id))
        return filter.webRows(drafts: drafts, approved: reports, saved: Set(jobs.map(\.id)),
                              savedApproved: Set(jobs.filter(\.isApproved).map(\.id)), query: query)
            .filter { !hidden.contains($0.id) }
    }
}

extension Archive {
    private var archivedIndex: URL { directory.appendingPathComponent("workspace-archived.json") }

    func archivedRows() -> [SessionChoice] {
        guard let data = try? Data(contentsOf: archivedIndex) else { return [] }
        return (try? JSONDecoder().decode([SessionChoice].self, from: data)) ?? []
    }

    func cacheArchived(_ rows: [SessionChoice]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(rows).write(to: archivedIndex, options: [.atomic, .completeFileProtection])
    }
}
