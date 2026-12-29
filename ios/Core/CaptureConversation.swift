import Foundation

struct CaptureConversation {
    static let idleSeconds = 5
    private(set) var turns: [String] = []

    mutating func remember(_ input: String, _ reply: String) {
        turns = Array((turns + ["Inspector: \(input.prefix(240))\nCRED: \(reply.prefix(220))"]).suffix(4))
    }

    static func ends(_ input: String) -> Bool {
        let trim = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        var phrase = input.lowercased().trimmingCharacters(in: trim)
        for key in ["hey cred", "cred"] where phrase.hasPrefix(key) {
            phrase = String(phrase.dropFirst(key.count)).trimmingCharacters(in: trim)
            break
        }
        return ["that's all", "that’s all", "that's it", "that’s it", "end conversation", "go to sleep"].contains(phrase)
    }

    // Model output cannot save, discard, or invoke arbitrary voice commands.
    static func resolve(_ action: String, value: String, input: String) -> VoiceIntent? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch action {
        case "next": return .next
        case "read": return .readLast
        case "severity":
            let rating = value.lowercased()
            let tokens = input.lowercased().split(whereSeparator: { !$0.isLetter })
            guard let severity = Severity(rawValue: rating),
                  tokens.contains(Substring(rating)) || (severity == .medium && tokens.contains("moderate")) else { return nil }
            return .rating(severity)
        case "area", "finding", "note":
            guard !value.isEmpty, value.count <= 500, input.localizedCaseInsensitiveContains(value) else { return nil }
            if action == "area" { return .area(value) }
            return action == "finding" ? .new(value) : .append(value)
        default: return nil
        }
    }
}
