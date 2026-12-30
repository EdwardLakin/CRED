import Foundation

struct AssetProfile: Codable, Equatable {
    var kind: String
    var fields: [String: String] = [:]
    var cover: UUID?
    var labels: [UUID] = []
    var appendix = false
    var compact = false
    var pendingSetup = false
    var queuedVIN: String?
    var summary = ""
    var summarySource: [UUID: String]?
    var files: [UUID] { [cover].compactMap { $0 } + labels }
    var property: Bool { matches("house home property building rental condo apartment residential commercial move-in move-out construction warranty") }
    var vehicle: Bool { matches("vehicle automotive car truck trailer van suv auto motorcycle pre-purchase") }
    func matches(_ keys: String) -> Bool {
        !Set(kind.lowercased().split(separator: " ")).isDisjoint(with: keys.split(separator: " "))
    }
    var identifier: String { property ? "Address" : vehicle ? "Unit" : "Asset ID" }
    var suggested: [String] {
        var keys = ["Purpose"]
        if property { keys += ["Address", "Unit", "Builder", "Property type", "Project"] }
        else if vehicle { keys += ["Unit", "VIN", "Year", "Make", "Model", "Trim", "Engine", "Mileage", "Plate", "Colour", "GVWR", "Front GAWR", "Rear GAWR", "Manufactured", "Tires", "Hours"] }
        else { keys += ["Asset ID", "Manufacturer", "Model", "Serial number", "Location", "Hours"] }
        if matches("forklift crane") { keys += ["Capacity"] }
        if matches("hvac furnace appliance") { keys += ["Refrigerant", "Manufactured"] }
        if matches("boat marine") { keys += ["Hull ID", "Engine serial"] }
        if matches("insurance claim") { keys += ["Claim number"] }
        return keys
    }
    var ordered: [String] { suggested + fields.keys.filter { !suggested.contains($0) }.sorted() }
    var populated: [String] { ordered.filter { !(fields[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }

    static func launch(_ input: String, wake: AssistantWake = AssistantWake()) -> Self? {
        let phrase = SpokenInspection.body(input, wake: wake)
        guard let end = phrase.range(of: #"\binspection\b"#, options: [.regularExpression, .caseInsensitive]),
              let name = SpokenInspection.requestedType(String(phrase[..<end.upperBound])), !name.isEmpty, name.count <= 60 else { return nil }
        var value = Self(kind: name, pendingSetup: true)
        var tail = String(phrase[end.upperBound...]).trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        if let split = tail.range(of: #"(?i)(?:^|,?\s+)for\s+"#, options: .regularExpression) {
            value.fields["Customer"] = String(tail[split.upperBound...])
            tail = String(tail[..<split.lowerBound])
        }
        if let unit = tail.range(of: #"(?i)(?:^|,?\s+)unit\s+"#, options: .regularExpression) {
            value.fields["Unit"] = String(tail[unit.upperBound...])
            tail = String(tail[..<unit.lowerBound])
        }
        let id = tail.replacingOccurrences(of: #"(?i)^(at|of|on)\s+"#, with: "", options: .regularExpression)
        if !id.isEmpty { value.fields[value.property ? "Address" : "Asset ID"] = String(id.prefix(120)) }
        if value.matches("move-in move-out pre-purchase warranty") { value.fields["Purpose"] = name }
        return value
    }

    static func vin(_ text: String) -> String? {
        let upper = text.uppercased()
        guard let range = upper.range(of: #"(?<![A-Z0-9])[A-HJ-NPR-Z0-9]{13}[0-9]{4}(?![A-Z0-9])"#, options: .regularExpression) else { return nil }
        return String(upper[range])
    }

    static func extract(_ lines: [String], meter: Bool) -> [String: String] {
        var out: [String: String] = [:]
        let patterns = ["Serial number": #"S/N|SERIAL(?: NUMBER| NO)?"#, "Model": "MODEL(?: NO)?",
                        "GVWR": "GVWR", "Front GAWR": "FRONT GAWR|GAWR FR(?:ONT)?",
                        "Rear GAWR": "REAR GAWR|GAWR RR", "Manufactured": "MFD|DATE OF MFR|MANUFACTURED",
                        "Manufacturer": "MANUFACTURER", "Tires": "TIRES?", "Capacity": "CAPACITY", "Refrigerant": "REFRIGERANT"]
        for line in lines {
            if let id = vin(line), out["VIN"] == nil { out["VIN"] = id }
            if meter, let match = line.range(of: #"(?i)\b[0-9][0-9 ,.]{0,10}\s*(km|mi|miles|h|hrs|hours)\b"#, options: .regularExpression) {
                let reading = String(line[match])
                out[reading.lowercased().contains("h") ? "Hours" : "Mileage"] = reading
            }
            for (key, prefix) in patterns {
                if let match = line.range(of: "(?i)^(?:\(prefix))\\b[ .:#-]*", options: .regularExpression) {
                    let result = String(line[match.upperBound...].prefix(90))
                    if !result.isEmpty { out[key] = result }
                }
            }
        }
        return out
    }
}

extension Inspection {
    var summaryEvidence: [UUID: String] {
        var result = [UUID: String]()
        for item in findings { result[item.id] = "\(item.displayTitle) • \(item.severity?.rawValue ?? "unrated") • \(item.note)" }
        return result
    }
}
