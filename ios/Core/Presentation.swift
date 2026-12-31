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
        let video = clips.count == 1 ? "1 video" : "\(clips.count) videos"
        if n == 0 { return clips.isEmpty ? "Note" : video }
        let unit = isForm == true ? "page" : "photo"
        return "\(n) \(unit)" + (n == 1 ? "" : "s") + (clips.isEmpty ? "" : " · " + video)
    }
}

extension Inspection {
    var reviewLabel: String {
        "Review \(findings.count) " + (findings.count == 1 ? "item" : "items")
    }
}

extension Inspection {
    var itemSummary: String {
        let n = findings.count
        let photos = findings.filter { $0.isForm != true }.reduce(0) { $0 + $1.photoIDs.count }
        let pages = findings.filter { $0.isForm == true }.reduce(0) { $0 + $1.photoIDs.count }
        var parts = ["\(n) item" + (n == 1 ? "" : "s"), "\(photos) photo" + (photos == 1 ? "" : "s")]
        let videos = findings.reduce(0) { $0 + $1.clips.count }
        if videos > 0 { parts.append("\(videos) video" + (videos == 1 ? "" : "s")) }
        if pages > 0 { parts.append("\(pages) form page" + (pages == 1 ? "" : "s")) }
        return parts.joined(separator: " · ")
    }

    var readyForApproval: Bool {
        !asset.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photosComplete && missing.isEmpty &&
        !findings.isEmpty && findings.allSatisfy(\.hasEvidence)
    }
}

enum SaveState: Equatable {
    case local, revision, pending, synced, signed, attention

    func isVisibleOnDashboard(for job: Inspection) -> Bool {
        self != .synced || job.isApproved || !job.findings.isEmpty
    }

    init(job: Inspection, connected: Bool, problem: Bool) {
        if !connected { self = .local }
        else if problem { self = .attention }
        else if job.editingRevision { self = .revision }
        else if job.needsSync { self = .pending }
        else if job.signature?.copyID != nil && job.isApproved { self = .signed }
        else { self = .synced }
    }

    var text: String {
        switch self {
        case .revision: return "On this iPhone · Syncs after approval"
        case .local: return "Saved on device"
        case .pending: return "Saved on device · Pending sync"
        case .synced: return "Evidence synced"
        case .signed: return "Signed PDF synced"
        case .attention: return "Check sync"
        }
    }

    var icon: String {
        switch self {
        case .local, .revision: return "iphone"
        case .pending: return "clock"
        case .attention: return "exclamationmark.triangle"
        case .signed, .synced: return "checkmark.circle.fill"
        }
    }
}
