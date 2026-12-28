import SwiftUI
import UIKit
import PhotosUI
import AVFoundation

let archive = Archive(directory: URL.applicationSupportDirectory.appendingPathComponent("CRED"))

@main
struct CREDApp: App {
    var body: some Scene { WindowGroup { Dashboard() } }
}

struct Dashboard: View {
    @State private var jobs: [Inspection] = []
    @State private var ready = false
    @State private var template = Template.general
    @State private var asset = ""
    @State private var customer = ""
    @State private var inspector = ""
    @State private var failure = ""
    @State private var path: [UUID] = []

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section("New inspection") {
                    Picker("Template", selection: $template) {
                        ForEach(Template.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    TextField("Asset or unit number", text: $asset)
                    TextField("Customer", text: $customer)
                    TextField(template == .forklift ? "Inspector name (required)" : "Inspector or business", text: $inspector)
                    Button("Start inspection", systemImage: "plus.circle.fill") {
                        var job = Inspection(asset: asset, customer: customer, inspector: inspector)
                        job.template = template
                        do {
                            let next = [job] + jobs
                            try archive.write(next)
                            jobs = next
                            asset = ""
                            customer = ""
                            path.append(job.id)
                        } catch { failure = error.localizedDescription }
                    }.disabled(!ready || (template == .forklift && inspector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || asset.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
                Section("Saved on this device only") {
                    ForEach(jobs) { job in
                        NavigationLink(value: job.id) {
                            VStack(alignment: .leading) {
                                Text(job.asset).font(.headline)
                                Text(job.kind.rawValue).font(.subheadline)
                                Text("\(job.customer) · \(job.findings.count) findings · \(job.reviewed ? "Reviewed" : "Draft")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("CRED")
            .navigationDestination(for: UUID.self) { id in
                if let index = jobs.firstIndex(where: { $0.id == id }) {
                    Workspace(jobs: $jobs, index: index)
                }
            }
            .task {
                guard !ready else { return }
                do { jobs = try archive.load(); ready = true }
                catch { failure = "Could not open saved inspections. New writes paused. \(error.localizedDescription)" }
            }
        }
    }
}

struct Workspace: View {
    @Binding var jobs: [Inspection]
    let index: Int
    var job: Inspection { jobs[index] }
    @State private var editing: Finding?
    @StateObject private var command = Voice()
    @Environment(\.scenePhase) private var phase
    @State private var signing = false
    @State private var recovered: Recovery?
    @State private var checked = false
    @State private var review = false
    @State private var failure = ""
    @State private var pdf: URL?

    @State private var spokenItem: Finding?
    @State private var snap = false
    @State private var requestingCamera = false
    @State private var waitingForUnlock = false

    func stage(_ item: Finding) throws {
        spokenItem = item
        waitingForUnlock = true
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        try archive.checkpoint(Recovery(inspectionID: job.id, item: item, pendingSpeech: ""))
        waitingForUnlock = false
    }

    func handle(_ intent: VoiceIntent) -> String? {
        do {
            switch intent {
            case .wake: return "Ready."
            case .stop: return nil
            case .next:
                if let step = job.missing.first { return "Next, " + step.rawValue }
                return job.kind == .forklift && job.signature == nil ? "Inspector signature required." : "Review your findings."
            case .cancel:
                guard spokenItem != nil else { return "No pending item." }
                try archive.clearDraft(job.id)
                waitingForUnlock = false
                spokenItem = nil
                return "Draft discarded."
            case .confirm:
                guard let draft = spokenItem, draft.hasEvidence else { return "Nothing to save." }
                guard UIApplication.shared.isProtectedDataAvailable else {
                    return "Unlock to save this item. It is only in memory."
                }
                var next = job
                next.save(draft)
                try commit(next)
                try archive.clearDraft(job.id)
                waitingForUnlock = false
                spokenItem = nil
                return "Item saved."
            case .new(let words):
                guard spokenItem == nil else { return "Save item, add note, or cancel item first." }
                try stage(job.proposedFinding(words))
            case .append(let words):
                var draft = spokenItem ?? Finding()
                draft.dictate(words)
                try stage(draft)
            case .photo:
                guard phase == .active, UIImagePickerController.isSourceTypeAvailable(.camera) else {
                    return "Open the app to take photos."
                }
                command.stop()
                requestingCamera = true
                Task {
                    let allowed = await AVCaptureDevice.requestAccess(for: .video)
                    requestingCamera = false
                    if allowed && phase == .active { snap = true }
                    else { failure = "Camera unavailable. Check camera permissions and restart voice." }
                }
                return nil
            case .unknown: return "Say add finding, add note, take photo, or save item."
            }
            guard let draft = spokenItem else { return nil }
            if waitingForUnlock { return "Unlock to save. Your draft is only in memory." }
            let rating = draft.severity?.rawValue ?? "unrated"
            let target = draft.step?.rawValue ?? "Finding"
            return "\(target), \(rating). \(draft.note.suffix(160)). Say save item, add note, or take photo."
        } catch {
            failure = error.localizedDescription
            return "Could not finish saving. Check the screen."
        }
    }

    func receivePhoto(_ image: UIImage?) {
        do {
            guard let image, let data = image.jpegData(compressionQuality: 0.88) else {
                failure = "Photo cancelled or unavailable."
                return
            }
            var draft = spokenItem ?? Finding()
            let id = UUID()
            try data.write(to: archive.photo(id), options: [.atomic, .completeFileProtection])
            draft.photoIDs.append(id)
            try stage(draft)
            failure = ""
        } catch { failure = error.localizedDescription }
    }

    var busy: Bool { requestingCamera || snap || spokenItem != nil || command.recording || !command.partial.isEmpty }

    func commit(_ next: Inspection) throws {
        var copy = jobs
        copy[index] = next
        try archive.write(copy)
        jobs = copy
        if let pdf { try? FileManager.default.removeItem(at: pdf) }
        pdf = nil
    }

    var body: some View {
        List {
            Section {
                Text("Capture · Review · Approve · Export").font(.caption.bold()).foregroundStyle(.secondary)
                Text(job.kind.rawValue).font(.headline)
                Text(job.customer)
                Text(job.inspector)
                Text(job.date, style: .date)
                Button(command.handsFree ? "Stop voice" : "Start voice",
                       systemImage: command.handsFree ? "stop.circle.fill" : "mic.circle.fill") {
                    if command.handsFree { command.stop("Voice off") }
                    else { command.listen(handle) }
                }.buttonStyle(.borderedProminent).disabled(requestingCamera || snap)
                if !command.status.isEmpty { Text(command.status).font(.caption) }
                if command.handsFree && !command.partial.isEmpty { Text(command.partial) }
                if let pending = spokenItem {
                    Text(pending.step?.rawValue ?? "Pending item").bold()
                    Text(pending.note)
                    if waitingForUnlock { Text("Draft only in memory. Unlock and save.").foregroundStyle(.orange) }
                    Text("\(pending.photoIDs.count) photos · \(pending.severity?.rawValue ?? "Unrated")")
                    Button("Edit item") {
                        command.stop()
                        editing = pending
                    }.buttonStyle(.bordered)
                    Button("Save item") { _ = handle(.confirm) }.buttonStyle(.bordered)
                } else {
                    Text("Say “CRED, add finding, severity high, left cylinder leaking.” Then say “Take photo” or “Save item.” Voice stays on until stopped or interrupted. Photos require an open screen.").font(.caption)
                }
                Button("Add manually", systemImage: "plus") { editing = Finding() }
                    .disabled(busy)
                    .font(.headline)
            }
            if job.kind == .forklift {
                Section("Forklift checklist") {
                    let total = Step.allCases.count + 1
                    ProgressView("\(total - job.missing.count) of \(total) checks recorded",
                                 value: Double(total - job.missing.count), total: Double(total))
                    Label("Unit Number · " + job.asset, systemImage: "checkmark.circle.fill")
                    ForEach(Step.allCases, id: \.self) { step in
                        Button { editing = job.entry(step) } label: {
                            Label(step.rawValue, systemImage: job.missing.contains(step) ? "circle" : "checkmark.circle.fill")
                        }
                    }
                    if let next = job.missing.first {
                        Button("Next · " + next.rawValue) { editing = job.entry(next) }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button(job.signature == nil ? "Sign inspection" : "Replace signature") { signing = true }
                    }
                }.disabled(busy)
            }
            Section("Review") {
                ForEach(job.findings) { item in
                    Button { editing = item } label: {
                        VStack(alignment: .leading) {
                            if let step = item.step { Text(step.rawValue).bold() }
                            if let rating = item.severity { Text(rating.rawValue.capitalized).bold() }
                            Text(item.note).foregroundStyle(.primary)
                            PhotoStrip(ids: item.photoIDs.map { item.displayed($0) })
                        }
                    }
                }
            }.disabled(busy)
            Section {
                if let pdf {
                    ShareLink(item: pdf) { Label("Export PDF", systemImage: "square.and.arrow.up") }
                } else {
                    Button("Approve") { review = true }.disabled(!job.reviewable)
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
            }.disabled(busy)
        }
        .onDisappear { command.stop() }
        .fullScreenCover(isPresented: $snap, onDismiss: {
            if phase == .active {
                command.listen(handle, reply: failure.isEmpty ? "Photo added. Another photo, add note, or save item?" : "Could not add photo.")
            }
        }) {
            Camera(automatic: true) { image in
                receivePhoto(image)
                snap = false
            }.ignoresSafeArea()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            if waitingForUnlock, let draft = spokenItem {
                do { try stage(draft) } catch { failure = error.localizedDescription }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            if command.handsFree { command.stop("Voice interrupted. Tap Start voice to resume.") }
        }
        .disabled(!checked || recovered != nil)
        .safeAreaInset(edge: .bottom) {
            if let recovered {
                Button("Resume unsaved finding") { editing = recovered.item }
                    .buttonStyle(.borderedProminent).padding()
            }
        }
        .task {
            guard !checked else { return }
            do { recovered = try archive.recover(job.id); checked = true }
            catch { failure = "Could not recover the draft. Editing paused." }
        }
        .sheet(isPresented: $signing) {
            Signoff(inspector: job.inspector) { data in
                var next = job
                next.sign(data)
                try commit(next)
            }
        }
        .navigationTitle(job.asset)
        .sheet(item: $editing) { item in
            Editor(item: item, jobID: job.id, pending: recovered?.pendingSpeech ?? "",
                   cleared: { recovered = nil; spokenItem = nil; waitingForUnlock = false }) { updated in
                var next = job
                next.save(updated)
                try commit(next)
                failure = ""
            }
        }
        .confirmationDialog("Have you verified all observations, photos and ratings?", isPresented: $review, titleVisibility: .visible) {
            Button("Approve report") {
                do {
                    var next = job
                    try archive.checkFiles(next)
                    next.approve()
                    try commit(next)
                    pdf = try Report.export(next)
                    failure = ""
                } catch { failure = error.localizedDescription }
            }
        }
    }
}

struct PhotoStrip: View {
    let ids: [UUID]
    var body: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(ids, id: \.self) { id in
                    if let image = UIImage(contentsOfFile: archive.photo(id).path) {
                        Image(uiImage: image).resizable().scaledToFit().frame(height: 110)
                    } else { Text("Missing photo").foregroundStyle(.red) }
                }
            }
        }
    }
}

struct Editor: View {
    @State var item: Finding
    let save: (Finding) throws -> Void
    let jobID: UUID
    let pending: String
    let cleared: () -> Void
    init(item: Finding, jobID: UUID, pending: String, cleared: @escaping () -> Void, save: @escaping (Finding) throws -> Void) {
        self.jobID = jobID
        self.pending = pending
        self.cleared = cleared
        _item = State(initialValue: item)
        self.save = save
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var voice = Voice()
    @State private var selection: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var loading = false
    @State private var failure = ""
    @State private var restored = false
    @State private var added: [UUID] = []

    func checkpoint() {
        do { try archive.checkpoint(Recovery(inspectionID: jobID, item: item, pendingSpeech: voice.partial)) }
        catch { failure = "Draft could not be saved. " + error.localizedDescription }
    }

    func finishEditor() throws {
        try archive.clearDraft(jobID)
        cleared()
        dismiss()
    }

    func attach(_ image: UIImage?) {
        guard let image, let data = image.jpegData(compressionQuality: 0.87) else {
            failure = "Unable to read photo."
            return
        }
        let id = UUID()
        do {
            try data.write(to: archive.photo(id), options: [.atomic, .completeFileProtection])
            added.append(id)
            item.photoIDs.append(id)
            failure = ""
        } catch { failure = error.localizedDescription }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let step = item.step { Text(step.prompt) }
                Section {
                    Button(voice.recording ? "Stop" : "Dictate finding", systemImage: voice.recording ? "stop.circle.fill" : "mic.fill") {
                        if voice.recording { voice.finish() } else { voice.start() }
                    }.disabled(!voice.recording && !voice.partial.isEmpty)
                    if !voice.status.isEmpty { Text(voice.status).font(.caption) }
                    if !voice.partial.isEmpty {
                        Text(voice.partial)
                        if !voice.recording {
                            Button("Apply transcript") { item.dictate(voice.partial); voice.partial = "" }
                            Button("Discard transcript", role: .destructive) { voice.partial = "" }
                        }
                    }
                } footer: { Text("Try “Severity high, oil leaking at the pump.” Check the text and rating before saving.") }
                Section("Photos") {
                    PhotoEditor(item: $item, added: $added)
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button(item.photoIDs.isEmpty ? "Take photo" : "Add photo", systemImage: "camera") {
                            Task {
                                if await AVCaptureDevice.requestAccess(for: .video) { camera = true }
                                else { failure = "Allow camera access in Settings or choose a photo." }
                            }
                        }
                    }
                    PhotosPicker(selection: $selection, maxSelectionCount: 30, selectionBehavior: .ordered, matching: .images) { Label("Choose photos", systemImage: "photo") }
                    if loading { ProgressView() }
                }.disabled(voice.recording || loading)
                Section("Item note") {
                    TextField("Describe the condition", text: $item.note, axis: .vertical).lineLimit(3...12)
                    Picker("Severity", selection: $item.severity) {
                        Text("Unrated").tag(nil as Severity?)
                        ForEach(Severity.allCases, id: \.self) { value in
                            Text(value.rawValue.capitalized).tag(Optional(value))
                        }
                    }
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
            }
            .navigationTitle(item.step?.rawValue ?? "Finding")
            .onAppear { if !restored { restored = true; voice.partial = pending } }
            .onChange(of: item) { _, _ in checkpoint() }
            .onChange(of: voice.partial) { _, _ in checkpoint() }
            .interactiveDismissDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        do {
                            voice.stop()
                            try finishEditor()
                            for id in added { try? FileManager.default.removeItem(at: archive.photo(id)) }
                        } catch { failure = error.localizedDescription }
                    }.disabled(loading)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do { try save(item); try finishEditor() }
                        catch { failure = error.localizedDescription }
                    }.disabled(!item.hasEvidence || voice.recording || !voice.partial.isEmpty || loading)
                }
            }
            .onChange(of: selection) { _, value in
                guard !value.isEmpty else { return }
                loading = true
                Task {
                    defer { loading = false; selection = [] }
                    let before = item.photoIDs.count
                    for choice in value {
                        if let data = try? await choice.loadTransferable(type: Data.self) {
                            autoreleasepool { attach(UIImage(data: data)) }
                        }
                    }
                    let failed = value.count - (item.photoIDs.count - before)
                    if failed > 0 { failure = "Could not attach \(failed) photos. Try again." }
                }
            }
            .fullScreenCover(isPresented: $camera) { Camera { image in
                camera = false
                if let image { attach(image) }
            }.ignoresSafeArea() }
            .onChange(of: phase) { _, state in
                if state == .background { voice.stop() }
            }
            .onDisappear { voice.stop() }
        }
    }
}

struct Camera: UIViewControllerRepresentable {
    var automatic = false
    let finish: (UIImage?) -> Void
    func makeCoordinator() -> Delegate { Delegate(finish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        if automatic {
            picker.showsCameraControls = false
            let overlay = UIView(frame: picker.view.bounds)
            let cancel = UIButton(type: .system)
            cancel.setTitle("Cancel", for: .normal)
            cancel.backgroundColor = .white
            cancel.frame = CGRect(x: 20, y: 65, width: 90, height: 48)
            let delegate = context.coordinator
            cancel.addAction(UIAction { _ in delegate.complete(nil) }, for: .touchUpInside)
            overlay.addSubview(cancel)
            picker.cameraOverlayView = overlay
            Task { @MainActor [weak picker] in
                try? await Task.sleep(for: .seconds(2))
                guard let picker, picker.view.window != nil, !delegate.finished else { delegate.complete(nil); return }
                picker.takePicture()
                try? await Task.sleep(for: .seconds(10))
                delegate.complete(nil)
            }
        }
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Delegate: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let finish: (UIImage?) -> Void
        init(_ finish: @escaping (UIImage?) -> Void) { self.finish = finish }
        var finished = false
        func complete(_ image: UIImage?) {
            guard !finished else { return }
            finished = true
            finish(image)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { complete(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            complete(info[.originalImage] as? UIImage)
        }
    }
}
