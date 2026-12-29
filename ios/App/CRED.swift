import SwiftUI
import UIKit
import VisionKit
import PhotosUI
import AVFoundation

let deviceArchive = Archive(directory: URL.applicationSupportDirectory.appendingPathComponent("CRED"))

@main
struct CREDApp: App {
    var body: some Scene { WindowGroup { WorkspaceRoot() } }
}

struct Workspace: View {
    @Environment(\.inspectionArchive) private var archive
    @Binding var jobs: [Inspection]
    let index: Int
    let preferences: Preferences
    let account: LinkedWorkspace?
    @State private var syncMessage = ""
    @State private var handsScreen = false
    @State private var discardSpoken = false
    @State private var restartVoice = false
    @State private var interruption = VoiceInterruption()
    @State private var revisionIndex: Int?
    @State private var confirmEdit = false
    @State private var revisionError = ""
    var job: Inspection { jobs[revisionIndex ?? index] }

    private func editApproved() {
        do {
            let draft = try archive.revision(of: job)
            let next = jobs + [draft]
            try archive.write(next)
            jobs = next
            revisionIndex = next.count - 1
            syncMessage = ""
            screen = .capture
        } catch { revisionError = error.localizedDescription }
    }
    @State private var editing: Finding?
    @StateObject private var command = Voice()
    @Environment(\.scenePhase) private var phase
    @State private var recovered: Recovery?
    @State private var checked = false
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
                if let prompt = job.nextPrompt { return "Next, " + prompt }
                return "Review your findings."
            case .cancel:
                guard spokenItem != nil else { return "No pending item." }
                try archive.clearDraft(job.id)
                waitingForUnlock = false
                spokenItem = nil
                failure = ""
                return "Draft discarded."
            case .confirm:
                guard let draft = spokenItem, draft.hasEvidence else { return "Nothing to save." }
                guard !job.needsPhoto || !draft.photoIDs.isEmpty else {
                    failure = SettingsError.photo.localizedDescription
                    return failure
                }
                guard UIApplication.shared.isProtectedDataAvailable else {
                    return "Unlock to save this item. It is only in memory."
                }
                var next = job
                next.save(draft)
                try commit(next)
                waitingForUnlock = false
                spokenItem = nil
                do { try archive.clearDraft(job.id) }
                catch {
                    failure = "Item saved. Reopen the inspection to clear its draft."
                    return failure
                }
                failure = ""
                return "Item saved."
            case .named(let name):
                guard spokenItem == nil else { return "Save or cancel this item first." }
                try stage(job.namedItem(name))
                return "Ready. Take a photo or add a note."
            case .new(let words):
                guard spokenItem == nil else { return "Save item, add note, or cancel item first." }
                try stage(job.proposedFinding(words))
            case .append(let words):
                var draft = spokenItem ?? Finding()
                draft.dictate(words)
                try stage(draft)
            case .photo:
                guard phase == .active, UIImagePickerController.isSourceTypeAvailable(.camera) else {
                    failure = "Open the app on a device with a camera."
                    return failure
                }
                interruption.cancel()
                restartVoice = command.handsFree
                command.stop()
                requestingCamera = true
                Task {
                    let allowed = await AVCaptureDevice.requestAccess(for: .video)
                    requestingCamera = false
                    if allowed && phase == .active && handsScreen { snap = true }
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
        copy[revisionIndex ?? index] = next
        try archive.checkFiles(next)
        try archive.write(copy)
        jobs = copy
        if let pdf { Report.discardExport(pdf) }
        pdf = nil
    }

    @Environment(\.dismiss) private var dismiss
    @State private var screen = ReportStage.capture
    @State private var launch = Launch.edit
    @State private var details = false

    private func open(_ mode: Launch, _ item: Finding = Finding()) {
        launch = mode
        editing = item
    }

    private func startVoice() {
        interruption.cancel()
        failure = ""
        handsScreen = true
        command.wake = preferences.wake
        command.listen(handle)
    }

