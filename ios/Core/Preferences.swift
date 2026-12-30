import Foundation

struct Business: Codable, Equatable {
    var name = ""
    var logo: Data?
    var title: String { name.trimmed.isEmpty ? "CRED" : name.trimmed }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct ChecklistSection: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var items = ""
    var titles: [String] {
        prompts.isEmpty ? [name] : prompts.map { name + " " + $0 }
    }
    var prompts: [String] {
        items.split(separator: ",").map { String($0).trimmed }.filter { !$0.isEmpty }
    }
}

struct Checklist: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var sections: [ChecklistSection] = []
    var requirePhotos = false
    var valid: Bool {
        let names = sections.map { $0.name.trimmed.lowercased() }
        let titles = sections.flatMap(\.titles).map { $0.lowercased() }
        return titles.count == Set(titles).count && !name.trimmed.isEmpty && !sections.isEmpty && !names.contains("") &&
            names.count == Set(names).count
    }
}

enum Appearance: String, CaseIterable, Codable { case system = "System", light = "Light", dark = "Dark" }
enum WakeWord: String, CaseIterable, Codable { case cred = "CRED", inspector = "Inspector" }

struct Preferences: Codable, Equatable {
    var business = Business()
    var inspector = ""
    var signature: Data?
    var voice = true
    var wake = WakeWord.cred // Retain the legacy Codable key.
    var speechOptions: SpeechOptions?
    var assistantName: String?
    var conversationSeconds: Int?
    var voiceSettings: AssistantWake {
        AssistantWake(assistantName ?? "", seconds: conversationSeconds ?? 5)
    }
    var appearance = Appearance.system
    var templates: [Checklist] = []
    var designs: [String: ReportDesign]?
    var syncedSettings: SettingsSnapshot?

    mutating func saveTemplate(_ value: Checklist) throws {
        guard value.valid else { throw SettingsError.incomplete }
        let key = value.name.trimmed.lowercased()
        guard !["general", "forklift"].contains(key),
              !templates.contains(where: { $0.id != value.id && $0.name.trimmed.lowercased() == key })
        else { throw SettingsError.duplicate }
        if let index = templates.firstIndex(where: { $0.id == value.id }) { templates[index] = value }
        else { templates.append(value) }
    }
}

enum SettingsError: LocalizedError {
    case duplicate, incomplete, photo, logo
    var errorDescription: String? {
        switch self {
        case .duplicate: return "Choose a different template name."
        case .incomplete: return "Name the template and add sections with unique names."
        case .photo: return "This template requires a photo for each item."
        case .logo: return "Could not read the logo. Choose another image."
        }
    }
}

extension Archive {
    var preferencesURL: URL { directory.appendingPathComponent("settings-v1.json") }
    func loadPreferences(defaultInspector: String) throws -> Preferences {
        guard FileManager.default.fileExists(atPath: preferencesURL.path) else {
            return Preferences(inspector: defaultInspector)
        }
        return try JSONDecoder().decode(Preferences.self, from: Data(contentsOf: preferencesURL))
    }
    func writePreferences(_ value: Preferences) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: preferencesURL, options: [.atomic, .completeFileProtection])
    }
}

extension Inspection {
    var templateTitle: String { checklist?.name ?? kind.rawValue }
    var needsPhoto: Bool { checklist?.requirePhotos == true }
    var photosComplete: Bool { !needsPhoto || findings.allSatisfy { !$0.photoIDs.isEmpty } }

    var nextPrompt: String? {
        checklist?.sections.flatMap(\.titles).first { !guidedItem($0).hasEvidence }
    }

    func guidedItem(_ title: String) -> Finding {
        findings.first { $0.name?.lowercased() == title.lowercased() } ?? Finding(name: title)
    }

    func namedItem(_ title: String) -> Finding {
        if kind == .forklift { return proposedFinding(title) }
        return Finding(name: title.trimmed)
    }
}
