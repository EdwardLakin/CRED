import Foundation

struct CaptureConversation {
    private(set) var turns: [String] = []

    private var awaitingDescription = false

    // Only called during inspection capture, after wake and setup routing.
    // Give existing commands priority and consume a request on the next turn.
    mutating func capture(_ intent: VoiceIntent, input: String, wake: AssistantWake, hasDraft: Bool = false) -> VoiceIntent {
        let requested = awaitingDescription
        awaitingDescription = false
        guard intent == .unknown else { return intent }
        let words = (wake.remainder(input) ?? input).trimmingCharacters(in: AssistantWake.trim)
        let lower = words.lowercased()
        let prefixes = ["add a new item", "add an item", "add item", "add a finding",
                        "add finding", "add a concern", "add concern", "new finding", "new item"]
        for prefix in prefixes where lower.hasPrefix(prefix) {
            let tail = words.dropFirst(prefix.count)
            if let first = tail.first, !first.isWhitespace && !first.isPunctuation { continue }
            let detail = String(tail.drop { $0.isWhitespace || ",.:;–—-".contains($0) })
            if !detail.isEmpty { return .new(detail) }
            awaitingDescription = true
            return .wake // Reuse the existing “What would you like to capture?” prompt.
        }

        // Leave questions, conversational replies and unsupported commands to the assistant.
        let tokens = lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard !input.contains("?"), let first = tokens.first,
              !Self.reservedStarts.contains(String(first)),
              !tokens.contains("if"), !tokens.contains("suppose"), !tokens.contains("assuming"),
              words.count <= 500, tokens.count >= 2 else { return .unknown }
        if requested || tokens.contains(where: { Self.defects.contains(String($0)) }) {
            return hasDraft ? .append(words) : .new(words)
        }
        return .unknown
    }

    private static let reservedStarts: Set<String> = [
        "supposing", "imagine", "hypothetically", "unless", "who", "what", "where", "when", "why", "how", "which", "whose", "is", "isn", "are", "was", "were",
        "can", "could", "should", "would", "will", "has", "have", "had", "do", "does", "did", "any",
        "add", "new", "save", "review", "cancel", "discard", "stop", "finish", "start", "end", "take",
        "show", "tell", "read", "list", "repeat", "change", "set", "mark", "delete", "remove", "edit",
        "go", "next", "move", "open", "close", "help", "please", "explain", "summarize", "find", "check",
        "yes", "no", "okay", "ok", "thanks", "thank", "never", "nevermind", "forget", "don", "i", "we"
    ]
    private static let defects: Set<String> = [
        "crack", "cracked", "cracks", "cracking", "leak", "leaks", "leaking", "leaky",
        "broken", "loose", "missing", "damaged", "damage", "stained", "staining", "rust", "rusted",
        "corroded", "corrosion", "worn", "torn", "bent", "dented", "chipped", "rotted", "rotting",
        "mold", "mould", "dripping", "sagging", "inoperative", "faulty", "frayed", "shattered"
    ]

    mutating func remember(_ input: String, _ reply: String) {
        turns = Array((turns + ["Inspector: \(input.prefix(240))\nCRED Voice: \(reply.prefix(220))"]).suffix(4))
    }

    static func ends(_ input: String, wake: AssistantWake = AssistantWake()) -> Bool {
        let phrase = SpokenInspection.body(input, wake: wake).lowercased()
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
