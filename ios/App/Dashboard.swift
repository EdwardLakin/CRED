import PDFKit
import SwiftUI

private struct ReportBalance: View {
    let usage: ReportAllowance
    @State private var details = false
    var body: some View {
        Button { details = true } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("CRED Free").bold()
                    Spacer()
                    Text("\(usage.freeReportsUsed) of \(usage.freeReportLimit) synced")
                    Image(systemName: "chevron.right")
                }
                ProgressView(value: Double(usage.freeReportsUsed), total: Double(usage.freeReportLimit))
                if usage.freeReportsUsed == usage.freeReportLimit {
                    Text(usage.preview ? "Preview access continues · View Pro" : "Free reports used · View Pro")
                }
            }.font(.subheadline).foregroundStyle(Color.credBlue).padding(.vertical, 6)
        }
        .sheet(isPresented: $details) {
            NavigationStack {
                List {
                    Section("Your free reports") {
                        Text("\(usage.freeReportsUsed) of \(usage.freeReportLimit) completed across devices at last sync.")
                        Text("Offline reports count after sync. Drafts and photos are free. Re-exporting a completed report uses no extra credit. Deleting one won’t reset the count.")
                    }
                    Section("CRED Pro") {
                        Text("Complete unlimited standard reports with a monthly or annual subscription.")
                        if usage.preview {
                            Text("During preview you can keep completing reports for free.")
                        } else if usage.freeReportsUsed == usage.freeReportLimit {
                            Text("Pro is required for another new report. Your drafts and completed reports remain available.")
                        }
                        Text("Purchases aren’t available yet.")
                    }
                }
                .navigationTitle("Report usage")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { details = false } } }
            }
        }
    }
}

private enum DashboardRoute: Hashable {
    case newInspection, workspace(UUID), device(UUID)
}

struct HomeHeader: View {
    var back: (() -> Void)? = nil
    var settings: (() -> Void)? = nil
    var more: AnyView? = nil

    var body: some View {
        ZStack {
            CredWordmark(height: 32)
            HStack {
                if let back {
                    Button(action: back) {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }.accessibilityLabel("Back")
                }
                Spacer()
                if let more {
                    Menu { more } label: {
                        Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                    }.accessibilityLabel("More options")
                }
                if let settings {
                    Button(action: settings) {
                        Image(systemName: "gearshape").frame(width: 44, height: 44)
                    }.accessibilityLabel("Settings")
                }
            }.font(.title2.weight(.medium)).foregroundStyle(Color.credBlue)
        }.padding(.horizontal, 6).padding(.bottom, 7).background(Color.credSurface)
    }
}

extension View {
    func homeStyle() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.credPage)
            .foregroundStyle(Color.credInk).buttonStyle(.plain)
            .toolbar(.hidden, for: .navigationBar)
    }
}

private struct ReportAction {
    let row: SessionChoice
    let device: Bool
    let edit: Bool
    let workspace: Bool
}

