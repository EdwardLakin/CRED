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

    // Keep the inspector, ink and timestamp together above the footer.
    static func approvalHeight(nameHeight: CGFloat) -> CGFloat {
        nameHeight <= 36 ? max(82, 60 + nameHeight) : 110 + nameHeight
    }

    static func breakBeforeItem(y: CGFloat, height: CGFloat, approval: CGFloat) -> Bool {
        let available: CGFloat = 734 - 155
        guard y > 155 else { return false }
        // Move the last finding with the approval only when they fit on a fresh page.
        let together = height + approval
        let required = together <= available ? together : height
        return y + required > 734
    }

    static func pixelLimit(width: CGFloat, height: CGFloat, form: Bool) -> Int {
        form ? 2400 : max(900, Int(ceil(max(width, height) * 3)))
    }

    func height(noteHeight: CGFloat) -> CGFloat {
        switch self {
        case .single: return 158
        case .collage: return 299 + max(17, noteHeight)
        case .flowing: return 0
        }
    }
}

extension Inspection {
    var exportFilename: String {
        let separators = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = asset.components(separatedBy: separators).joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        var title = ""
        for character in cleaned {
            guard title.utf8.count + character.utf8.count <= 160 else { break }
            title.append(character)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMMM d, yyyy"
        return (title.isEmpty ? "CRED " + reportNumber : title.trimmed) + " – " + formatter.string(from: date) + ".pdf"
    }

    var reportNumber: String { String(id.uuidString.prefix(8)) }
    var reportBrand: String { business?.title ?? "CRED" }
}
