import Foundation

struct ReportDesign: Codable, Equatable {
    enum Theme: String, Codable, CaseIterable { case classic = "Classic", modern = "Modern", minimal = "Minimal" }
    enum Layout: String, Codable, CaseIterable { case grid = "Grid", featured = "Featured", stacked = "Stacked" }
    var theme = Theme.modern
    var accent = "#145BFF"
    var layout = Layout.featured
    var columns = 2
    var fullWidth = true
    var timestamps = true
    var markup = true
    var header = ""
    var footer = "Prepared with CRED"
    var pageNumbers = true
    var signatureLeft = true

    func rows(_ item: Finding) -> [PhotoRow] {
        let ids = item.photoIDs
        guard item.isForm != true, !ids.isEmpty else { return item.reportRows }
        if ids.count == 1 { return [PhotoRow(ids: ids, height: 246)] }
        if layout == .stacked { return ids.map { PhotoRow(ids: [$0], height: 220) } }
        let count = max(1, min(3, columns))
        let featured = layout == .featured
        var rows = featured ? [PhotoRow(ids: [ids[0]], height: 180)] : []
        for start in stride(from: featured ? 1 : 0, to: ids.count, by: count) {
            let group = Array(ids[start..<min(start + count, ids.count)])
            rows.append(PhotoRow(ids: group, height: group.count == 3 ? 116 : 158))
        }
        return rows
    }
}

extension Preferences {
    func design(for key: String) -> ReportDesign? { designs?[key] ?? designs?["default"] }
    func applyingDefaults(to job: inout Inspection) {
        job.business = business
        let key = job.checklist?.id.uuidString.lowercased() ?? (job.kind == .forklift ? "forklift" : "general")
        job.design = design(for: key)
    }
}
