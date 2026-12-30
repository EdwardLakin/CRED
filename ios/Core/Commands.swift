import Foundation

enum AssistantWake {
    static let name = "Vera"
    static let greeting = "Hey \(name)"
    static let listening = "Listening for \(name)…"
    static let trim = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)

    // nil means no wake phrase. An empty remainder means wake alone.
    static func remainder(_ text: String) -> String? {
        var words = text.trimmingCharacters(in: trim)[...]
        if words.prefix(3).lowercased() == "hey" {
            words = words.dropFirst(3)
            guard let separator = words.first, separator.isWhitespace || separator == "," else { return nil }
            words = words.drop(while: { $0.isWhitespace || $0 == "," })
        }
        guard words.prefix(name.count).lowercased() == name.lowercased() else { return nil }
        let tail = words.dropFirst(name.count)
        if let next = tail.first, !next.isWhitespace && !",.!?:;–—".contains(next) { return nil }
        return String(tail).trimmingCharacters(in: trim)
    }
}

enum VoiceIntent: Equatable {
    case wake, stop, next, confirm, cancel, photo, named(String), new(String), append(String), area(String), rating(Severity), readLast, unknown

    static func parse(_ input: String, prompted: Bool) -> Self? {
        let trim = AssistantWake.trim
        let phrase = input.trimmingCharacters(in: trim)
        guard !phrase.isEmpty else { return nil }
        let words: String
        if let body = AssistantWake.remainder(phrase) {
            words = body
        } else {
            guard prompted, !phrase.lowercased().hasPrefix("hey ") else { return nil }
            words = phrase
        }
        let lower = words.lowercased()
        switch lower {
        case "": return .wake
        case "stop listening", "stop voice": return .stop
        case "what's next", "what’s next", "next item", "what is next": return .next
        case "save item", "save this item", "save it", "save that", "confirm": return .confirm
        case "read back the last finding", "read last finding", "read back last finding": return .readLast
        case "cancel item", "discard item": return .cancel
        case "take a photo", "take photo", "take a picture", "take picture", "another photo", "take another picture", "take another photo",
             "add photo", "add a photo", "add another picture", "add another photo", "add another photo to this item",
             "add a photo to this item", "another picture", "same item another photo": return .photo
        default:
            for prefix in ["we're in ", "we’re in ", "we are in ", "moving into ", "move to ", "now in "] where lower.hasPrefix(prefix) {
                let area = String(words.dropFirst(prefix.count)).trimmingCharacters(in: trim)
                if !area.isEmpty { return .area(area) }
            }
            for prefix in ["change severity to ", "set severity to ", "mark it as ", "severity "] where lower.hasPrefix(prefix) {
                let value = String(lower.dropFirst(prefix.count))
                if let rating = Severity(rawValue: value == "moderate" ? "medium" : value) { return .rating(rating) }
            }
            for prefix in ["add finding", "new item", "add note"] where lower.hasPrefix(prefix) {
                let tail = words.dropFirst(prefix.count)
                guard let first = tail.first, first.isWhitespace || first.isPunctuation else { continue }
                let body = String(tail.drop { $0.isWhitespace || ",:;".contains($0) })
                if prefix == "new item" && !body.isEmpty { return .named(body) }
                if !body.isEmpty { return prefix == "add note" ? .append(body) : .new(body) }
            }
            if Step.allCases.contains(where: { lower.hasPrefix($0.rawValue.lowercased() + " ") }) ||
                lower.hasPrefix("hydraulics ") || lower.hasPrefix("hydraulics,") { return .new(words) }
            return .unknown
        }
    }
}

// Resume once, only for a user-started session and an OS-approved interruption.
struct VoiceInterruption {
    private var pending = false
    mutating func begin(listening: Bool) { pending = pending || listening }
    mutating func cancel() { pending = false }
    mutating func end(allowed: Bool) -> Bool {
        defer { pending = false }
        return pending && allowed
    }
}
