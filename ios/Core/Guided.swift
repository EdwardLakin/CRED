import Foundation

enum Template: String, Codable, CaseIterable {
    case general = "General inspection"
    case forklift = "Forklift inspection"
}

enum Step: String, Codable, CaseIterable {
    case meter = "Hour Meter"
    case forks = "Fork Condition"
    case chain = "Chain Condition"
    case leaks = "Hydraulic Leaks"
    case plate = "Capacity Plate"

    var prompt: String {
        switch self {
        case .meter: return "Read the hour meter or attach a photo."
        case .forks: return "Describe the condition of both forks."
        case .chain: return "Describe the chain condition."
        case .leaks: return "Record any hydraulic leaks or confirm none observed."
        case .plate: return "Photograph or describe the capacity plate."
        }
    }
}

struct Signature: Codable, Equatable {
    var copyID: UUID?
    let image: Data
    let date: Date
}

extension Inspection {
    var kind: Template { template ?? .general }
    var missing: [Step] {
        guard kind == .forklift else { return [] }
        return Step.allCases.filter { step in
            !findings.contains { $0.step == step && $0.hasEvidence }
        }
    }
    var canSign: Bool {
        kind == .forklift && missing.isEmpty &&
        !inspector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    func entry(_ step: Step) -> Finding {
        findings.first { $0.step == step } ?? Finding(step: step)
    }
}

struct Recovery: Codable, Equatable {
    let inspectionID: UUID
    let item: Finding
    let pendingSpeech: String
}

extension Archive {
    func recoveryURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("draft-\(id.uuidString).json")
    }
    func checkpoint(_ recovery: Recovery) throws {
        try JSONEncoder().encode(recovery).write(to: recoveryURL(recovery.inspectionID),
                                                 options: [.atomic, .completeFileProtection])
    }
    func recover(_ id: UUID) throws -> Recovery? {
        let url = recoveryURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let draft = try JSONDecoder().decode(Recovery.self, from: Data(contentsOf: url))
        guard draft.inspectionID == id else { throw CocoaError(.fileReadCorruptFile) }
        return draft
    }
    // A crash can land between the atomic inspection write and draft removal.
    // Only an exact saved copy with no pending speech is safe to clear.
    func pendingDraft(for inspection: Inspection) throws -> Recovery? {
        guard let draft = try recover(inspection.id) else { return nil }
        guard draft.pendingSpeech.isEmpty, inspection.findings.contains(draft.item) else { return draft }
        try clearDraft(inspection.id)
        return nil
    }

    func clearDraft(_ id: UUID) throws {
        let url = recoveryURL(id)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}

extension Inspection {
    // Route only explicitly named fields. Preserve ordinary text as a standalone note.
    func proposedFinding(_ words: String) -> Finding {
        let raw = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == .forklift {
            for step in Step.allCases {
                for name in [step.rawValue] + (step == .leaks ? ["Hydraulics"] : []) {
                    guard raw.lowercased().hasPrefix(name.lowercased()) else { continue }
                    let tail = raw.dropFirst(name.count)
                    guard tail.isEmpty || tail.first!.isWhitespace || ",.:;".contains(tail.first!) else { continue }
                    var proposal = entry(step)
                    let observation = tail.drop { $0.isWhitespace || ",.:;".contains($0) }
                    proposal.dictate(String(observation))
                    proposal.transcript = raw
                    return proposal
                }
            }
        }
        var proposal = Finding()
        proposal.dictate(raw)
        return proposal
    }
}

// Supply identity only after server validation. Preview files stay at their original root.
struct AccountScope: Codable, Equatable {
    let organizationID: UUID
    let userID: UUID
    func archive(under root: URL) -> Archive {
        Archive(directory: root.appendingPathComponent("accounts")
            .appendingPathComponent(organizationID.uuidString)
            .appendingPathComponent(userID.uuidString))
    }
}

extension Archive {
    func checkFiles(_ inspection: Inspection) throws {
        for finding in inspection.findings {
            for clip in finding.clips {
                for url in [movie(clip.id), poster(clip.id)] {
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size > 0 && size <= VideoClip.maxBytes else { throw CocoaError(.fileReadCorruptFile) }
                }
            }
            for id in finding.requiredFiles {
                let values = try photo(id).resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                guard values.isRegularFile == true, (values.fileSize ?? 0) > 0 else {
                    throw CocoaError(.fileReadCorruptFile)
                }
            }
        }
    }
}
