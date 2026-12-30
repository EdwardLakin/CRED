import Foundation

enum VoiceASpokenText {
    private static let digits: [Character: String] = [
        "0": "zero", "1": "one", "2": "two", "3": "three", "4": "four",
        "5": "five", "6": "six", "7": "seven", "8": "eight", "9": "nine"
    ]

    /// The model's built-in lexicon can skip digits. Read them explicitly so
    /// a technician does not hear the right job paired with a missing unit ID.
    static func expandDigits(_ text: String) -> String {
        text.map { character in
            digits[character].map { " " + $0 + " " } ?? String(character)
        }.joined()
            .replacingOccurrences(of: #"\s+([.,!?;:])"#, with: "$1", options: .regularExpression)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}

struct SpeechOptions: Codable, Equatable, Sendable {
    var speed = 0.95
    var concise = false
    var pronunciations: [String: String] = [:]
    var rate: Float { Float(min(1.2, max(0.8, speed))) }

    func phrasing(_ text: String) -> String {
        switch text {
        case "Photo added. Another photo, add note, or save item?":
            return concise ? "Photo added. Anything else?" : "Got it. Anything else for this item?"
        case "What's the address or property ID?":
            return concise ? "What’s the address?" : "What’s the address of the property?"
        case "Ready to start capturing findings?":
            return concise ? "Ready to start?" : "All set. Ready to start recording findings?"
        case "What's the unit number or identifying name?":
            return concise ? "Unit number or name?" : "What unit number or name should I use?"
        case "What's the purpose of this inspection?":
            return concise ? "Inspection purpose?" : "What are you inspecting it for?"
        case "Would you like to scan the VIN plate inside the door or at the windshield?":
            return concise ? "Scan the VIN?" : "Would you like to scan the VIN? You’ll find it inside the door or by the windshield."
        case "Ready. Take a photo or add a note.":
            return concise ? "Ready." : "I’m ready. You can take a photo or add a note."
        default:
            if text.hasPrefix("Starting a "), text.hasSuffix(". Would you like a cover photo?") {
                let subject = text.dropFirst("Starting a ".count).dropLast(". Would you like a cover photo?".count)
                return concise ? "\(subject). Add a cover photo?" : "Okay, I’ve started the \(subject). Would you like to take a cover photo?"
            }
            return text
        }
    }
}

extension VoiceASpokenText {
    struct Phrase: Equatable {
        let text: String
        let pauseMS: Int
    }

    private static let words = [
        "ID": "eye dee", "VIN": "vin", "PDF": "pee dee eff", "HVAC": "aitch vack",
        "PSI": "pee ess eye", "RPM": "are pee em", "ABS": "ay bee ess",
        "GVWR": "gee vee double you are", "GAWR": "gee ay double you are"
    ]
    private static let roads = [
        "ln": "Lane", "st": "Street", "rd": "Road", "ave": "Avenue", "blvd": "Boulevard",
        "dr": "Drive", "ct": "Court", "pl": "Place", "cres": "Crescent", "hwy": "Highway",
        "nw": "Northwest", "ne": "Northeast", "sw": "Southwest", "se": "Southeast"
    ]
    private static let units = [
        "km": "kilometre", "mm": "millimetre", "cm": "centimetre", "kg": "kilogram",
        "km/h": "kilometres per hour", "psi": "pee ess eye", "rpm": "are pee em",
        "mph": "miles per hour", "ft": "feet", "lbs": "pounds"
    ]

    static func spoken(_ input: String, options: SpeechOptions) -> String {
        let custom = options.pronunciations.filter { !$0.key.isEmpty && !$0.value.isEmpty }
        let escaped = custom.keys.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern(for:))
        let rules = [
            escaped.isEmpty ? nil : "(?i:" + escaped.joined(separator: "|") + ")",
            #"(?i:I[. ]+D|VIN|PDF|HVAC|PSI|RPM|GVWR|GAWR|ID)|ABS"#,
            #"(?i:F[- ]?(?:150|250|350|450|550|650|750))"#,
            #"(?:19|20)[0-9]{2}(?=\s+(?i:Ford|Chevrolet|Toyota|GMC|Honda|Ram|Dodge|Jeep|Nissan|Hyundai|Kia|BMW|Tesla)\b)"#,
            #"[0-9]{1,7}(?:\.[0-9]+)?\s*(?i:km/h|km|mm|cm|kg|psi|rpm|mph|ft|lbs)"#,
            #"[0-9]{1,6}(?=\s+(?:[\p{L}0-9’'-]+\s+){1,5}(?i:street|road|lane|avenue|drive|way|place|court|boulevard|crescent|ln|st|rd|ave|blvd|dr|ct|pl|cres|hwy)\b)"#,
            #"(?i:ln|st|rd|ave|blvd|dr|ct|pl|cres|hwy|nw|ne|sw|se)"#
        ].compactMap { $0 }
        let pattern = #"(?<![\p{L}\d_])(?:"# + rules.joined(separator: "|") + #")(?![\p{L}\d_])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return expandDigits(input) }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_CA")
        formatter.numberStyle = .spellOut
        func cardinal(_ s: String) -> String {
            guard let n = Int(s), String(n) == s else { return expandDigits(s) }
            return formatter.string(from: NSNumber(value: n)) ?? expandDigits(s)
        }
        let source = input as NSString
        var output = ""
        var offset = 0
        for match in regex.matches(in: input, range: NSRange(location: 0, length: source.length)) {
            let token = source.substring(with: match.range)
            let lower = token.lowercased()
            let prefix = source.substring(to: match.range.location)
            output += source.substring(with: NSRange(location: offset, length: match.range.location - offset))
            offset = NSMaxRange(match.range)
            if let value = custom.first(where: { $0.key.lowercased() == lower })?.value {
                output += value
            } else if let word = words[token.uppercased().filter({ !$0.isWhitespace && $0 != "." })] {
                output += word
            } else if let road = roads[lower] {
                let address = prefix.range(of: #"(?:^|\s)\d+\s+(?:[\p{L}0-9’'.-]+\s+){1,6}$"#, options: .regularExpression) != nil
                guard address else { output += token; continue }
                output += road
                if source.substring(from: offset).range(of: #"^\.\s+(?i:SE|NE|NW|SW)\b"#, options: .regularExpression) != nil { offset += 1 }
            } else if lower.hasPrefix("f") {
                output += "eff " + cardinal(String(token.suffix(3).prefix(1))) + " fifty"
            } else if token.allSatisfy({ $0.isNumber }) {
                let first = String(token.prefix(2))
                if token.count == 4, ["19","20"].contains(first), (Int(token.suffix(2)) ?? 0) >= 10,
                   source.substring(from: offset).range(of: #"^\s+(?i:Ford|Chevrolet|Toyota|GMC|Honda|Ram|Dodge|Jeep|Nissan|Hyundai|Kia|BMW|Tesla)\b"#, options: .regularExpression) != nil {
                    output += cardinal(first) + " " + cardinal(String(token.suffix(2)))
                } else { output += cardinal(token) }
            } else {
                let number = token.prefix { $0.isNumber || $0 == "." }
                let key = String(lower.dropFirst(number.count)).trimmingCharacters(in: .whitespaces)
                let parts = number.split(separator: ".")
                var unit = units[key] ?? key
                if ["km","mm","cm","kg"].contains(key), number != "1" { unit += "s" }
                if key == "ft", number == "1" { unit = "foot" }
                output += cardinal(String(parts[0]))
                if parts.count > 1 { output += " point " + expandDigits(String(parts[1])) }
                output += " " + unit
            }
        }
        return expandDigits(output + source.substring(from: offset))
    }

    static func phrases(_ reply: String, options: SpeechOptions) -> [Phrase] {
        let text = spoken(options.phrasing(reply), options: options)
        var chunks: [String] = []
        var current = ""
        for ch in text {
            if ch.isWhitespace, let last = current.last, ".!?,;".contains(last), chunks.count < 5 {
                chunks.append(current)
                current = ""
            } else { current.append(ch) }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks.enumerated().map { i, part in
            let pause: Int
            if i == chunks.count - 1 { pause = 0 }
            else if part.hasSuffix(",") || part.hasSuffix(";") { pause = 190 }
            else { pause = chunks[i+1].hasSuffix("?") ? 490 : 380 }
            return Phrase(text: part, pauseMS: pause)
        }
    }
}
