import Foundation

enum ReportLayout: Equatable {
    case single, collage, flowing

    static func layout(for item: Finding, titleHeight: CGFloat, noteHeight: CGFloat) -> Self {
        guard item.isForm != true, titleHeight <= 24 else { return .flowing }
        switch item.photoIDs.count {
        case 1 where noteHeight <= 72: return .single
        case 3 where noteHeight <= 145: return .collage
        default: return .flowing
        }
    }

    func height(noteHeight: CGFloat) -> CGFloat {
        switch self {
        case .single: return 166
        case .collage: return 299 + max(17, noteHeight)
        case .flowing: return 0
        }
    }
}

extension Inspection {
    var reportNumber: String { String(id.uuidString.prefix(8)) }
    var reportBrand: String { business?.title ?? "CRED" }
}
