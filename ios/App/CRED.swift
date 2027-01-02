import SwiftUI
import UIKit
import VisionKit
import PhotosUI
import AVFoundation

let deviceArchive = Archive(directory: URL.applicationSupportDirectory.appendingPathComponent("CRED"))

@main
struct CREDApp: App {
    var body: some Scene { WindowGroup { DemoInspection().environment(\.inspectionArchive, deviceArchive) } }
}

struct Workspace: View {
    @Environment(\.inspectionArchive) private var archive
    @Binding var jobs: [Inspection]
    let index: Int
    let preferences: Preferences
    let account: LinkedWorkspace?
    private struct SyncAttempt: Equatable {
        let pending: Inspection?
        let retry: Int
    }
    @State private var syncRetry = 0
    @State private var syncMessage = ""
    @State private var showingAssets = false
    @State private var assetRequest = ""
    @State private var didOfferAssets = false
    @State private var handsScreen = false
    @State private var discardSpoken = false
    @State private var restartVoice = false
    @State private var revisionIndex: Int?
    @State private var confirmEdit = false
    @State private var revisionError = ""
    private var storedJob: Inspection { jobs[revisionIndex ?? index] }
    var job: Inspection { (try? journal?.projected(storedJob)) ?? storedJob }
    @State private var journal: VoiceJournal?
    @State private var scope = UUID()
    @State private var editorResume = false
    @State private var visible = false

    private func editApproved() {
        do {
            let draft = try archive.revision(of: job)
            let next = jobs + [draft]
            try archive.write(next)
            jobs = next
            revisionIndex = next.count - 1
            journal = nil
            spokenItem = nil
            waitingForUnlock = false
            syncMessage = ""
            screen = .capture
        } catch { revisionError = error.localizedDescription }
    }
    @State private var editing: Finding?
    @ObservedObject var command: Voice
    @Environment(\.scenePhase) private var phase
    @State private var recovered: Recovery?
    @State private var checked = false
    @State private var failure = ""
    @State private var pdf: URL?

    @State private var spokenItem: Finding?
    @State private var spokenArea = ""
    @State private var videoMode = false
    @State private var savingVideo = false
    @State private var snap = false
    @State private var photoReply: String?
    @State private var requestingCamera = false
    @State private var waitingForUnlock = false

    private func persistJournal(_ next: VoiceJournal) throws {
        try archive.writeVoiceJournal(next)
        journal = next.isEmpty ? nil : next
        spokenItem = next.pending
        waitingForUnlock = !next.changes.isEmpty
    }

    func stage(_ item: Finding) throws {
        var next = journal ?? VoiceJournal(inspectionID: job.id)
        next.pending = item
        try persistJournal(next)
    }

    private func flushVoice() {
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        do {
            var copy = jobs
            try archive.flushVoiceJournal(job.id, jobs: &copy)
            jobs = copy
            journal = try archive.voiceJournal(job.id)
            spokenItem = journal?.pending
            waitingForUnlock = !(journal?.changes.isEmpty ?? true)
        } catch { failure = "Voice items are stored on this device but could not be applied: " + error.localizedDescription }
    }

    private func bindVoice() {
        if visible && checked && !showingAssets && preferences.voice && screen == .capture && !job.isApproved &&
            recovered == nil && editing == nil && !snap && !requestingCamera && !details && !confirmEdit && !discardSpoken {
            command.setContext(scope, hasDraft: { spokenItem != nil }, context: {
                let recent = job.findings.suffix(4).map { item in
                    "\(item.displayTitle.prefix(80)): \(item.note.prefix(180))"
                }.joined(separator: "\n")
                let draft = spokenItem.map { item in
                    "\(item.displayTitle.prefix(80)), \(item.severity?.rawValue ?? "unrated"), \(item.note.suffix(400)), \(item.photoIDs.count) photos"
                } ?? "none"
                return "Area: \(spokenArea). Draft: \(draft). Saved count: \(job.findings.count). Most recent:\n\(recent)"
            }) { intent in
                guard visible, screen == .capture, editing == nil, !snap, !requestingCamera, !job.isApproved else {
                    return "Open an editable inspection to capture items."
                }
                handsScreen = true
                return handle(intent)
            }
            command.assetAction = { words in
                guard !showingAssets, !waitingForUnlock, AssetEditor.recognizes(words) else { return false }
                assetRequest = words
                showingAssets = true
                return true
            }
            if command.enterInspection(job.id) { handsScreen = true }
        } else { command.clearContext(scope) }
    }

