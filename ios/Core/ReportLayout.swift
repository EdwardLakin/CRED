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
        let cleaned = reportTitle.components(separatedBy: separators).joined(separator: " ")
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

extension Inspection {
    // Keep the stored sync title intact. The structured address takes priority on paper.
    var reportTitle: String {
        guard let profile, profile.property, let address = profile.fields["Address"]?.trimmed,
              !address.isEmpty else { return asset }
        return address
    }

    var reportPurpose: String {
        if let purpose = profile?.fields["Purpose"]?.trimmed, !purpose.isEmpty { return purpose }
        guard let profile else { return templateTitle }
        let type = profile.kind.trimmed
        if type.count > 36 { return profile.property ? "Property inspection" : templateTitle }
        return type.lowercased().contains("inspection") ? type : type + " inspection"
    }

    var includesIndex: Bool {
        if let profile { return !profile.compact }
        return findings.count >= 4
    }
}

extension Finding {
    // Only separate an explicit, nonempty instruction on its own line.
    // The stored note and its cloud representation never change during rendering.
    var reportSections: (observation: String, action: String) {
        let marker = "\nSuggested next step: "
        guard let range = note.range(of: marker, options: [.caseInsensitive, .backwards]) else { return (note, "") }
        let next = String(note[range.upperBound...]).trimmed
        guard !next.isEmpty, !next.contains("\n") else { return (note, "") }
        return (String(note[..<range.lowerBound]), next)
    }

    var reportArea: String {
        guard let line = note.split(separator: "\n").first, line.hasPrefix("Area: ") else { return "" }
        return String(line.dropFirst(6)).trimmed
    }

    func reportHeading(_ number: Int) -> String {
        if step != nil || name?.trimmed.isEmpty == false || isForm == true { return displayTitle }
        let lines = reportSections.observation.split(separator: "\n").dropFirst(reportArea.isEmpty ? 0 : 1)
        if let first = lines.first, !String(first).trimmed.isEmpty {
            let sentence = String(first).components(separatedBy: ". ")[0].trimmed
            // Avoid copying a spoken sentence into both the index and the detail header.
            let subject = sentence.replacingOccurrences(of: #"(?i)^(?:there['’]s |there is |there are |i see |i found |i noticed )(?:a |an )?"#,
                with: "", options: .regularExpression)
            let boundary = subject.range(of: #"(?i)\s+(?:beside|approximately|during|when|near|after|because)\s+"#,
                                         options: .regularExpression)
            let short = boundary.map { String(subject[..<$0.lowerBound]) } ?? subject
            if !short.isEmpty {
                let title = short.prefix(1).uppercased() + String(short.dropFirst())
                if title.count <= 68 { return title }
                let words = title.prefix(68).split(separator: " ").dropLast().joined(separator: " ")
                if !words.isEmpty { return words + "…" }
            }
        }
        if !reportArea.isEmpty { return reportArea }
        if !clips.isEmpty { return "Video observation \(number)" }
        if !photoIDs.isEmpty { return "Photo observation \(number)" }
        return "Finding \(number)"
    }
}
