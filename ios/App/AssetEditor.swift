import SwiftUI
import PhotosUI
import ImageIO
import AVFoundation

struct AssetPresentation: ViewModifier {
    @Binding var active: Bool
    @Binding var request: String
    let inspection: Inspection
    let archive: Archive
    let voice: Voice
    let guided: Bool
    let save: (AssetProfile, String) throws -> Void
    let closed: () -> Void
    func body(content: Content) -> some View {
        content.sheet(isPresented: $active, onDismiss: { request = ""; closed() }) {
            AssetEditor(inspection: inspection, archive: archive, voice: voice, guided: guided,
                        request: request, save: save,
                        profile: inspection.profile ?? AssetProfile(kind: inspection.asset),
                        customer: inspection.customer)
                .interactiveDismissDisabled()
        }
    }
}

struct AssetEditor: View {
    let inspection: Inspection
    let archive: Archive
    @ObservedObject var voice: Voice
    let guided: Bool
    let request: String
    let save: (AssetProfile, String) throws -> Void
    @State var profile: AssetProfile
    @State var customer: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var scope = UUID()
    @State private var location = PropertyLocation()
    @State private var step = Step.cover
    @State private var afterReview = Step.ready
    @State private var suggestions = [String: String]()
    @State private var lines = [String]()
    @State private var added = Set<UUID>()
    @State private var photo = Shot.cover
    @State private var camera = false
    @State private var coverItem: PhotosPickerItem?
    @State private var labelItem: PhotosPickerItem?
    @State private var meterItem: PhotosPickerItem?
    @State private var captured: UIImage?
    @State private var crop = false
    @State private var busy = false
    @State private var started = false
    @State private var fieldName = ""
    @State private var message = ""
    @State private var work: Task<Void, Never>?
    @State private var preview: UIImage?
    @State private var summaryDraft = ""
    @State private var voiceFlow = false
    @State private var closing = false
    enum Shot { case cover, label, meter }
    enum Step { case cover, location, label, meter, identifier, purpose, lookup, review, ready }

    static func recognizes(_ words: String) -> Bool {
        let phrase = words.lowercased()
        return ["replace the cover picture", "replace cover photo", "add cover photo", "add identification photo",
                "scan vin", "scan the vin", "edit asset details", "capture odometer"].contains(phrase)
            || edit(words) != nil
    }

    static func edit(_ words: String) -> [String: String]? {
        let lower = words.lowercased()
        for field in ["Mileage", "Hours", "Builder", "Claim number", "Address", "Unit", "Purpose", "Plate", "Serial number", "VIN"] {
            let key = field.lowercased()
            for prefix in ["change the \(key) to ", "change \(key) to ", "the \(key) is ", "add \(key) ", "set \(key) to "] where lower.hasPrefix(prefix) {
                let value = String(words.dropFirst(prefix.count).prefix(140))
                if !value.isEmpty { return [field: value] }
            }
        }
        if lower.hasPrefix("change this to ") { return ["Purpose": String(words.dropFirst(15))] }
        return nil
    }

    private var question: String {
        switch step {
        case .cover:
            if let address = spokenAddress {
                return "Starting a \(profile.kind) inspection at \(address). Would you like a cover photo?"
            }
            return "Would you like a cover photo of the \(profile.kind.prefix(50))?"
        case .location: return "Use your current location to suggest the property address?"
        case .label: return profile.vehicle ? "Would you like to scan the VIN plate inside the door or at the windshield?" : "Would you like to photograph the identification label?"
        case .meter: return "Would you like to photograph the odometer or hour meter?"
        case .identifier: return profile.property ? "What's the address or property ID?" : "What's the unit number or identifying name?"
        case .purpose: return "What's the purpose of this inspection?"
        case .lookup: return "Send just the VIN to NHTSA for vehicle details?"
        case .review:
            let details = suggestions.keys.sorted().map { "\($0) \(suggestions[$0] ?? "")" }.joined(separator: ", ")
            return details.count > 155 ? "Review all \(suggestions.count) suggested details on screen. Use these details?" : "\(details). Is that correct?"
        case .ready: return "Ready to start capturing findings?"
        }
    }

