import Foundation

// Explicit allowlist. Never encode Preferences itself into a request.
struct SharedSettings: Codable, Equatable {
    var business: Business
    var inspector: String
    var voice: Bool
    var wake: WakeWord
    var appearance: Appearance
    var templates: [Checklist]
    var designs: [String: ReportDesign]?
}

struct SettingsSnapshot: Codable, Equatable {
    let revision: String
    let value: SharedSettings
}

enum SettingsChoice { case local, web }

enum SettingsIssue: LocalizedError {
    case conflict(String)
    var errorDescription: String? {
        switch self {
        case .conflict(let field): return "Changes on both devices to \(field). Choose which version to keep."
        }
    }
}

extension Preferences {
    var shared: SharedSettings {
        SharedSettings(business: business, inspector: inspector, voice: voice, wake: wake,
                       appearance: appearance, templates: templates, designs: designs)
    }

    func applying(_ snapshot: SettingsSnapshot) throws -> Preferences {
        var next = self
        let value = snapshot.value
        next.business = value.business
        next.inspector = value.inspector
        next.voice = value.voice
        next.wake = value.wake
        next.appearance = value.appearance
        next.designs = value.designs
        next.templates = []
        for template in value.templates { try next.saveTemplate(template) }
        guard next.templates.count == value.templates.count else { throw SettingsError.duplicate }
        next.syncedSettings = snapshot
        return next
    }

    func merging(_ remote: SettingsSnapshot, choice: SettingsChoice? = nil) throws -> SharedSettings {
        let base = syncedSettings?.value ?? Preferences().shared
        let web = remote.value
        func merge<T: Equatable>(_ old: T, _ local: T, _ incoming: T, _ label: String) throws -> T {
            if local == old { return incoming }
            if incoming == old || local == incoming { return local }
            if let choice { return choice == .local ? local : incoming }
            throw SettingsIssue.conflict(label)
        }
        var result = web
        result.business.name = try merge(base.business.name, business.name, web.business.name, "business name")
        result.business.logo = try merge(base.business.logo, business.logo, web.business.logo, "logo")
        result.inspector = try merge(base.inspector, inspector, web.inspector, "inspector name")
        result.appearance = try merge(base.appearance, appearance, web.appearance, "appearance")
        result.voice = try merge(base.voice, voice, web.voice, "hands-free voice")
        result.wake = try merge(base.wake, wake, web.wake, "wake word")
        let ids = web.templates.map(\.id) + templates.map(\.id).filter { id in !web.templates.contains { $0.id == id } }
        var validated = Preferences()
        for id in ids {
            let local = templates.first { $0.id == id }
            let incoming = web.templates.first { $0.id == id }
            let old = base.templates.first { $0.id == id }
            if let template = try merge(old, local, incoming, local?.name ?? incoming?.name ?? "checklist") {
                do { try validated.saveTemplate(template) }
                catch { throw SettingsError.duplicate }
            }
        }
        result.templates = validated.templates
        let keys = Set((web.designs ?? [:]).keys).union((designs ?? [:]).keys).union((base.designs ?? [:]).keys)
        if !keys.isEmpty {
            var merged = [String: ReportDesign]()
            for key in keys {
                merged[key] = try merge(base.designs?[key], designs?[key], web.designs?[key], "report design")
            }
            result.designs = merged
        }
        return result
    }
}
