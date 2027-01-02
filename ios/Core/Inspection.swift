import Foundation

enum Severity: String, Codable, CaseIterable {
    case low, medium, high, critical
}

struct Finding: Codable, Identifiable, Equatable {
    var id = UUID()
    var note = ""
    var severity: Severity?
    var videos: [VideoClip]?
    var photoIDs: [UUID] = []
    var recordedAt: Date? = Date()
    var markedCopies: [UUID: UUID]?
    var transcript: String?
    var step: Step?
    var name: String?
    var isForm: Bool?
    var hasEvidence: Bool {
        !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !photoIDs.isEmpty || !clips.isEmpty
    }

    // Only a leading command can propose a rating. The editor shows it before save.
    mutating func dictate(_ words: String) {
        let input = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        transcript = input
        var addition = input
        for rating in Severity.allCases {
            let prefix = "severity " + rating.rawValue
            if input.lowercased().hasPrefix(prefix) {
                let tail = input.dropFirst(prefix.count)
                guard tail.isEmpty || tail.first!.isWhitespace || tail.first!.isPunctuation else { break }
                severity = rating
                addition = String(tail.drop { $0.isWhitespace || ",.:;".contains($0) })
                break
            }
        }
        if !addition.isEmpty { note += (note.isEmpty ? "" : "\n") + addition }
    }
}

struct Inspection: Codable, Identifiable, Equatable {
    var id = UUID()
    var profile: AssetProfile?
    var assetBaseline: AssetBaseline?
    var asset: String
    var customer: String
    var inspector: String
    var date = Date()
    var modifiedAt: Date?
    var locallyArchived: Bool?
    var findings: [Finding] = []
    private(set) var reviewed = false
    var template: Template?
    var checklist: Checklist?
    var business: Business?
    var design: ReportDesign?
    var web: WebSnapshot?
    var revisionOf: UUID?
    var editingRevision: Bool { revisionOf != nil && !isApproved && web == nil }
    private(set) var signature: Signature?
    mutating func sign(_ png: Data) {
        guard canSign, !png.isEmpty else { return }
        signature = Signature(image: png, date: Date())
        reviewed = false
    }
    var reviewable: Bool {
        !asset.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        photosComplete && missing.isEmpty && (kind == .general || (canSign && signature != nil)) &&
        !findings.isEmpty && findings.allSatisfy(\.hasEvidence)
    }
    mutating func reorder(_ ordered: [Finding]) {
        guard findings != ordered, findings.count == ordered.count,
              Set(ordered.map(\.id)).count == ordered.count,
              ordered.allSatisfy({ findings.contains($0) }) else { return }
        findings = ordered
        signature = nil
        reviewed = false
    }

    func approvalDraft(inspector name: String) -> Inspection {
        var draft = self
        draft.inspector = name.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.reviewed = false
        draft.signature = nil
        return draft
    }

    func approvedCopy(inspector name: String, ink: Data, confirmed: Bool) -> Inspection? {
        var draft = approvalDraft(inspector: name)
        guard confirmed, draft.readyForApproval, !draft.inspector.isEmpty, !ink.isEmpty else { return nil }
        draft.signature = Signature(copyID: UUID(), image: ink, date: Date())
        draft.approve()
        return draft.reviewed ? draft : nil
    }

    mutating func restoreApproval(_ receipt: SignedReceipt, ink: Data) throws {
        guard let web, self.web?.approval == receipt, web.revision == receipt.revision,
              !evidencePending, !receipt.signer.trimmed.isEmpty, !ink.isEmpty, ink.count == receipt.inkSize,
              !isApproved else { throw SyncFailure.conflict }
        inspector = receipt.signer
        signature = Signature(copyID: receipt.id, image: ink, date: Date(timeIntervalSince1970: Double(receipt.signedAt) / 1000))
        approve()
        guard isApproved else { throw SyncFailure.conflict }
    }

    mutating func approve() { reviewed = reviewable }
    mutating func save(_ finding: Finding) {
        guard finding.hasEvidence, !needsPhoto || !finding.photoIDs.isEmpty else { return }
        reviewed = false
        signature = nil
        var finding = finding
        if let index = findings.firstIndex(where: { $0.id == finding.id }) {
            findings[index] = finding
        } else { finding.recordedAt = finding.recordedAt ?? Date(); findings.append(finding) }
    }
}

struct Archive {
    let directory: URL
    var index: URL { directory.appendingPathComponent("inspections-v1.json") }
    func photo(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".jpg") }

    func load() throws -> [Inspection] {
        guard FileManager.default.fileExists(atPath: index.path) else { return [] }
        return try JSONDecoder().decode([Inspection].self, from: Data(contentsOf: index))
    }

    func write(_ items: [Inspection]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(items).write(to: index, options: [.atomic, .completeFileProtection])
    }
}