    func handle(_ intent: VoiceIntent) -> String? {
        do {
            switch intent {
            case .wake: return "Ready. What would you like to capture?"
            case .readAll:
                let parts = VoiceWalkthrough.readback(job.findings, pending: spokenItem)
                guard !parts.isEmpty else { return "There are no findings yet." }
                command.readFindings(parts)
                return nil
            case .finishCapture, .saveAndReview:
                guard phase == .active, UIApplication.shared.isProtectedDataAvailable else {
                    return "Unlock your phone and open CRED to review the inspection."
                }
                if spokenItem != nil {
                    guard intent == .saveAndReview else {
                        return VoiceWalkthrough.reviewPrompt
                    }
                    let result = handle(.confirm)
                    guard spokenItem == nil && !waitingForUnlock else { return result }
                }
                guard !waitingForUnlock else { return "Wait for your saved findings to update before reviewing." }
                guard !job.findings.isEmpty else { return "Add a finding before starting review." }
                leaveVoice()
                screen = .review
                return nil
            case .located(let area, let words):
                guard spokenItem == nil else { return "Save or cancel the current item first." }
                let room = String(area.prefix(120))
                try stage(VoiceWalkthrough.finding(in: job, area: room, words: words))
                spokenArea = room
                return VoiceWalkthrough.observationReply(room)
            case .area(let area):
                guard spokenItem == nil else { return "Save or cancel the current item first." }
                spokenArea = String(area.prefix(120))
                return "Area set to " + spokenArea + "."
            case .rating(let rating):
                guard var draft = spokenItem else { return "Start an item first." }
                draft.severity = rating
                try stage(draft)
                return "Severity set to " + rating.rawValue + "."
            case .readLast:
                guard let last = job.findings.last else { return "No saved findings yet." }
                return last.displayTitle + ". " + last.note
            case .stop: return nil
            case .next:
                if let step = job.missing.first { return "Next, " + step.rawValue }
                if let prompt = job.nextPrompt { return "Next, " + prompt }
                return "Review your findings."
            case .cancel:
                guard let discarded = spokenItem else { return "No pending item." }
                var next = journal ?? VoiceJournal(inspectionID: job.id)
                next.pending = nil
                try persistJournal(next)
                for clip in discarded.clips where !job.findings.contains(where: { $0.clips.contains(clip) }) {
                    archive.eraseClip(clip.id)
                }
                failure = ""
                return "Draft discarded."
            case .confirm:
                guard let draft = spokenItem, draft.hasEvidence else { return "Nothing to save." }
                guard !job.needsPhoto || !draft.photoIDs.isEmpty else {
                    failure = SettingsError.photo.localizedDescription
                    return failure
                }
                var next = journal ?? VoiceJournal(inspectionID: job.id, pending: draft)
                try next.confirm(in: storedJob)
                try persistJournal(next)
                failure = ""
                flushVoice()
                if waitingForUnlock {
                    return UIApplication.shared.isProtectedDataAvailable
                        ? "Item saved on this device, but the report could not update. Check the screen."
                        : "Item saved on this device. I will update the report when you unlock."
                }
                return "Item saved."
            case .named(let name):
                guard spokenItem == nil else { return "Save or cancel this item first." }
                var draft = job.namedItem(name)
                if !spokenArea.isEmpty, draft.step == nil { draft.name = spokenArea + " — " + name }
                try stage(draft)
                return "Ready. Take a photo or add a note."
            case .new(let words):
                guard spokenItem == nil else { return "Save item, add note, or cancel item first." }
                try stage(VoiceWalkthrough.finding(in: job, area: spokenArea, words: words))
                if job.profile?.property == true { return VoiceWalkthrough.observationReply(spokenArea) }
            case .append(let words):
                var draft = spokenItem ?? Finding()
                draft.dictate(words)
                try stage(draft)
                return VoiceWalkthrough.noteReply
            case .photo, .video:
                videoMode = intent == .video
                guard phase == .active, UIImagePickerController.isSourceTypeAvailable(.camera) else {
                    failure = "Open the app on a device with a camera."
                    return failure
                }
                photoReply = nil
                restartVoice = command.handsFree
                command.stop()
                requestingCamera = true
                Task {
                    let allowed: Bool
                    if videoMode { allowed = await VideoRecorder.permission() }
                    else { allowed = await AVCaptureDevice.requestAccess(for: .video) }
                    requestingCamera = false
                    if allowed && phase == .active && handsScreen { snap = true }
                    else {
                        failure = videoMode ? "Check camera and microphone access." : "Camera unavailable. Check camera permissions."
                        bindVoice()
                        if restartVoice && phase == .active { command.arm() }
                        restartVoice = false
                    }
                }
                return nil
            case .unknown: return "Say add finding, add note, take photo, or save item."
            }
            guard let draft = spokenItem else { return nil }
            return VoiceWalkthrough.draftReply(draft)
        } catch {
            failure = error.localizedDescription
            return "Could not finish saving. Check the screen."
        }
    }

