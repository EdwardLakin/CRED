import Foundation

enum VoiceWalkthrough {
    static func wantsCover(_ raw: String) -> Bool {
        let phrase = raw.lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"[^a-z']+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return phrase.range(of: #"^(?:(?:yes|sure|yeah) )?(?:let's |let us )?(?:add|take) (?:a |the )?cover (?:photo|picture)$"#,
                            options: .regularExpression) != nil
    }

    static func observation(_ words: String) -> VoiceIntent? {
        let lower = words.lowercased().replacingOccurrences(of: "’", with: "'")
        let leads = ["there's ", "there is ", "there are ", "i see ", "i found ", "i noticed "]
        for prefix in ["we're in ", "we are in ", "moving into ", "move to ", "now in ",
                       "let's move to ", "let us move to ", "let's move into "] where lower.hasPrefix(prefix) {
            let rest = String(words.dropFirst(prefix.count)).trimmingCharacters(in: AssistantWake.trim)
            guard !rest.isEmpty else { return nil }
            // Speech recognition may omit the punctuation between a room and its finding.
            let boundary = #"(?i)(?:[.!?;,]+\s*|\s+(?:and\s+)?(?=there['’]s\s|there (?:is|are)\s|i (?:see|found|noticed)\s))"#
            if let split = rest.range(of: boundary, options: .regularExpression) {
                let area = String(rest[..<split.lowerBound]).trimmingCharacters(in: AssistantWake.trim)
                let note = String(rest[split.upperBound...]).trimmingCharacters(in: AssistantWake.trim)
                if !area.isEmpty, !note.isEmpty { return .located(area, note) }
            }
            return .area(rest)
        }
        if leads.contains(where: { lower.hasPrefix($0) && lower.count > $0.count }) {
            return .new(words)
        }
        return nil
    }

    static func finding(in job: Inspection, area: String, words: String) -> Finding {
        var draft = job.proposedFinding(words)
        if !area.isEmpty { draft.note = "Area: " + area + "\n" + draft.note }
        return draft
    }

    static func readback(_ saved: [Finding], pending: Finding?) -> [String] {
        var parts: [String] = []
        func append(_ item: Finding, label: String) {
            let name = item.name ?? item.step?.rawValue ?? ""
            var details = [label, name, item.severity?.rawValue ?? "", item.note]
            if !item.clips.isEmpty { details.append(item.clips.count == 1 ? "One video" : "\(item.clips.count) videos") }
            if !item.photoIDs.isEmpty { details.append(item.photoIDs.count == 1 ? "One photo" : "\(item.photoIDs.count) photos") }
            let words = details.filter { !$0.isEmpty }.joined(separator: ". ").split(whereSeparator: { $0.isWhitespace })
            var chunk = ""
            for word in words {
                if !chunk.isEmpty && chunk.count + word.count >= 100 { parts.append(chunk); chunk = "" }
                var rest = word
                while rest.count > 100 { parts.append(String(rest.prefix(100))); rest = rest.dropFirst(100) }
                if !chunk.isEmpty { chunk += " " }
                chunk += rest
            }
            if !chunk.isEmpty { parts.append(chunk) }
        }
        for (index, item) in saved.enumerated() {
            append(item, label: "Finding \(index + 1)")
        }
        if let pending { append(pending, label: "Unsaved draft") }
        return parts
    }
}

extension VoiceWalkthrough {
    static let photoReply = "Photo added. Another photo, add note, or save item?"
    static let noteReply = "Note added. Anything else?"
    static let reviewPrompt = "Your last finding is still a draft. Say save and review, or keep editing."
    static let capturePrompt = "What do you see?"

    static func coverPrompt(_ kind: String, _ address: String) -> String {
        "Starting a \(kind) inspection at \(address). Would you like a cover photo?"
    }

    static func observationReply(_ area: String) -> String {
        area.isEmpty ? "Got it. You can add a photo or save that." : "Got it for \(area). You can add a photo or save that."
    }

    static func draftReply(_ draft: Finding) -> String {
        let rating = draft.severity?.rawValue ?? "unrated"
        let target = draft.step?.rawValue ?? "Finding"
        return "\(target), \(rating). \(draft.note.suffix(160)). Say save item, add note, or take photo."
    }

    static func attach(_ jpeg: Data, to pending: Finding?, archive: Archive,
                       stage: (Finding) throws -> Void) throws {
        var draft = pending ?? Finding()
        let id = UUID()
        let url = archive.photo(id)
        try jpeg.write(to: url, options: [.atomic, .completeFileProtection])
        draft.photoIDs.append(id)
        do { try stage(draft) }
        catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}
