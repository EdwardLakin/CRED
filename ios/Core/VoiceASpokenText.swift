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
