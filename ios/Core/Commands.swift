import Foundation

struct AssistantWake: Equatable {
    static let windows = [5, 10, 15, 30]
    let name: String
    let seconds: Int
    var greeting: String { "Hey \(name)" }
    var listening: String { "Listening for \(name)…" }

    static func valid(_ name: String) -> Bool {
        let words = name.split(whereSeparator: { $0.isWhitespace })
        guard (2...32).contains(name.count), (1...3).contains(words.count),
              !["hey", "yes", "no", "stop", "cancel", "confirm", "save", "start", "add", "take", "new", "go", "end", "read", "mark", "set", "change", "next", "discard", "begin", "create", "move", "what", "that's"].contains(words.first?.lowercased() ?? "") else { return false }
        return words.allSatisfy { word in
            word.first?.isLetter == true && word.last?.isLetter == true &&
                word.allSatisfy { $0.isLetter || "-'’".contains($0) }
        }
    }

    init(_ raw: String = "", seconds: Int = 5) {
        let clean = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        name = Self.valid(clean) ? clean : "CRED"
        self.seconds = Self.windows.contains(seconds) ? seconds : 5
    }

    static let trim = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)

    // nil means no wake phrase. An empty remainder means wake alone.
    func remainder(_ text: String) -> String? {
        var words = text.trimmingCharacters(in: Self.trim)[...]
        if words.prefix(3).lowercased() == "hey", words.dropFirst(3).first.map({ $0.isWhitespace || $0 == "," }) == true {
            words = words.dropFirst(3)
            words = words.drop(while: { $0.isWhitespace || $0 == "," })
        }
        for part in name.split(separator: " ") {
            let actual = String(words.prefix(part.count)).replacingOccurrences(of: "’", with: "'")
            guard actual.lowercased() == String(part).replacingOccurrences(of: "’", with: "'").lowercased() else { return nil }
            words = words.dropFirst(part.count)
            if words.first?.isWhitespace == true {
                words = words.drop(while: { $0.isWhitespace })
            } else if let first = words.first, !",.!?:;–—".contains(first) { return nil }
        }
        return String(words).trimmingCharacters(in: Self.trim)
    }
}

enum VoiceIntent: Equatable {
    case located(String, String), readAll, finishCapture, saveAndReview
    case wake, stop, next, confirm, cancel, photo, video, named(String), new(String), append(String), area(String), rating(Severity), readLast, unknown

    static func parse(_ input: String, prompted: Bool, wake: AssistantWake = AssistantWake()) -> Self? {
        let trim = AssistantWake.trim
        let phrase = input.trimmingCharacters(in: trim)
        guard !phrase.isEmpty else { return nil }
        let words: String
        if let body = wake.remainder(phrase) {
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
        case "read back the findings", "read back findings", "read the findings", "read back all findings", "read back my findings": return .readAll
        case "finish the inspection", "finish inspection", "finish this inspection", "review inspection", "review the inspection": return .finishCapture
        case "save and review", "save it and review", "save and finish": return .saveAndReview
        case "read back the last finding", "read last finding", "read back last finding": return .readLast
        case "cancel item", "discard item": return .cancel
        case "record a video", "record video", "take a video", "take video", "record a clip",
             "record another video", "add a video", "start recording video": return .video
        case "take a photo", "take photo", "take a picture", "take picture", "another photo", "take another picture", "take another photo",
             "add photo", "add a photo", "add another picture", "add another photo", "add another photo to this item",
             "add a photo to this item", "another picture", "same item another photo": return .photo
        default:
            if let intent = VoiceWalkthrough.observation(words) { return intent }
            for prefix in ["change severity to ", "set severity to ", "mark it as ", "severity "] where lower.hasPrefix(prefix) {
                let value = String(lower.dropFirst(prefix.count))
                if let rating = Severity(rawValue: value == "moderate" ? "medium" : value) { return .rating(rating) }
            }
            for prefix in ["add a note that", "add a note", "add note that", "add finding", "new item", "add note"] where lower.hasPrefix(prefix) {
                let tail = words.dropFirst(prefix.count)
                guard let first = tail.first, first.isWhitespace || first.isPunctuation else { continue }
                let body = String(tail.drop { $0.isWhitespace || ",:;".contains($0) })
                if prefix == "new item" && !body.isEmpty { return .named(body) }
                if !body.isEmpty { return prefix.contains("note") ? .append(body) : .new(body) }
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

struct WakeTrial: Equatable {
    let wake: AssistantWake
    private(set) var attempts = 0
    private(set) var matches = 0
    private(set) var lastMatch = false

    mutating func score(_ speech: String) {
        guard attempts < 3 else { return }
        attempts += 1
        lastMatch = wake.remainder(speech) != nil
        if lastMatch { matches += 1 }
    }
}