    func receivePhoto(_ image: UIImage) {
        do {
            guard let data = image.jpegData(compressionQuality: 0.88) else {
                failure = "Photo unavailable."
                return
            }
            try VoiceWalkthrough.attach(data, to: spokenItem, archive: archive) { try stage($0) }
            failure = ""
        } catch { failure = error.localizedDescription }
    }

    var busy: Bool { requestingCamera || snap || spokenItem != nil || waitingForUnlock || !command.partial.isEmpty }

    private func saveAssets(_ profile: AssetProfile, customer: String) throws {
        var next = storedJob
        guard !next.isApproved, !waitingForUnlock else { throw CocoaError(.fileWriteNoPermission) }
        let before = next.profile?.files ?? []
        next = next.approvalDraft(inspector: next.inspector)
        if next.web == nil && next.findings.isEmpty {
            next.customer = customer
            if next.asset == profile.kind.capitalized + " inspection",
               let identifier = [profile.identifier, "VIN", "Serial number", "Asset ID"].compactMap({ profile.fields[$0] }).first(where: { !$0.isEmpty }) {
                next.asset = String((next.asset + " — " + identifier).prefix(170))
            }
        }
        next.profile = profile
        try commit(next)
        for file in Set(before).subtracting(profile.files) { try? FileManager.default.removeItem(at: archive.photo(file)) }
    }

    func commit(_ next: Inspection) throws {
        var copy = jobs
        copy[revisionIndex ?? index] = next
        copy[revisionIndex ?? index].modifiedAt = Date()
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
        guard !waitingForUnlock else { failure = "Unlock to apply your saved voice items first."; return }
        do {
            if let pending = spokenItem {
                try archive.checkpoint(Recovery(inspectionID: job.id, item: pending, pendingSpeech: ""))
                recovered = try archive.recover(job.id)
                var next = journal ?? VoiceJournal(inspectionID: job.id)
                next.pending = nil
                try persistJournal(next)
            }
            editorResume = command.handsFree
            command.clearContext(scope)
            command.stop()
            launch = mode
            editing = item
        } catch { failure = error.localizedDescription }
    }

    private func startVoice() {
        failure = ""
        handsScreen = true
        bindVoice()
        command.arm()
    }

    private func leaveVoice() {
        handsScreen = false
        restartVoice = false
    }