struct Dashboard: View {
    @State private var pendingAction: ReportAction?
    @State private var archiveTarget: SessionChoice?
    @State private var working = false
    let account: LinkedWorkspace?
    let connect: (LinkedWorkspace?) throws -> Void
    @StateObject private var sync = SyncProgress()
    @StateObject private var command = Voice()
    @State private var autoVoiceAttempted = false
    @State private var panel = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.inspectionArchive) private var archive
    @State private var localJobs: [Inspection] = []
    @State private var localPreferences = Preferences()
    @State private var localError = ""
    @State private var opening: SessionChoice?
    @State private var openTask: Task<Void, Never>?
    @State private var preview: PDFDocument?
    @State private var openError = ""
    @State private var jobs: [Inspection] = []
    @State private var path: [DashboardRoute] = []
    @State private var ready = false
    @State private var failure = ""
    @State private var query = ""
    @State private var filter = InspectionTab.all
    @State private var settings = false
    @State private var resumeAfterSettings = false
    @State private var preferences = Preferences()
    @AppStorage("cred.defaultInspector") private var defaultInspector = ""

    private func load() {
        do {
            preferences = try archive.loadPreferences(defaultInspector: account == nil ? defaultInspector : "")
            command.configureVoice(preferences.voiceSettings, speech: preferences.speechOptions ?? SpeechOptions())
            jobs = try archive.load()
            var loaded = jobs
            for job in jobs { try? archive.flushVoiceJournal(job.id, jobs: &loaded) }
            jobs = loaded
            if account != nil && !sync.loadedIndex {
                sync.archived = archive.archivedRows()
                sync.reports = archive.savedReports()
                sync.cached = Set(sync.reports.map(\.id))
            }
            if account != nil {
                do {
                    localPreferences = try deviceArchive.loadPreferences(defaultInspector: defaultInspector)
                    localJobs = try deviceArchive.load()
                    var loaded = localJobs
                    for job in localJobs { try? deviceArchive.flushVoiceJournal(job.id, jobs: &loaded) }
                    localJobs = loaded
                    localError = ""
                } catch { localError = "Could not open device-only inspections." }
            }
            failure = ""
            ready = true
        } catch {
            failure = "Could not open saved inspections. New writes paused. " + error.localizedDescription
        }
    }

    private var canStartByVoice: Bool {
        ready && account != nil && preferences.voice && !sync.blocked && path.isEmpty &&
        !settings && !panel && !working && pendingAction == nil && archiveTarget == nil && opening == nil && preview == nil && openError.isEmpty
    }

    private func startByVoice(_ title: String) throws -> UUID {
        guard canStartByVoice else { throw CocoaError(.userCancelled) }
        var setup = InspectionSetup()
        setup.inspector = preferences.inspector
        var profile = AssetProfile.launch(title, wake: command.wake)
        // The multi-turn confirmation supplies a display title instead of a command.
        if profile == nil, let split = title.range(of: " inspection — ") {
            let kind = String(title[..<split.lowerBound])
            let id = String(title[split.upperBound...])
            profile = AssetProfile.launch("Start a " + kind + " inspection at " + id)
        }
        setup.asset = profile.map { $0.kind.capitalized + " inspection" } ?? title
        setup.customer = String((profile?.fields.removeValue(forKey: "Customer") ?? "").prefix(120))
        guard var job = setup.makeInspection() else { throw CocoaError(.fileWriteUnknown) }
        job.profile = profile
        try start(job)
        return job.id
    }

    private func start(_ job: Inspection) throws {
        guard ready else { throw CocoaError(.fileReadUnknown) }
        var job = job
        if job.profile == nil {
            job.profile = AssetProfile(kind: job.checklist?.name ?? (job.kind == .forklift ? "forklift" : job.asset), pendingSetup: true)
        }
        preferences.applyingDefaults(to: &job)
        try archive.insert(job, into: &jobs)
        if preferences.inspector.isEmpty {
            if account == nil { defaultInspector = job.inspector }
            preferences.inspector = job.inspector
        }
        query = ""
        filter = .all
        path = [.workspace(job.id)]
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                HomeHeader(settings: {
                    resumeAfterSettings = command.handsFree
                    command.stop()
                    settings = true
                }).disabled(!ready)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Inspections").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        if ready {
                            Button { panel = true } label: {
                                HStack {
                                    if sync.running && sync.message != "Workspace synced" { ProgressView().controlSize(.small) }
                                    else { Image(systemName: account == nil ? "iphone" : "icloud") }
                                    Text(account == nil ? "Sign in to CRED" : (sync.message.isEmpty ? "Saved locally" : sync.message))
                                        .lineLimit(2)
                                    Spacer()
                                    Text(account == nil ? "Sign in" : "Account")
                                    Image(systemName: "chevron.right")
                                }.font(.subheadline).foregroundStyle(Color.credBlue)
                            }
                            if let account, !sync.blocked, let usage = sync.allowance, usage.matches(user: account.userID, organization: account.organizationID) {
                                if usage.plan == "free" { ReportBalance(usage: usage) }
                                else if usage.plan == "pro" { Text("CRED Pro").font(.headline) }
                            }
                            if preferences.voice && account != nil {
                                HStack(spacing: 10) {
                                    Image(systemName: command.handsFree ? "waveform.and.mic" : "mic.slash")
                                        .foregroundStyle(command.handsFree ? Color.green : Color.credMuted)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(command.handsFree ? "CRED Voice on" : "CRED Voice paused").font(.subheadline.bold())
                                        Text(command.status.isEmpty || command.status == command.wake.listening ? "Say “\(command.wake.greeting), start a new house inspection”" : command.status)
                                            .font(.caption).foregroundStyle(Color.credMuted).lineLimit(2)
                                    }
                                    Spacer()
                                    Button(command.handsFree ? "Pause" : "Resume") {
                                        if command.handsFree { command.stop("Paused") }
                                        else if !sync.blocked { command.arm() }
                                    }.font(.subheadline.bold()).foregroundStyle(Color.credBlue)
                                        .disabled(sync.blocked)
                                }.reportCard()
                            }
                            searchControls
                            recent
                        } else if !failure.isEmpty {
                            Text(failure).foregroundStyle(.red)
                            Button("Try again", action: load).foregroundStyle(Color.credBlue)
                        } else {
                            ProgressView()
                        }
                    }.frame(maxWidth: 620, alignment: .leading).padding(16)
                }.scrollDismissesKeyboard(.interactively)
                Button { path.append(.newInspection) } label: {
                    ActionFace(label: "New inspection", icon: "plus")
                }.bottomBar().disabled(!ready).opacity(ready ? 1 : 0.45)
            }.homeStyle()
                .disabled(opening != nil || working)
                .overlay {
                    if working { ProgressView("Updating inspection…").padding().background(.regularMaterial) }
                }
                .confirmationDialog(pendingAction?.row.title ?? "Inspection",
                    isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }),
                    titleVisibility: .visible, presenting: pendingAction) { action in
                    if action.edit {
                        Button("Create editable revision") { perform(action) }
                    } else {
                        Button(action.workspace ? "Delete from workspace and iPhone" : "Delete from this iPhone",
                               role: .destructive) { perform(action) }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { action in
                    if action.edit {
                        Text("The signed original stays unchanged. Edit items and photos in Capture, then review and approve again.")
                    } else {
                        Text(action.workspace ? "This removes the inspection from the workspace and this iPhone. Unsynced changes will be lost." : "This permanently deletes the inspection and its photos from this iPhone.")
                    }
                }
                .overlay {
                    if let opening {
                        VStack(spacing: 12) {
                            ProgressView("Opening inspection…")
                            Text(opening.title).font(.subheadline).lineLimit(2)
                            Button("Cancel") {
                                openTask?.cancel()
                                openTask = nil
                                self.opening = nil
                            }.buttonStyle(.bordered)
                        }.padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .reportPreview($preview)
                .confirmationDialog("Archive inspection?", isPresented: Binding(
                    get: { archiveTarget != nil }, set: { if !$0 { archiveTarget = nil } }
                ), titleVisibility: .visible, presenting: archiveTarget) { row in
                    Button("Archive") { move(row, device: false, restoring: false) }
                    Button("Cancel", role: .cancel) {}
                } message: { _ in
                    Text("This moves the inspection to Archived on all synced devices. Shared video links pause until you restore it.")
                }
                .settingsError($openError)
                .navigationDestination(for: DashboardRoute.self) { route in
                    switch route {
                    case .newInspection:
                        NewInspectionScreen(inspector: preferences.inspector, templates: preferences.templates, start: start)
                    case .device(let id):
                        if let index = localJobs.firstIndex(where: { $0.id == id }) {
                            Workspace(jobs: $localJobs, index: index, preferences: localPreferences, account: nil, command: command)
                                .environment(\.inspectionArchive, deviceArchive)
                        }
                    case .workspace(let id):
                        if let index = jobs.firstIndex(where: { $0.id == id }) {
                            Workspace(jobs: $jobs, index: index, preferences: preferences, account: account, command: command)
                        }
                    }
                }
                .task { if !ready { load() } }
                .sheet(isPresented: $panel) {
                    SyncPanel(account: account, connect: { next in
                        command.stop()
                        try connect(next)
                    }, sync: sync, jobs: $jobs)
                }
                .task(id: SyncTrigger(active: ready && phase == .active && path.isEmpty && !settings, tick: sync.trigger)) {
                    guard let account, ready, phase == .active, path.isEmpty, !settings else { return }
                    let wait = jobs.contains(where: { $0.needsSync }) ? 0 : sync.refresh.wait(at: ProcessInfo.processInfo.systemUptime)
                    if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                    var delay = 15
                    while !Task.isCancelled {
                        if sync.running || working || opening != nil || pendingAction != nil || archiveTarget != nil {
                            try? await Task.sleep(for: .seconds(1))
                            continue
                        }
                        guard !sync.blocked else { return }
                        let ok = await sync.sync(account: account, archive: archive, jobs: $jobs, preferences: $preferences,
                                                canApply: { path.isEmpty && !settings && phase == .active })
                        if Task.isCancelled { return }
                        if ok { sync.refresh.finished(at: ProcessInfo.processInfo.systemUptime) }
                        try? await Task.sleep(for: .seconds(ok ? 300 : delay))
                        delay = ok ? 15 : min(180, delay * 2)
                    }
                }
                .onChange(of: path) { _, route in
                    if route.isEmpty {
                        sync.problems = [:]
                        if jobs.contains(where: { $0.needsSync }) { sync.refresh.invalidate() }
                    }
                }
                .fullScreenCover(isPresented: $settings, onDismiss: {
                    command.configureVoice(preferences.voiceSettings, speech: preferences.speechOptions ?? SpeechOptions())
                    if resumeAfterSettings { autoVoiceAttempted = false }
                    resumeAfterSettings = false
                    autoArmVoice()
                }) {
                    CredSettings(draft: preferences, persistTemplates: { templates in
                        var next = preferences
                        next.templates = templates
                        try archive.writePreferences(next)
                        sync.refresh.invalidate()
                        preferences = next
                    }) { next in
                        try archive.writePreferences(next)
                        sync.refresh.invalidate()
                        preferences = next
                        if account == nil { defaultInspector = next.inspector }
                    }
                }
        }
        .onChange(of: canStartByVoice, initial: true) { _, enabled in
            command.configureHome(enabled ? startByVoice : nil)
        }
        .onChange(of: ready) { _, _ in autoArmVoice() }
        .onChange(of: phase) { _, _ in autoArmVoice() }
        .onChange(of: preferences.voice) { _, enabled in
            if !enabled { command.stop(); autoVoiceAttempted = false }
            else { autoArmVoice() }
        }
        .onChange(of: sync.blocked) { _, blocked in
            if blocked { command.stop("Renew your sign-in to resume voice."); autoVoiceAttempted = false }
            else { autoArmVoice() }
        }
        .onDisappear { command.configureHome(nil); command.stop() }
        .preferredColorScheme(preferences.appearance.scheme).tint(Color.credBlue)
    }

    private func autoArmVoice() {
        guard !settings, account != nil, ready, preferences.voice, !sync.blocked, !autoVoiceAttempted, phase == .active else { return }
        autoVoiceAttempted = true
        command.arm()
    }

    @ViewBuilder private var searchControls: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.credBlue)
            TextField("Search inspections", text: $query).autocorrectionDisabled().submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.credMuted)
                }.accessibilityLabel("Clear search")
            }
        }.reportCard()
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(InspectionTab.allCases, id: \.self) { tab in
                    Button { filter = tab } label: {
                        Text("\(tab.rawValue)  \(count(tab))").font(.subheadline.bold())
                            .padding(.horizontal, 13).frame(minHeight: 44)
                            .foregroundStyle(tab == filter ? Color.white : Color.primary)
                            .background(tab == filter ? Color.credBlue : Color.credSurface, in: Capsule())
                    }.accessibilityAddTraits(tab == filter ? .isSelected : [])
                }
            }
        }
    }

    private func openWeb(_ row: SessionChoice, approved: Bool) {
        guard let account, opening == nil else { return }
        if approved, sync.cached.contains(row.id), let pdf = PDFDocument(url: archive.cachedPDF(row.id)), pdf.pageCount > 0 {
            preview = pdf
            sync.refreshReport(row.id, account: account, archive: archive)
            return
        }
        guard !sync.running else { return }
        if !approved && jobs.contains(where: { $0.id == row.id }) {
            path.append(.workspace(row.id))
            return
        }
        opening = row
        openTask = Task { @MainActor in
            defer {
                if !Task.isCancelled {
                    opening = nil
                    openTask = nil
                }
            }
            if approved {
                do {
                    let pdf = try await WorkspaceAPI(account).webReport(row.id)
                    if !Task.isCancelled { sync.cached.insert(row.id); preview = pdf }
                } catch {
                    if !Task.isCancelled { openError = error.localizedDescription }
                }
            } else {
                let saved = await sync.sync(account: account, archive: archive, jobs: $jobs,
                    canApply: { path.isEmpty && !settings && phase == .active }, importing: row.id)
                guard !Task.isCancelled else { return }
                if saved && jobs.contains(where: { $0.id == row.id }) {
                    sync.refresh.invalidate()
                    path.append(.workspace(row.id))
                } else {
                    openError = sync.blocked ? "Open Sync to renew your sign-in." : sync.message
                }
            }
        }
    }

    private func webCard(_ row: SessionChoice, approved: Bool) -> some View {
        Button { openWeb(row, approved: approved) } label: {
            HStack(spacing: 14) {
                Image(systemName: approved ? "doc.richtext" : "icloud.and.arrow.down")
                    .font(.title2).foregroundStyle(Color.credBlue).frame(width: 44, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.title).font(.headline)
                    if let stamp = row.modified {
                        Text("Synced · Updated " + Date(timeIntervalSince1970: Double(stamp)/1000).formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(Color.credMuted)
                    }
                    Text(row.signed == true ? "Completed · Signed PDF" : approved ? (sync.cached.contains(row.id) ? "Completed · Available offline" : "Completed · View PDF online") : "In Progress · Download and open")
                        .font(.subheadline).foregroundStyle(Color.credMuted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Color.credMuted)
            }.reportCard().contentShape(Rectangle())
        }
    }

    private func perform(_ action: ReportAction) {
        guard !working, !sync.running, path.isEmpty else {
            openError = "Sync is running. Try again when it finishes."
            return
        }
        working = true
        Task { @MainActor in
            defer { working = false }
            let row = action.row
            let store = action.device ? deviceArchive : archive
            do {
                if action.edit {
                    let draft: Inspection
                    if let original = (action.device ? localJobs : jobs).first(where: { $0.id == row.id && $0.isApproved }) {
                        draft = try store.revision(of: original)
                    } else if let account, !action.device {
                        draft = try await WorkspaceAPI(account).revision(row.id, archive: archive, preferences: preferences)
                    } else { throw SyncFailure.missing }
                    if action.device { try store.insert(draft, into: &localJobs) }
                    else { try store.insert(draft, into: &jobs) }
                    filter = .all
                    query = ""
                    path = [action.device ? .device(draft.id) : .workspace(draft.id)]
                } else {
                    if action.workspace {
                        guard let account else { throw SyncFailure.access }
                        try await WorkspaceAPI(account).deleteReport(row)
                    }
                    if action.device { try store.deleteInspection(row.id, from: &localJobs) }
                    else {
                        try store.deleteInspection(row.id, from: &jobs)
                        sync.forget(row.id, archive: archive)
                        sync.problems[row.id] = nil
                        sync.choices.removeAll { $0.id == row.id }
                        sync.reports.removeAll { $0.id == row.id }
                    }
                }
            } catch {
                openError = action.edit ? error.localizedDescription : "Could not finish deleting. Sync and try again. " + error.localizedDescription
            }
        }
    }

    private func move(_ row: SessionChoice, device: Bool, restoring: Bool) {
        guard !working, !sync.running, path.isEmpty else { return }
        working = true
        Task { @MainActor in
            defer { working = false }
            do {
                if let account, !device {
                    let api = WorkspaceAPI(account)
                    if !restoring, let job = jobs.first(where: { $0.id == row.id }) {
                        guard !job.needsSync, !job.editingRevision, try archive.pendingDraft(for: job) == nil,
                              try archive.voiceJournal(job.id) == nil else {
                            openError = "Finish saving and syncing this inspection before archiving."
                            return
                        }
                    }
                    defer { sync.retry() }
                    var target = row
                    if !restoring && target.version == nil {
                        guard let latest = try await api.list().first(where: { $0.id == row.id }) else {
                            throw SyncFailure.conflict
                        }
                        target = latest
                    }
                    try await api.setArchived(!restoring, row: target)
                    sync.archived.removeAll { $0.id == row.id }
                    if !restoring {
                        sync.archived.insert(target, at: 0)
                        sync.reports.removeAll { $0.id == row.id }
                        sync.choices.removeAll { $0.id == row.id }
                    }
                    try archive.cacheArchived(sync.archived)
                } else {
                    var copy = device ? localJobs : jobs
                    guard let index = copy.firstIndex(where: { $0.id == row.id }) else { throw SyncFailure.missing }
                    copy[index].locallyArchived = !restoring
                    try (device ? deviceArchive : archive).write(copy)
                    if device { localJobs = copy } else { jobs = copy }
                }
                if restoring { filter = .all }
            } catch { openError = error.localizedDescription }
        }
    }

    private func actions(_ row: SessionChoice, approved: Bool, device: Bool = false, localOnly: Bool = false) -> some View {
        let workspace = account != nil && !device && !localOnly
        return Menu {
            if filter == .archived {
                Button("Restore", systemImage: "arrow.uturn.backward") { move(row, device: device, restoring: true) }
            } else if !localOnly {
                Button("Archive", systemImage: "archivebox") {
                    if workspace { archiveTarget = row }
                    else { move(row, device: device, restoring: false) }
                }
            }
            if approved && filter != .archived {
                Button("Edit report", systemImage: "pencil") {
                    pendingAction = ReportAction(row: row, device: device, edit: true, workspace: workspace)
                }
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                pendingAction = ReportAction(row: row, device: device, edit: false, workspace: workspace)
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(Color.credBlue)
                .frame(width: 44, height: 44)
        }.accessibilityLabel("Options for " + row.title).disabled(sync.running)
    }

    private func savedCard(_ job: Inspection, device: Bool = false) -> some View {
        let row = device ? nil : (sync.reports + sync.choices).first { $0.id == job.id }
        let state = device || account == nil ? nil : SaveState(job: job, connected: true, problem: sync.problems[job.id] != nil)
        return HStack(spacing: 2) {
            Button { path.append(device ? .device(job.id) : .workspace(job.id)) } label: {
                InspectionCard(job: job, state: state ?? .local, modified: row?.modified).environment(\.inspectionArchive, device ? deviceArchive : archive)
            }
            .disabled(filter == .archived)
            actions(row ?? SessionChoice(id: job.id, title: job.asset), approved: job.isApproved, device: device,
                    localOnly: job.editingRevision)
        }
    }

    private var hiddenIDs: Set<UUID> {
        let finalized = Set(sync.reports.map(\.id))
        var hidden = Set(sync.archived.map(\.id))
        // A web PDF replaces only a clean draft. Keep the recovery route on read failure.
        for job in jobs where finalized.contains(job.id) && !job.isApproved && !job.needsSync {
            do {
                guard try archive.pendingDraft(for: job) == nil,
                      try archive.voiceJournal(job.id) == nil else { continue }
                hidden.insert(job.id)
            } catch { continue }
        }
        return hidden
    }

    private func remoteRows(_ tab: InspectionTab) -> [SessionChoice] {
        tab.remote(drafts: sync.choices, reports: sync.reports, archived: sync.archived, jobs: jobs, query: query)
    }

    private func count(_ tab: InspectionTab) -> Int {
        tab.visible(jobs, hidden: hiddenIDs, query: query).count +
        tab.visible(localJobs, hidden: [], query: query).count + remoteRows(tab).count
    }

    private var recent: some View {
        let matches = filter.visible(jobs, hidden: hiddenIDs, query: query)
        let local = filter.visible(localJobs, hidden: [], query: query)
        let remote = remoteRows(filter)
        return LazyVStack(alignment: .leading, spacing: 9) {
            Text(account?.name ?? "Recent").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if matches.isEmpty && remote.isEmpty {
                if account != nil && !sync.loadedIndex {
                    Text(sync.running ? "Loading inspections…" : "Open Sync to check workspace access.")
                        .foregroundStyle(Color.credMuted)
                } else if filter == .all && query.isEmpty {
                    Text(account == nil ? "Start a new inspection to see it here." : "No workspace inspections yet.")
                        .foregroundStyle(Color.credMuted)
                } else if local.isEmpty {
                    Text("No matching inspections.").foregroundStyle(Color.credMuted)
                    Button("Clear filters") { query = ""; filter = .all }.foregroundStyle(Color.credBlue)
                }
            }
            ForEach(matches) { job in savedCard(job) }
            ForEach(remote) { row in
                if filter == .archived {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(row.title).font(.headline)
                            Text("Archived · Synced").font(.caption).foregroundStyle(Color.credMuted)
                        }
                        Spacer()
                        Button("Restore") { move(row, device: false, restoring: true) }.disabled(sync.running)
                    }.reportCard()
                } else {
                let approved = sync.reports.contains { $0.id == row.id }
                HStack(spacing: 2) {
                    webCard(row, approved: approved).disabled(sync.running && !(approved && sync.cached.contains(row.id)))
                    actions(row, approved: approved)
                }
                }
            }
            if !localError.isEmpty { Text(localError).foregroundStyle(.red) }
            if !local.isEmpty {
                Text("On this iPhone").font(.title2.bold()).padding(.top, 10).accessibilityAddTraits(.isHeader)
                Text("Saved only on this device.").font(.footnote).foregroundStyle(Color.credMuted)
                ForEach(local) { job in savedCard(job, device: true) }
            }
        }
    }

}

