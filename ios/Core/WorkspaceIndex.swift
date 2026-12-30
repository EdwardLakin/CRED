import Foundation

struct SessionChoice: Codable, Identifiable {
    let id: UUID
    let title: String
    var version: String?
    var signed: Bool?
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