    private var hands: some View {
        HandsFreeCapture(job: job, draft: spokenItem, voice: command, failure: failure,
                         pendingUnlock: waitingForUnlock, cameraBusy: requestingCamera || snap,
                         takePhoto: { _ = handle(.photo) }, takeVideo: { _ = handle(.video) },
                         toggle: { if command.handsFree { command.stop("Paused") } else { startVoice() } },
                         edit: {
                             if let item = spokenItem { open(.edit, item) }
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
                if waitingForUnlock { Text("Saved voice items will apply when unlocked.").foregroundStyle(.orange) }
                Text(pending.countLabel + " · " + (pending.severity?.rawValue ?? "Unrated"))
                AdaptiveRow {
                    Button("Edit item") { open(.edit, pending) }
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
                    CaptureTile(title: "Record video", symbol: "video") { open(.video) }
                    CaptureTile(title: "Choose videos", symbol: "film") { open(.videos) }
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
            if job.canShareReport {
                ShareLink(item: pdf) { ActionFace(label: "Share PDF", icon: "square.and.arrow.up") }
            } else if pendingSync != nil && !syncMessage.isEmpty {
                Button { syncRetry += 1 } label: { ActionFace(label: "Retry sync") }
            }
        } else if screen == .review {
            Button { screen = .approve } label: { ActionFace(label: "Continue to Approve", forward: true) }
                .disabled(!job.readyForApproval).opacity(job.readyForApproval ? 1 : 0.45)
        } else {
            Button { screen = .review } label: { ActionFace(label: job.reviewLabel, forward: true) }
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
                if !job.isApproved {
                    Button { showingAssets = true } label: {
                        HStack {
                            if let id = job.profile?.cover, let image = photoPreview(archive, id, size: 240) {
                                Image(uiImage: image).resizable().scaledToFill().frame(width: 76, height: 60).clipped().cornerRadius(8)
                            }
                            VStack(alignment: .leading) {
                                Label("Asset details & photos", systemImage: "camera").bold()
                                if let p = job.profile {
                                    Text(p.populated.prefix(3).compactMap { p.fields[$0] }.joined(separator: " · "))
                                        .font(.caption).lineLimit(2)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.reportCard()
                    }.disabled(waitingForUnlock)
                }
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
                case .capture: dismiss()
                case .review: screen = .capture
                case .export:
                    if let pdf { Report.discardExport(pdf) }
                    dismiss()
                case .approve: screen = .review
                }
            }) {
                if handsScreen, let item = spokenItem {
                    Button("Edit item") { open(.edit, item) }
                }
                if checked && screen == .capture && !job.isApproved && !waitingForUnlock {
                    Button("Asset details & photos") { showingAssets = true }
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
        .modifier(AssetPresentation(active: $showingAssets, request: $assetRequest, inspection: storedJob,
            archive: archive, voice: command, guided: handsScreen, save: saveAssets, closed: {
                bindVoice()
                if handsScreen { command.askAsset(VoiceWalkthrough.capturePrompt) }
            }))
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
        .task(id: SyncAttempt(pending: pendingSync, retry: syncRetry)) { await syncSavedEvidence() }
        .onAppear { visible = true; bindVoice() }
        .onDisappear { visible = false; command.clearContext(scope) }
        .onChange(of: checked) { _, value in
            bindVoice()
            if value && !didOfferAssets && storedJob.profile?.pendingSetup == true && !job.isApproved && recovered == nil {
                didOfferAssets = true
                showingAssets = true
            }
        }
        .onChange(of: showingAssets) { _, active in
            if active { command.clearContext(scope) }
        }
        .onChange(of: details) { _, _ in bindVoice() }
        .onChange(of: confirmEdit) { _, _ in bindVoice() }
        .onChange(of: discardSpoken) { _, _ in bindVoice() }
        .onChange(of: screen) { old, new in
            bindVoice()
            if old == .export && new != .export, let file = pdf {
                Report.discardExport(file)
                pdf = nil
            }
        }
        .fullScreenCover(isPresented: $snap, onDismiss: {
            bindVoice()
            if phase == .active && restartVoice {
                command.arm(reply: photoReply)
            }
            restartVoice = false
        }) {
            if videoMode {
                VideoRecorder { url in
                    guard let url else { snap = false; return }
                    guard !savingVideo else { return }
                    savingVideo = true
                    let owner = job.id
                    Task {
                        defer {
                            try? FileManager.default.removeItem(at: url)
                            savingVideo = false
                            snap = false
                        }
                        do {
                            let clip = try await ClipCodec.compress(url, into: archive)
                            do {
                                guard job.id == owner && !job.isApproved else { throw SyncFailure.conflict }
                                var draft = spokenItem ?? Finding()
                                draft.clips.append(clip)
                                try stage(draft)
                            } catch { archive.eraseClip(clip.id); throw error }
                            failure = ""
                            photoReply = "Video added. Add a note or save item."
                        } catch {
                            failure = error.localizedDescription
                            photoReply = "Could not add the video."
                        }
                    }
                }.ignoresSafeArea().overlay {
                    if savingVideo { ProgressView("Saving video…").padding().background(.regularMaterial) }
                }
            } else {
                Camera { image in
                    if let image {
                        receivePhoto(image)
                        photoReply = failure.isEmpty ? VoiceWalkthrough.photoReply : "Could not add photo."
                    }
                    snap = false
                }.ignoresSafeArea()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            flushVoice()
        }
        .task {
            guard !checked else { return }
            do {
                journal = try archive.voiceJournal(storedJob.id)
                if let journal { _ = try journal.projected(storedJob) }
                spokenItem = journal?.pending
                waitingForUnlock = !(journal?.changes.isEmpty ?? true)
                flushVoice()
                recovered = try archive.pendingDraft(for: storedJob)
                // The handoff to a manual editor may have crashed between writes.
                if let recovered, recovered.item == spokenItem, recovered.pendingSpeech.isEmpty,
                   var next = journal {
                    next.pending = nil
                    try persistJournal(next)
                }
                checked = true
                if recovered == nil && job.isApproved { openApprovedPDF() }
                else if ProcessInfo.processInfo.arguments.contains("review") { screen = .review }
                else if ProcessInfo.processInfo.arguments.contains("approve") { screen = .approve }
            }
            catch { failure = "Could not recover the draft. Editing paused." }
        }
        .fullScreenCover(item: $editing, onDismiss: {
            bindVoice()
            if editorResume && preferences.voice && phase == .active { command.arm() }
            editorResume = false
        }) { item in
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
        guard !showingAssets, account != nil, checked, phase == .active, editing == nil, recovered == nil,
              spokenItem == nil, !waitingForUnlock, !snap, job.needsSync, (!job.findings.isEmpty || job.assetPending) else { return nil }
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
            command.clearContext(scope)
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
    @State private var addedClips: [VideoClip] = []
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
            for clip in addedClips { archive.eraseClip(clip.id) }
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

    @State private var addingStep = false
    @State private var nextStepText = ""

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
            if !item.note.trimmed.isEmpty && !item.note.localizedCaseInsensitiveContains("Suggested next step:") {
                Button {
                    nextStepText = ""
                    addingStep = true
                } label: {
                    Label("Add suggested next step", systemImage: "plus.circle").font(.subheadline)
                }.foregroundStyle(Color.credBlue).disabled(voice.recording || !voice.partial.isEmpty)
                    .alert("Suggested next step", isPresented: $addingStep) {
                        TextField("Recommended action", text: $nextStepText)
                        Button("Add") { item.note += "\nSuggested next step: " + nextStepText.trimmed }
                            .disabled(nextStepText.trimmed.isEmpty)
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("This will appear in your item note and in the report.")
                    }
            }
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
                if item.isForm != true {
                    VideoEvidence(item: $item, loading: $loading, failure: $failure, added: $addedClips,
                                  launch: launch, checkpoint: checkpoint)
                        .disabled(voice.recording || loading)
                }
                if loading { ProgressView() }
                noteEditor.disabled(loading)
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
                    for clip in addedClips where !item.clips.contains(clip) { archive.eraseClip(clip.id) }
                    addedClips.removeAll()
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
            case .edit, .video, .videos: break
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
    var crop = false
    let finish: (UIImage?) -> Void
    func makeCoordinator() -> Delegate { Delegate(finish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.allowsEditing = crop
        picker.delegate = context.coordinator
        picker.showsCameraControls = true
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
            complete((info[.editedImage] ?? info[.originalImage]) as? UIImage)
        }
    }
}

struct DemoInspection: View {
    @StateObject private var voice = Voice()
    @State private var jobs: [Inspection] = []
    var body: some View {
        NavigationStack {
            if !jobs.isEmpty {
                Workspace(jobs: $jobs, index: 0, preferences: Preferences(), account: nil, command: voice)
            }
        }.preferredColorScheme(.light).tint(Color.credBlue)
        .task {
            guard jobs.isEmpty else { return }
            let archive = deviceArchive
            try? FileManager.default.createDirectory(at: archive.directory, withIntermediateDirectories: true)
            var job = Inspection(asset: "2022 Ford F-150", customer: "Vehicle inspection", inspector: "Alex Morgan")
            job.business = Business(name: "Northline Auto")
            job.design = ReportDesign()
            var item = Finding(note: "Scratches on the left rear bumper.\nSuggested next step: Request a refinishing estimate.", severity: .medium, name: "Rear bumper")
            for photo in DesignSample.photos {
                let id = UUID()
                try? photo.jpegData(compressionQuality: 0.9)?.write(to: archive.photo(id))
                item.photoIDs.append(id)
            }
            job.save(item)
            job.save(Finding(note: "All four tires have even tread wear.", name: "Tire condition"))
            job.save(Finding(note: "Headlights, brake lights and turn signals operate correctly.", name: "Exterior lights"))
            let ink = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 60)).image { _ in
                ("Alex Morgan" as NSString).draw(at: CGPoint(x: 12, y: 3), withAttributes: [
                    .font: UIFont(name: "SnellRoundhand", size: 32) ?? UIFont.italicSystemFont(ofSize: 28),
                    .foregroundColor: UIColor.black])
            }
            if ProcessInfo.processInfo.arguments.contains("export"),
               let signed = job.approvedCopy(inspector: job.inspector, ink: ink.pngData() ?? Data(), confirmed: true) { job = signed; _ = try? Report.export(signed, archive: archive, signing: true) }
            try? archive.write([job])
            jobs = [job]
        }
    }
}
