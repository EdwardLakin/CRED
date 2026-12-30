import Foundation

/// Local setup keeps addresses and asset numbers out of model prompts.
struct SpokenInspection {
    enum Outcome: Equatable {
        case ask(String), finish(String), create(String)
    }
    private enum Stage {
        case idle, type, identifier(String), confirm(String, String)
    }
    private var stage = Stage.idle
    private static let trim = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)

    // Keep the existing local wake boundary. Never activate on bare "inspector".
    static func canonicalWake(_ speech: String) -> String {
        speech.replacingOccurrences(of: #"(?i)^\s*hey[, ]+inspector(?=$|[\s,.!?])"#,
                                    with: "CRED", options: .regularExpression)
    }

    static func body(_ speech: String) -> String {
        var text = canonicalWake(speech).trimmingCharacters(in: trim)
        for key in ["hey cred", "cred"] {
            if text.lowercased() == key { return "" }
            let rest = text.dropFirst(key.count)
            if text.lowercased().hasPrefix(key), let first = rest.first, first.isWhitespace || first.isPunctuation {
                text = String(rest).trimmingCharacters(in: trim)
                break
            }
        }
        return text
    }

    static func requestedType(_ speech: String) -> String? {
        var words = body(speech).lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if words.first == "please" { words.removeFirst() }
        guard let verb = words.first, ["start", "begin", "create", "new"].contains(verb),
              words.last == "inspection" else { return nil }
        words.removeFirst()
        words.removeLast()
        while let first = words.first, ["a", "an", "new"].contains(first) { words.removeFirst() }
        return words.joined(separator: " ")
    }

    private mutating func identify(_ type: String) -> Outcome {
        guard !type.isEmpty, type.count <= 60 else {
            stage = .type
            return .ask("What kind of inspection? For example, house or vehicle.")
        }
        stage = .identifier(type)
        let words = Set(type.lowercased().split(separator: " ").map(String.init))
        if !words.isDisjoint(with: ["home", "house", "property", "building", "apartment", "rental", "condo", "residential"]) {
            return .ask("What's the address or property ID?")
        }
        if !words.isDisjoint(with: ["vehicle", "car", "truck", "trailer", "automotive", "van"]) {
            return .ask("What's the unit number, plate or VIN?")
        }
        return .ask("What name, location, unit or serial number identifies this \(type)?")
    }

    mutating func hear(_ speech: String) -> Outcome {
        let text = Self.body(speech)
        let response = text.lowercased()
        if ["cancel", "never mind", "nevermind", "cancel inspection", "cancel setup"].contains(response) {
            stage = .idle
            return .finish("Setup cancelled.")
        }
        // Parse the entire utterance even if the wake word was a separate turn.
        if let profile = AssetProfile.launch(text), !profile.populated.isEmpty {
            stage = .idle
            return .create(text)
        }
        if let type = Self.requestedType(speech) { return identify(type) }
        switch stage {
        case .idle:
            if text.isEmpty { return identify("") }
            return .finish("Say CRED, start a new inspection, or open an existing report.")
        case .type:
            let command = "Start " + text
            if let profile = AssetProfile.launch(command), !profile.populated.isEmpty {
                stage = .idle
                return .create(command)
            }
            let type = response.hasSuffix(" inspection") ? String(response.dropLast(11)) : response
            return identify(type.replacingOccurrences(of: "^(a|an|new) +", with: "", options: .regularExpression))
        case .identifier(let type):
            guard !text.isEmpty, text.count <= 120, !["yes", "no", "confirm"].contains(response) else {
                return identify(type)
            }
            stage = .confirm(type, text)
            return .ask("Start a \(type) inspection for \(text)? Say yes, no to change it, or cancel.")
        case .confirm(let type, let id):
            if ["no", "change it", "try again", "incorrect"].contains(response) { return identify(type) }
            guard ["yes", "yes please", "correct", "confirm", "start it", "that's right", "that’s right"].contains(response) else {
                return .ask("Say yes to start, no to change the identifier, or cancel.")
            }
            stage = .idle
            return .create("\(type.prefix(1).uppercased())\(type.dropFirst()) inspection — \(id)")
        }
    }
}
