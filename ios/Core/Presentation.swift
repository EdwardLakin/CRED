import Foundation

enum ReportStage: String, CaseIterable {
    case capture = "Capture", review = "Review", approve = "Approve", export = "Export"
    var position: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

extension Finding {
    var displayTitle: String {
        if let step { return step.rawValue }
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        if isForm == true { return "Scanned form" }
        let first = note.split(whereSeparator: { $0.isNewline }).first.map(String.init) ?? ""
        if !first.isEmpty { return String(first.prefix(48)) + (first.count > 48 ? "…" : "") }
        return "Untitled item"
    }
    var reportRows: [PhotoRow] {
        isForm == true ? photoIDs.map { PhotoRow(ids: [$0], height: 540) } : PhotoRow.layout(photoIDs)
    }
    var countLabel: String {
        let n = photoIDs.count
        if n == 0 { return "Note" }
        let unit = isForm == true ? "page" : "photo"
        return "\(n) \(unit)" + (n == 1 ? "" : "s")
    }
}

extension Inspection {
    var reviewLabel: String {
        "Review \(findings.count) " + (findings.count == 1 ? "item" : "items")
    }
}