private struct InspectionCard: View {
    @Environment(\.inspectionArchive) private var archive
    let job: Inspection
    let state: SaveState?
    let modified: Int64?
    private var date: String {
        let remote = modified.map { Date(timeIntervalSince1970: Double($0)/1000) }
        let last = max(job.modifiedAt ?? job.date, remote ?? job.date)
        return "Updated " + last.formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        AdaptiveRow {
            Group {
                if let id = job.coverID, let thumb = photoPreview(archive, id, size: 320) {
                    Image(uiImage: thumb).resizable().scaledToFill()
                } else {
                    ZStack {
                        Color.credBlue.opacity(0.07)
                        TemplateIcon(template: job.kind).foregroundStyle(Color.credBlue)
                    }
                }
            }.frame(width: 94, height: 70).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(job.asset).font(.headline).lineLimit(2)
                Text("\(date) · \(job.findings.count) \(job.findings.count == 1 ? "item" : "items")")
                    .font(.subheadline).foregroundStyle(Color.credMuted)
                if let state {
                    SaveStateLabel(state: state).font(.caption)
                }
                let color = job.isApproved ? Color.credSuccess : Color.credBlue
                HStack(spacing: 4) {
                    if job.isApproved { Image(systemName: "checkmark.circle.fill") }
                    Text(job.isApproved ? "Completed" : "In Progress")
                }.font(.footnote.bold()).foregroundStyle(color).padding(.horizontal, 9)
                    .padding(.vertical, 3).background(color.opacity(0.12), in: Capsule())
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(Color.credMuted)
        }.padding(9).background(Color.credSurface, in: RoundedRectangle(cornerRadius: 12)).outlined()
            .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

private struct SyncTrigger: Equatable { let active: Bool; let tick: Int }
