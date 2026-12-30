import Foundation

enum InspectionFilter: String, CaseIterable {
    case all = "All", drafts = "Drafts", approved = "Approved"

    func results(in jobs: [Inspection], query: String) -> [Inspection] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return jobs.filter { job in
            if self != .all && job.isApproved != (self == .approved) { return false }
            if term.isEmpty { return true }
            let titles = [job.asset, job.customer, job.inspector, job.templateTitle]
            if titles.contains(where: { $0.localizedStandardContains(term) }) { return true }
            return job.profile?.fields.values.contains(where: { $0.localizedStandardContains(term) }) == true
        }.sorted { $0.date > $1.date }
    }
}

extension Inspection {
    var isApproved: Bool { reviewed && signature != nil && reviewable }

    var coverID: UUID? {
        if let cover = profile?.cover { return cover }
        for item in findings {
            if let first = item.photoIDs.first { return item.displayed(first) }
        }
        return nil
    }
}

struct InspectionSetup {
    var template = Template.general
    var checklist: Checklist?
    var asset = ""
    var customer = ""
    var inspector = ""

    private func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canStart: Bool {
        !clean(asset).isEmpty && (template == .general || !clean(inspector).isEmpty)
    }

    func makeInspection() -> Inspection? {
        guard canStart else { return nil }
        var job = Inspection(asset: clean(asset), customer: clean(customer), inspector: clean(inspector))
        job.template = template
        if template == .general { job.checklist = checklist }
        return job
    }
}

extension Archive {
    func insert(_ job: Inspection, into jobs: inout [Inspection]) throws {
        let next = [job] + jobs
        try write(next)
        jobs = next
    }
}