    private var spokenAddress: String? {
        guard voiceFlow, guided, profile.property, let address = profile.fields["Address"],
              !address.isEmpty else { return nil }
        return address
    }

    private func afterCover() {
        if step == .cover && spokenAddress != nil { finish() }
        else { go(step == .cover ? nextID : .ready) }
    }

    private var nextID: Step {
        if profile.property { return profile.fields["Address"] == nil ? .location : nextPurpose }
        return .label
    }
    private var nextPurpose: Step { profile.fields["Purpose"] == nil ? .purpose : .ready }
    private var needID: Step {
        [profile.identifier, "VIN", "Serial number", "Asset ID"].contains { !(profile.fields[$0] ?? "").isEmpty } ? nextPurpose : .identifier
    }
    private var afterLabel: Step { profile.vehicle || profile.matches("forklift equipment tractor") ? .meter : needID }

    private func go(_ next: Step, say: Bool = true) {
        step = next
        if voiceFlow && say { voice.askAsset(question) }
    }

    private func review(_ values: [String: String], then next: Step) {
        suggestions = values
        afterReview = next
        go(.review)
    }

    private func accept(_ yes: Bool) {
        guard !busy else { return }
        switch step {
        case .cover: if yes { take(.cover) } else { afterCover() }
        case .location: if yes { locate() } else { go(needID) }
        case .label: if yes { take(.label) } else { go(afterLabel) }
        case .meter: if yes { take(.meter) } else { go(needID) }
        case .identifier: go(nextPurpose)
        case .purpose: go(.ready)
        case .lookup:
            if yes { decode() }
            else { profile.queuedVIN = nil; go(afterLabel) }
        case .review:
            let vin = suggestions["VIN"]
            if yes {
                for (key, value) in suggestions where !value.isEmpty { profile.fields[key] = value }
            }
            suggestions = [:]
            if yes, let vin, AssetProfile.vin(vin) == vin { go(.lookup) }
            else if afterReview == .identifier { go(needID) }
            else { go(afterReview) }
        case .ready: if yes { finish() } else { voice.awaitWake() }
        }
    }

    private func hear(_ raw: String) {
        guard !closing else { return }
        voiceFlow = true
        let phrase = raw.lowercased()
        if ["skip setup", "skip all", "just start the inspection", "start inspection", "done", "i'll add that later", "cancel", "cancel setup"].contains(phrase) {
            if phrase.hasPrefix("cancel") { discard() } else { finish() }
            return
        }
        guard !busy else { voice.awaitWake(); return }
        if step == .cover && VoiceWalkthrough.wantsCover(raw) { take(.cover); return }
        if let values = Self.edit(raw) { review(values, then: .ready); return }
        if Self.recognizes(raw) {
            if phrase.contains("cover") { take(.cover) }
            else if phrase.contains("odometer") { take(.meter) }
            else if phrase.contains("edit") { go(.ready) }
            else { take(.label) }
            return
        }
        if ["yes", "yes please", "sure", "correct", "confirm", "take photo", "take a picture"].contains(phrase) { accept(true); return }
        if ["skip", "skip that", "no", "no thanks", "not now"].contains(phrase) { accept(false); return }
        if phrase == "go back" {
            suggestions = [:]
            switch step {
            case .purpose: go(.identifier)
            case .ready: go(.purpose)
            case .meter, .lookup: go(.label)
            case .identifier: go(nextID)
            default: go(.cover)
            }
            return
        }
        if step == .review && ["that's incorrect", "that’s incorrect", "incorrect", "try again"].contains(phrase) {
            let purpose = suggestions["Purpose"] != nil
            suggestions = [:]
            go(purpose ? .purpose : .identifier)
            return
        }
        if !raw.isEmpty && (step == .identifier || step == .purpose) {
            review([step == .purpose ? "Purpose" : profile.identifier: String(raw.prefix(150))], then: step == .purpose ? .ready : .identifier)
        } else { go(step) }
    }

