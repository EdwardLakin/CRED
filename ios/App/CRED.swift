import SwiftUI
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
    @State private var asset = ""
    @State private var customer = ""
    @State private var inspector = ""
    @State private var failure = ""
    @State private var path: [UUID] = []

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section("General inspection") {
                    TextField("Asset or unit number", text: $asset)
                    TextField("Customer", text: $customer)
                    TextField("Inspector or business", text: $inspector)
                    Button("Start inspection", systemImage: "plus.circle.fill") {
                        let job = Inspection(asset: asset, customer: customer, inspector: inspector)
                        do {
                            let next = [job] + jobs
                            try archive.write(next)
                            jobs = next
                            asset = ""
                            customer = ""
                            path.append(job.id)
                        } catch { failure = error.localizedDescription }
                    }.disabled(!ready || asset.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
                Section("Saved on this device only") {
                    ForEach(jobs) { job in
                        NavigationLink(value: job.id) {
                            VStack(alignment: .leading) {
                                Text(job.asset).font(.headline)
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
    @State private var review = false
    @State private var failure = ""
    @State private var pdf: URL?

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
                Text(job.customer)
                Text(job.inspector)
                Text(job.date, style: .date)
                Button("Add finding", systemImage: "mic.circle.fill") { editing = Finding() }
                    .font(.headline)
            }
            Section("Review findings") {
                ForEach(job.findings) { item in
                    Button { editing = item } label: {
                        VStack(alignment: .leading) {
                            if let rating = item.severity { Text(rating.rawValue.capitalized).bold() }
                            Text(item.note).foregroundStyle(.primary)
                            PhotoStrip(ids: item.photoIDs)
                        }
                    }
                }
            }
            Section {
                if let pdf {
                    ShareLink(item: pdf) { Label("Share reviewed PDF", systemImage: "square.and.arrow.up") }
                } else {
                    Button("Review and prepare PDF") { review = true }.disabled(!job.reviewable)
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
            }
        }
        .navigationTitle(job.asset)
        .sheet(item: $editing) { item in
            Editor(item: item) { updated in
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
    init(item: Finding, save: @escaping (Finding) throws -> Void) {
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
    @State private var added: [UUID] = []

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
            .navigationTitle("Finding")
            .interactiveDismissDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        for id in added { try? FileManager.default.removeItem(at: archive.photo(id)) }
                        dismiss()
                    }.disabled(loading)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do { try save(item); dismiss() }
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
