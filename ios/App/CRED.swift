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

    var busy: Bool { command.recording || !command.partial.isEmpty }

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
                Text(job.kind.rawValue).font(.headline)
                Text(job.customer)
                Text(job.inspector)
                Text(job.date, style: .date)
                Button(command.recording ? "Finish dictation" : "Speak a finding",
                       systemImage: command.recording ? "stop.circle.fill" : "mic.circle.fill") {
                    if command.recording { command.finish() } else { command.start() }
                }.buttonStyle(.borderedProminent)
                    .disabled(!command.recording && !command.partial.isEmpty)
                if !command.status.isEmpty { Text(command.status).font(.caption) }
                if !command.partial.isEmpty {
                    Text(command.partial)
                    if !command.recording {
                        let proposal = job.proposedFinding(command.partial)
                        Button("Review · " + (proposal.step?.rawValue ?? "Additional finding")) {
                            do {
                                try archive.checkpoint(Recovery(inspectionID: job.id, item: proposal, pendingSpeech: ""))
                                editing = proposal
                                command.partial = ""
                            } catch { failure = error.localizedDescription }
                        }.buttonStyle(.bordered)
                        Button("Discard dictation", role: .destructive) { command.partial = "" }
                            .buttonStyle(.borderless)
                    }
                } else if job.kind == .forklift {
                    Text("Try “Hydraulics, severity high, left cylinder leaking.”").font(.caption)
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
            Section("Review findings") {
                ForEach(job.findings) { item in
                    Button { editing = item } label: {
                        VStack(alignment: .leading) {
                            if let step = item.step { Text(step.rawValue).bold() }
                            if let rating = item.severity { Text(rating.rawValue.capitalized).bold() }
                            Text(item.note).foregroundStyle(.primary)
                            PhotoStrip(ids: item.photoIDs)
                        }
                    }
                }
            }.disabled(busy)
            Section {
                if let pdf {
                    ShareLink(item: pdf) { Label("Share reviewed PDF", systemImage: "square.and.arrow.up") }
                } else {
                    Button("Review and prepare PDF") { review = true }.disabled(!job.reviewable)
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
            }.disabled(busy)
        }
        .onDisappear { command.stop() }
        .onChange(of: phase) { _, value in
            if value == .background { command.stop() }
        }
        .disabled(!checked || recovered != nil)
        .safeAreaInset(edge: .bottom) {
            if let recovered {
                Button("Resume unsaved finding") { editing = recovered.item }
                    .buttonStyle(.borderedProminent).padding()
            }
        }
        .task {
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
                   cleared: { recovered = nil }) { updated in
                var next = job
                next.save(updated)
                try commit(next)
                failure = ""
            }
        }
        .confirmationDialog("Have you verified all observations, photos and ratings?", isPresented: $review, titleVisibility: .visible) {
            Button("Approve and create PDF") {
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
    @State private var selection: PhotosPickerItem?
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
                Section("Observation") {
                    TextField("Describe the condition", text: $item.note, axis: .vertical).lineLimit(3...12)
                    Picker("Severity", selection: $item.severity) {
                        Text("Unrated").tag(nil as Severity?)
                        ForEach(Severity.allCases, id: \.self) { value in
                            Text(value.rawValue.capitalized).tag(Optional(value))
                        }
                    }
                }
                Section("Evidence") {
                    PhotoStrip(ids: item.photoIDs)
                    if !item.photoIDs.isEmpty {
                        Button("Remove last photo", role: .destructive) { item.photoIDs.removeLast() }
                    }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Take photo", systemImage: "camera") {
                            Task {
                                if await AVCaptureDevice.requestAccess(for: .video) { camera = true }
                                else { failure = "Allow camera access in Settings or choose a photo." }
                            }
                        }
                    }
                    PhotosPicker(selection: $selection, matching: .images) { Label("Choose photo", systemImage: "photo") }
                    if loading { ProgressView() }
                }.disabled(voice.recording || loading)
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
                guard let value else { return }
                loading = true
                Task {
                    defer { loading = false; selection = nil }
                    do {
                        let data = try await value.loadTransferable(type: Data.self)
                        attach(data.flatMap { UIImage(data: $0) })
                    } catch { failure = error.localizedDescription }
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
    let finish: (UIImage?) -> Void
    func makeCoordinator() -> Delegate { Delegate(finish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Delegate: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let finish: (UIImage?) -> Void
        init(_ finish: @escaping (UIImage?) -> Void) { self.finish = finish }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finish(info[.originalImage] as? UIImage)
        }
    }
}