    private func locate() {
        busy = true
        voice.awaitWake()
        location.locate { address in
            guard !closing else { return }
            busy = false
            if let address { review(["Address": address], then: .identifier) }
            else { message = "Address unavailable. Enter it manually."; go(needID) }
        }
    }

    private func decode() {
        guard let vin = profile.fields["VIN"], AssetProfile.vin(vin) == vin else {
            message = "Check the 17-character VIN."; go(afterLabel); return
        }
        busy = true
        voice.awaitWake()
        profile.queuedVIN = vin
        work = Task {
            do {
                let values = try await AssetRecognition.decode(vin)
                guard !Task.isCancelled, !closing else { return }
                busy = false
                profile.queuedVIN = nil
                review(values, then: afterLabel)
            } catch {
                guard !Task.isCancelled, !closing else { return }
                busy = false
                if (error as? URLError)?.code == .cannotParseResponse {
                    profile.queuedVIN = nil
                    message = "No verified match. Check the VIN or enter the details."
                } else { message = "Lookup queued. Reopen asset details when online to retry." }
                go(afterLabel)
            }
        }
    }

    private func library(_ title: String, _ shot: Shot, _ selection: Binding<PhotosPickerItem?>) -> some View {
        PhotosPicker(selection: selection, matching: .images) {
            Label(title, systemImage: "photo.on.rectangle")
        }
        .onChange(of: selection.wrappedValue) { _, item in
            guard let item else { return }
            selection.wrappedValue = nil
            guard !busy, !closing else { return }
            voice.awaitWake()
            busy = true
            photo = shot
            work = Task {
                let bytes = try? await item.loadTransferable(type: Data.self)
                guard !Task.isCancelled, !closing else { return }
                guard let bytes, let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 3000
                      ] as CFDictionary) else {
                    busy = false
                    message = "Couldn’t load that photo. Check your connection or choose another image."
                    go(step)
                    return
                }
                captured = UIImage(cgImage: image)
                processPhoto()
            }
        }
    }

    private func take(_ shot: Shot) {
        guard !busy, phase == .active, UIImagePickerController.isSourceTypeAvailable(.camera) else {
            message = "Open CRED with the camera available, or skip this photo."
            voice.awaitWake()
            return
        }
        photo = shot
        busy = true
        voice.awaitWake()
        work = Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            guard !Task.isCancelled, !closing else { return }
            if allowed { camera = true }
            else { busy = false; message = "Camera access denied. You can skip photos." }
        }
    }

    private func processPhoto() {
        busy = false
        guard let image = captured else { go(step); return }
        captured = nil
        let size = image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(1, 3000 / max(size.width, size.height))
        let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        let id = UUID()
        do { try data.write(to: archive.photo(id), options: [.atomic, .completeFileProtection]) }
        catch { message = "Photo could not be stored. Try again."; go(step); return }
        added.insert(id)
        if photo == .cover {
            profile.cover = id
            afterCover()
            return
        }
        profile.labels.append(id)
        busy = true
        lines = []
        let meter = photo == .meter
        let next: Step = step == .ready ? .ready : meter ? .identifier : afterLabel
        work = Task {
            let result = (try? await AssetRecognition.scan(data)) ?? []
            guard !Task.isCancelled, !closing else { return }
            lines = result
            busy = false
            let values = AssetProfile.extract(result, meter: meter)
            if values.isEmpty {
                message = "Photo added. No reliable fields detected. Check the scanned text or enter details."
                go(next == .identifier ? needID : next)
            } else { review(values, then: next) }
        }
    }

    private func close(keeping files: [UUID]) {
        closing = true
        work?.cancel()
        location.cancel()
        voice.clearContext(scope)
        for id in added.subtracting(files) { try? FileManager.default.removeItem(at: archive.photo(id)) }
        dismiss()
    }
    private func discard() { close(keeping: []) }
    private func finish() {
        guard !closing else { return }
        profile.pendingSetup = false
        if profile.queuedVIN != profile.fields["VIN"] { profile.queuedVIN = nil }
        do {
            try save(profile, String(customer.prefix(120)))
            close(keeping: profile.files)
        } catch {
            message = "Could not save. \(error.localizedDescription)"
            voice.awaitWake()
        }
    }

    private func field(_ key: String) -> Binding<String> {
        Binding(get: { profile.fields[key] ?? "" }, set: { profile.fields[key] = $0 })
    }
    private func suggestion(_ key: String) -> Binding<String> {
        Binding(get: { suggestions[key] ?? "" }, set: { suggestions[key] = $0 })
    }

    private var guide: some View {
        Section {
            if busy {
                ProgressView("Processing…")
                Button("Stop and enter manually") {
                    work?.cancel()
                    location.cancel()
                    busy = false
                    go(.ready, say: false)
                }
            } else {
                Text(question).font(.headline)
                if step == .review {
                    ForEach(suggestions.keys.sorted(), id: \.self) { key in
                        LabeledContent(key) {
                            TextField(key, text: suggestion(key)).multilineTextAlignment(.trailing)
                        }
                    }
                }
                HStack {
                    if step == .identifier || step == .purpose {
                        let key = step == .purpose ? "Purpose" : profile.identifier
                        TextField(key, text: field(key))
                        Button("Next") { accept(false) }
                    } else {
                        Button(step == .review ? "Use details" : step == .ready ? "Done" : "Yes") { accept(true) }.bold()
                        Spacer()
                        if step != .ready { Button(step == .review ? "Reject" : "Skip") { accept(false) } }
                    }
                }.buttonStyle(.borderless)
                if step != .ready { Button("Skip remaining setup", action: finish) }
                if step == .review { Text("Only accepted values are added. Skip remaining setup discards these suggestions.").font(.caption) }
            }
            if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
            if voiceFlow { Text(voice.status).font(.caption).foregroundStyle(.secondary) }
        } header: { Text("Inspection setup") }
    }

    @ViewBuilder private func thumbnail(_ id: UUID) -> some View {
        if let image = photoPreview(archive, id, size: 840) {
            Button { preview = image } label: {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 170).cornerRadius(10)
            }.buttonStyle(.borderless)
        }
    }
    private var pictures: some View {
        Group {
            Section("Report cover") {
                if let id = profile.cover {
                    thumbnail(id)
                    Button("Remove cover", role: .destructive) { profile.cover = nil }
                }
                Toggle("Crop after capture", isOn: $crop)
                Button { take(.cover) } label: {
                    Label(profile.cover == nil ? "Take cover photo" : "Replace cover", systemImage: "camera")
                }
                library("Choose cover from Photos", .cover, $coverItem)
            }
            Section {
                ForEach(profile.labels, id: \.self) { id in
                    HStack {
                        thumbnail(id)
                        Spacer()
                        Button("Remove", role: .destructive) { profile.labels.removeAll { $0 == id } }.buttonStyle(.borderless)
                    }
                }
                Button("Scan identification label") { take(.label) }
                Button("Scan odometer or hour meter") { take(.meter) }
                library("Choose identification photo", .label, $labelItem)
                library("Choose meter photo", .meter, $meterItem)
                if !lines.isEmpty {
                    DisclosureGroup("Recognized text • check against photo") {
                        Text(lines.joined(separator: "\n")).font(.caption).textSelection(.enabled)
                    }
                }
                Toggle("Include identification appendix", isOn: $profile.appendix)
            } header: { Text("Identification photos") } footer: {
                Text("For workspace inspections, original photos and details sync privately across your devices and the web. Device-only inspections stay here. The appendix switch controls the PDF only.")
            }
        }
    }

    private var details: some View {
        Section("Asset information") {
            TextField("Inspection type", text: $profile.kind)
            if inspection.web == nil && inspection.findings.isEmpty {
                TextField("Customer (optional)", text: $customer)
            }
            if profile.property { Button("Suggest address from current location", action: locate) }
            ForEach(profile.ordered, id: \.self) { key in
                LabeledContent(key) {
                    TextField("Optional", text: field(key), axis: .vertical)
                        .multilineTextAlignment(.trailing)
                }
            }
            HStack {
                TextField("Custom field name", text: $fieldName)
                Button("Add") {
                    let key = String(fieldName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(45))
                    if !key.isEmpty && !profile.ordered.contains(key) { profile.fields[key] = "" }
                    fieldName = ""
                }.buttonStyle(.borderless)
            }
            if !(profile.fields["VIN"] ?? "").isEmpty {
                Button("Send VIN to NHTSA for vehicle details", action: decode)
                if profile.queuedVIN != nil { Button("Cancel queued VIN lookup") { profile.queuedVIN = nil } }
            }
        }
    }

    private var report: some View {
        Section("PDF presentation") {
            Toggle("Compact layout", isOn: $profile.compact)
            Text("Separate cover and summary for longer reports. Compact layout keeps findings beside asset details when space allows.").font(.caption)
            if !inspection.findings.isEmpty {
                if !profile.summary.isEmpty && profile.summarySource != inspection.summaryEvidence {
                    Text("Findings changed. Review or edit the summary to include it in the PDF.").foregroundStyle(.orange)
                    Button("Confirm existing summary") { profile.summarySource = inspection.summaryEvidence }
                }
                Button("Draft summary from findings on device") {
                    busy = true
                    work = Task {
                        let text = try? await AssetRecognition.summarize(inspection)
                        guard !Task.isCancelled else { return }
                        busy = false
                        if let text { summaryDraft = text }
                        else { message = "AI unavailable or notes too long. Enter your own summary." }
                    }
                }
                if !summaryDraft.isEmpty {
                    TextField("Review draft", text: $summaryDraft, axis: .vertical)
                    Button("Use reviewed summary") { profile.summary = summaryDraft; summaryDraft = "" }
                }
                TextField("Approved summary text", text: $profile.summary, axis: .vertical)
                    .onChange(of: profile.summary) { _, _ in profile.summarySource = inspection.summaryEvidence }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                guide
                Group { pictures; details; report }.disabled(busy || step == .review)
            }
            .navigationTitle("Asset details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: discard) }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: finish).disabled(busy || step == .review) }
            }
            .sheet(isPresented: $camera, onDismiss: processPhoto) {
                Camera(crop: crop && photo == .cover) { image in
                    captured = image
                    camera = false
                }.ignoresSafeArea()
            }
            .sheet(isPresented: Binding(get: { preview != nil }, set: { if !$0 { preview = nil } })) {
                if let preview { Image(uiImage: preview).resizable().scaledToFit() }
            }
            .onAppear {
                guard !started else {
                    if !closing { voice.bindAssets(scope, receive: hear) }
                    return
                }
                started = true
                voiceFlow = guided && voice.handsFree
                voice.bindAssets(scope, receive: hear)
                if !request.isEmpty { step = .ready; hear(request) }
                else if let vin = profile.queuedVIN, profile.fields["VIN"] == vin { step = .ready; decode() }
                else { go(profile.pendingSetup ? .cover : .ready) }
            }
            .onDisappear {
                if !camera && !closing && preview == nil {
                    voice.clearContext(scope)
                    location.cancel()
                    work?.cancel()
                }
            }
        }
    }
}