    private func leaveVoice() {
        interruption.cancel()
        command.stop()
        handsScreen = false
        restartVoice = false
    }

    private var hands: some View {
        HandsFreeCapture(job: job, draft: spokenItem, voice: command, failure: failure,
                         pendingUnlock: waitingForUnlock, cameraBusy: requestingCamera || snap,
                         takePhoto: { _ = handle(.photo) },
                         toggle: { if command.handsFree { command.stop("Paused") } else { startVoice() } },
                         edit: {
                             if let item = spokenItem { leaveVoice(); open(.edit, item) }
                         }, save: { _ = handle(.confirm) })
    }

    private var captureControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            if preferences.voice {
                Button(action: startVoice) {
                    Label("Start hands-free voice", systemImage: "waveform.and.mic")
                        .font(.headline).foregroundStyle(Color.credBlue)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Color.credBlue.opacity(0.065), in: RoundedRectangle(cornerRadius: 15))
                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.credBlue.opacity(0.5)))
                }.disabled(requestingCamera || snap)
            }
            if let pending = spokenItem {
                Text(pending.displayTitle).bold()
                Text(pending.note)
                if waitingForUnlock { Text("Draft only in memory. Unlock and save.").foregroundStyle(.orange) }
                Text(pending.countLabel + " · " + (pending.severity?.rawValue ?? "Unrated"))
                AdaptiveRow {
                    Button("Edit item") { command.stop(); open(.edit, pending) }
                    Button("Save item") { _ = handle(.confirm) }
                    Button("Discard", role: .destructive) { discardSpoken = true }
                }.buttonStyle(.bordered)
            }
            Group {
                Button { open(.camera) } label: {
                    Label("Take photo", systemImage: "camera")
                        .font(.title3.bold()).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .background(Color(red: 0.045, green: 0.105, blue: 0.19), in: RoundedRectangle(cornerRadius: 15))
                }
                AdaptiveRow(spacing: 10) {
                    CaptureTile(title: "Photos", symbol: "photo") { open(.library) }
                    CaptureTile(title: "Scan form", symbol: "doc.text") { open(.scan, Finding(isForm: true)) }
                    CaptureTile(title: "Add note", symbol: "note.text") { open(.note) }
                }
            }.disabled(busy).opacity(busy ? 0.45 : 1)
        }
    }

    private var items: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Captured items").font(.title2.bold())
                Text(String(job.findings.count)).font(.subheadline.bold())
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Color.credBlue.opacity(0.08), in: Capsule())
            }.padding(.bottom, 10)
            Divider()
            ForEach(job.findings) { item in
                Button { open(.edit, item) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 14) {
                            if let first = item.photoIDs.first, let image = photoPreview(archive, item.displayed(first), size: 180) {
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: 58, height: 48).clipShape(RoundedRectangle(cornerRadius: 8))
                            } else {
                                Image(systemName: "note.text").foregroundStyle(Color.credBlue)
                                    .frame(width: 58, height: 48).background(Color.credBlue.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.displayTitle).font(.headline).lineLimit(2)
                                Text(item.countLabel).font(.subheadline).foregroundStyle(Color.credMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Color.credMuted)
                        }
                    }.padding(.vertical, 10).contentShape(Rectangle())
                }
                Divider()
            }
        }.disabled(busy)
    }

    @ViewBuilder private var footer: some View {
        if let recovered {
            Button { open(.edit, recovered.item) } label: { ActionFace(label: "Resume unsaved item") }
        } else if screen == .export, let pdf {
            ShareLink(item: pdf) { ActionFace(label: "Share PDF", icon: "square.and.arrow.up") }
        } else if screen == .review {
            Button { screen = .approve } label: { ActionFace(label: "Continue to Approve", forward: true) }
                .disabled(!job.readyForApproval).opacity(job.readyForApproval ? 1 : 0.45)
        } else {
            Button { command.stop(); screen = .review } label: { ActionFace(label: job.reviewLabel, forward: true) }
                .disabled(job.findings.isEmpty || busy).opacity(job.findings.isEmpty || busy ? 0.45 : 1)
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(job.asset).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    if checked && !waitingForUnlock && failure.isEmpty {
                        SaveStateLabel(state: SaveState(job: job, connected: account != nil,
                                                        problem: !syncMessage.isEmpty))
                            .font(.subheadline.weight(.medium))
                    }
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
                if account != nil && !syncMessage.isEmpty { Text(syncMessage).font(.footnote).foregroundStyle(Color.credMuted) }
                captureControls
                if let checklist = job.checklist {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(checklist.name).font(.title3.bold())
                        if checklist.requirePhotos { Text("A photo is required for each item.").font(.footnote) }
                        ForEach(checklist.sections) { section in
                            Text(section.name).font(.headline)
                            let prompts = section.titles
                            ForEach(prompts, id: \.self) { name in
                                let item = job.guidedItem(name)
                                Button { open(.edit, item) } label: {
                                    Label(name, systemImage: item.hasEvidence ? "checkmark.circle.fill" : "circle")
                                }.padding(.vertical, 5)
                            }
                        }
                    }.disabled(busy)
                }
                if job.kind == .forklift {
                    VStack(alignment: .leading, spacing: 12) {
                        let total = Step.allCases.count
                        ProgressView("\(total - job.missing.count) of \(total) checks recorded",
                                     value: Double(total - job.missing.count), total: Double(total))
                        ForEach(Step.allCases, id: \.self) { step in
                            Button { open(.edit, job.entry(step)) } label: {
                                Label(step.rawValue, systemImage: job.missing.contains(step) ? "circle" : "checkmark.circle.fill")
                            }
                        }
                    }.disabled(busy)
                }
                items
            }.frame(maxWidth: 620, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 10)
        }.id(screen).disabled(!checked || recovered != nil)
    }

    var body: some View {
        VStack(spacing: 0) {
            CredHeader(stage: screen, back: {
                if handsScreen { leaveVoice(); return }
                switch screen {
                case .capture: command.stop(); dismiss()
                case .review: screen = .capture
                case .export:
                    if let pdf { Report.discardExport(pdf) }
                    dismiss()
                case .approve: screen = .review
                }
            }) {
                if handsScreen, let item = spokenItem {
                    Button("Edit item") { leaveVoice(); open(.edit, item) }
                }
                Button("Inspection details") { details = true }
                if !handsScreen && screen == .capture && job.isApproved {
                    Button("Open approved PDF") { openApprovedPDF() }
                        .disabled(!checked || busy || recovered != nil)
                }
                if screen == .export {
                    Button("Edit report") { confirmEdit = true }
                } else if screen != .capture {
                    Button("Return to capture") { screen = .capture }
                }
            }
            switch screen {
            case .capture:
                if handsScreen { hands } else { page }
            case .review:
                ReviewScreen(job: job, edit: { open(.edit, $0) }, add: { screen = .capture }, commit: commit)
            case .approve:
                ApproveScreen(job: job, savedSignature: preferences.signature, finish: approve)
            case .export:
                if let pdf { ExportScreen(job: job, file: pdf, syncMessage: syncMessage, edit: { confirmEdit = true }) }
            }
            if screen != .approve && !handsScreen { footer.bottomBar().disabled(!checked) }
        }
        .background(screen == .capture ? Color.credSurface : Color.credPage)
        .foregroundStyle(Color.credInk).tint(Color.credBlue)
        .buttonStyle(.plain)
        .toolbar(.hidden, for: .navigationBar)
        .settingsError($revisionError)
        .confirmationDialog("Edit this report?", isPresented: $confirmEdit, titleVisibility: .visible) {
            Button("Create editable revision", action: editApproved)
        } message: {
            Text("The signed original stays unchanged. Edit items and photos in Capture, then review and approve again.")
        }
        .alert("Inspection details", isPresented: $details) {
            Button("Done", role: .cancel) {}
        } message: {
            Text([job.asset, job.templateTitle, job.customer, job.inspector, job.date.formatted()].filter { !$0.isEmpty }.joined(separator: "\n"))
        }
        .confirmationDialog("Discard this unsaved item?", isPresented: $discardSpoken, titleVisibility: .visible) {
            Button("Discard item", role: .destructive) { _ = handle(.cancel) }
        }
        .task(id: pendingSync) { await syncSavedEvidence() }
        .onDisappear { interruption.cancel(); command.stop() }
        .onChange(of: screen) { old, new in
            if old == .export && new != .export, let file = pdf {
                Report.discardExport(file)
                pdf = nil
            }
        }
        .fullScreenCover(isPresented: $snap, onDismiss: {
            if phase == .active && restartVoice && handsScreen {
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
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { event in
            guard handsScreen, let raw = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                interruption.begin(listening: command.handsFree)
                if command.handsFree { command.stop("Voice paused. Repeat the last unfinished command after the call.") }
            } else if type == .ended {
                let options = AVAudioSession.InterruptionOptions(rawValue:
                    event.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                if interruption.end(allowed: options.contains(.shouldResume)), !snap, !requestingCamera {
                    command.listen(handle, reply: "Voice resumed. Repeat any unfinished command.")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { event in
            guard handsScreen, let raw = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            interruption.cancel()
            restartVoice = false
            command.stop("Audio device disconnected. Tap Resume when ready.")
        }
        .task {
            guard !checked else { return }
            do {
                recovered = try archive.pendingDraft(for: job)
                checked = true
                if recovered == nil && job.isApproved { openApprovedPDF() }
            }
            catch { failure = "Could not recover the draft. Editing paused." }
        }
        .fullScreenCover(item: $editing) { item in
            Editor(item: item, launch: launch, jobID: job.id, pending: recovered?.pendingSpeech ?? "",
                   cleared: { recovered = nil; spokenItem = nil; waitingForUnlock = false }) { updated in
                var next = job
                guard !job.needsPhoto || !updated.photoIDs.isEmpty else { throw SettingsError.photo }
                next.save(updated)
                try commit(next)
                if screen != .capture { screen = .review }
                failure = ""
            }
        }
    }

    // Upload saved evidence in the foreground. Pulling changed web rows is
    // deferred to the dashboard so a remote update never replaces an open editor.
    private var pendingSync: Inspection? {
        guard account != nil, checked, phase == .active, editing == nil, recovered == nil,
              spokenItem == nil, !snap, job.needsSync, !job.findings.isEmpty else { return nil }
        return job
    }

    private func syncSavedEvidence() async {
        guard let account, pendingSync != nil else { return }
        var wait = 2
        let original = job
        syncMessage = ""
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, original == job, pendingSync != nil else { return }
                let verified = try await WorkspaceAPI(account).reconcile(original, archive: archive)
                try Task.checkCancellation()
                guard verified.findings == original.findings, verified.signature == original.signature, original == job, pendingSync != nil else {
                    syncMessage = "Return to the dashboard to check web changes."
                    return
                }
                try archive.applyVerified(verified, replacing: original, jobs: &jobs)
                syncMessage = ""
                return
            } catch {
                if Task.isCancelled { return }
                guard error is URLError || (error as? SyncFailure) == .temporary else {
                    syncMessage = error.localizedDescription
                    return
                }
                syncMessage = SyncFailure.temporary.localizedDescription
                wait = min(120, wait * 2)
            }
        }
    }

    private func openApprovedPDF() {
        do {
            command.stop()
            try archive.checkFiles(job)
            let file = try Report.export(job, archive: archive)
            if let pdf { Report.discardExport(pdf) }
            pdf = file
            screen = .export
            failure = ""
        } catch { failure = error.localizedDescription }
    }

    private func approve(_ next: Inspection) throws {
        try archive.checkFiles(next)
        let output = try Report.export(next, archive: archive, signing: true)
        do { try commit(next) } catch {
            Report.discardExport(output)
            if let id = next.signature?.copyID { try? FileManager.default.removeItem(at: archive.signedPDF(id)) }
            throw error
        }
        pdf = output
        screen = .export
        failure = ""
    }
}

struct Editor: View {
    @Environment(\.inspectionArchive) private var archive
    @State var item: Finding
    let save: (Finding) throws -> Void
    let jobID: UUID
    let pending: String
    let cleared: () -> Void
    let launch: Launch
    let initialItem: Finding
    init(item: Finding, launch: Launch, jobID: UUID, pending: String, cleared: @escaping () -> Void, save: @escaping (Finding) throws -> Void) {
        self.initialItem = item
        self.launch = launch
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

    @State private var closing = false

    func checkpoint() {
        guard !closing else { return }
        do { try archive.checkpoint(Recovery(inspectionID: jobID, item: item, pendingSpeech: voice.partial)) }
        catch { failure = "Draft could not be saved. " + error.localizedDescription }
    }

    func finishEditor() throws {
        closing = true
        do { try archive.clearDraft(jobID) }
        catch { closing = false; throw error }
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
            // The picker or scanner may deliver many images in a single UI update.
            checkpoint()
        } catch { failure = error.localizedDescription }
    }

    @State private var gallery = false
    @State private var scanning = false
    @State private var selected: UUID?
    @State private var removing = false
    @State private var discard = false
    @FocusState private var typing: Bool
    private var currentID: UUID? { selected.flatMap { item.photoIDs.contains($0) ? $0 : nil } ?? item.photoIDs.first }

    private func openCamera() {
        typing = false
        Task {
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                failure = "Allow camera access in Settings or choose photos."
                return
            }
            if item.isForm == true && VNDocumentCameraViewController.isSupported { scanning = true }
            else if UIImagePickerController.isSourceTypeAvailable(.camera) { camera = true }
            else { failure = "Camera unavailable. Choose photos instead." }
        }
    }

    private func cancel() {
        do {
            voice.stop()
            try finishEditor()
            for id in added { try? FileManager.default.removeItem(at: archive.photo(id)) }
        } catch { failure = error.localizedDescription }
    }

    private var header: some View {
        CredHeader(stage: .capture, back: {
            if item != initialItem || !voice.partial.isEmpty || (launch == .edit && item.hasEvidence) { discard = true }
            else { cancel() }
        }) {
            Button("Choose photos") { gallery = true }.disabled(voice.recording)
            if let id = currentID {
                if id != item.photoIDs.first {
                    Button("Make first photo") { item.makeCover(id) }
                }
                if item.displayed(id) != id {
                    Button("Restore original") { item.mark(id, copy: nil) }
                }
                Button("Remove photo", role: .destructive) { removing = true }
            }
        }.disabled(loading)
    }

    private var noteEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Item note").font(.headline)
            HStack {
                TextField("Describe the condition", text: $item.note, axis: .vertical)
                    .lineLimit(1...8).focused($typing).padding(.leading, 12)
                Button {
                    typing = false
                    if voice.recording { voice.finish() } else { voice.start() }
                } label: {
                    Image(systemName: voice.recording ? "stop.circle.fill" : "mic")
                        .font(.title3.bold()).foregroundStyle(Color.credBlue).frame(width: 44, height: 44)
                }.accessibilityLabel(voice.recording ? "Stop dictation" : "Dictate note")
                    .disabled(!voice.recording && !voice.partial.isEmpty)
            }.frame(minHeight: 48).outlined()
            if !voice.status.isEmpty { Text(voice.status).font(.caption) }
            if !voice.partial.isEmpty {
                Text(voice.partial)
                if !voice.recording {
                    HStack {
                        Button("Apply transcript") { item.dictate(voice.partial); voice.partial = "" }
                        Button("Discard", role: .destructive) { voice.partial = "" }
                    }.buttonStyle(.bordered)
                }
            }
        }
    }

    private var rating: some View {
        Menu {
            Button("Unrated") { item.severity = nil }
            ForEach(Severity.allCases, id: \.self) { level in
                Button(level.rawValue.capitalized) { item.severity = level }
            }
        } label: {
            HStack {
                Text("Severity").font(.headline)
                Spacer()
                if let level = item.severity {
                    Circle().fill(level == .low ? Color.green : level == .medium ? Color.orange : Color.red)
                        .frame(width: 11, height: 11)
                }
                Text(item.severity?.rawValue.capitalized ?? "Unrated")
                Image(systemName: "chevron.down").font(.subheadline)
            }.padding(.horizontal, 12).frame(minHeight: 48).outlined()
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                VStack(alignment: .leading, spacing: 4) {
                    if let step = item.step {
                        Text(step.rawValue).font(.title.bold())
                        Text(step.prompt).font(.footnote)
                    } else {
                        TextField(item.isForm == true ? "Scanned form" : "Item title",
                                  text: Binding(get: { item.name ?? "" }, set: { item.name = $0 }))
                            .font(.title.bold()).accessibilityLabel("Item title")
                    }
                    Text(item.countLabel).foregroundStyle(Color.credMuted)
                }
                PhotoEditor(item: $item, added: $added, camera: openCamera, library: { gallery = true },
                            selected: $selected, removing: $removing)
                    .disabled(voice.recording || loading)
                if loading { ProgressView() }
                noteEditor
                if item.isForm != true { rating }
                if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
            }.frame(maxWidth: 620, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 8)
        }.scrollDismissesKeyboard(.interactively)
    }

    var body: some View {
        let blocked = !item.hasEvidence || voice.recording || !voice.partial.isEmpty || loading
        VStack(spacing: 0) {
            header
            content
            Button {
                do {
                    try save(item)
                    // Once committed, cancellation must never unlink saved evidence.
                    added.removeAll()
                    try finishEditor()
                }
                catch { failure = error.localizedDescription }
            } label: { ActionFace(label: "Save item", icon: "checkmark") }
                .disabled(blocked).opacity(blocked ? 0.45 : 1).bottomBar()
        }
        .background(Color.credSurface).foregroundStyle(Color.credInk).tint(Color.credBlue)
        .buttonStyle(.plain)
        .interactiveDismissDisabled()
        .confirmationDialog("Discard changes?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { cancel() }
        }
        .task {
            guard !restored else { return }
            restored = true
            voice.partial = pending
            await Task.yield()
            guard !Task.isCancelled else { return }
            switch launch {
            case .camera, .scan: openCamera()
            case .library: gallery = true
            case .note: typing = true
            case .edit: break
            }
        }
        .onChange(of: item) { _, _ in checkpoint() }
        .onChange(of: voice.partial) { _, _ in checkpoint() }
        .photosPicker(isPresented: $gallery, selection: $selection, maxSelectionCount: 30,
                      selectionBehavior: .ordered, matching: .images)
        .fullScreenCover(isPresented: $scanning) {
            DocumentScanner { scan, message in
                scanning = false
                if let message { failure = message }
                if let scan {
                    let start = item.photoIDs.count
                    for page in 0..<scan.pageCount { autoreleasepool { attach(scan.imageOfPage(at: page)) } }
                    if item.photoIDs.count - start < scan.pageCount { failure = "Some pages could not be saved. Check the scan." }
                }
            }.ignoresSafeArea()
        }
        .onChange(of: selection) { _, value in
            guard !value.isEmpty else { return }
            loading = true
            Task {
                defer { loading = false; selection = [] }
                let before = item.photoIDs.count
                for choice in value {
                    if let data = try? await choice.loadTransferable(type: Data.self) {
                        autoreleasepool { attach(importImage(data, form: item.isForm == true)) }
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
            if state == .background {
                if item != initialItem || !voice.partial.isEmpty { checkpoint() }
                voice.stop()
            }
        }
        .onDisappear { voice.stop() }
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
