import PDFKit
import SwiftUI
import WebKit
import Network

private struct InspectionArchiveKey: EnvironmentKey {
    static let defaultValue = deviceArchive
}

extension EnvironmentValues {
    var inspectionArchive: Archive {
        get { self[InspectionArchiveKey.self] }
        set { self[InspectionArchiveKey.self] = newValue }
    }
}

struct WorkspaceRoot: View {
    @AppStorage("cred.workspace.v1") private var stored = Data()
    private var linked: LinkedWorkspace? { try? JSONDecoder().decode(LinkedWorkspace.self, from: stored) }
    var body: some View {
        let directory = linked?.scope.archive(under: deviceArchive.directory) ?? deviceArchive
        Dashboard(account: linked) { account in
            if let account { stored = try JSONEncoder().encode(account) }
            else { stored = Data() }
        }.environment(\.inspectionArchive, directory).id(directory.directory)
    }
}

private struct WebLogin: UIViewRepresentable {
    var destination = "sign-in"
    let verify: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView {
        let web = WKWebView()
        web.navigationDelegate = context.coordinator
        // Next.js can replace the URL without a full page navigation.
        context.coordinator.observation = web.observe(\.url, options: [.new]) { [weak web] _, _ in
            DispatchQueue.main.async {
                guard let web, LoginReturn.shouldVerify(web.url, site: WorkspaceAPI.site) else { return }
                verify()
            }
        }
        web.load(URLRequest(url: WorkspaceAPI.site.appendingPathComponent(destination)))
        return web
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    final class Coordinator: NSObject, WKNavigationDelegate {
        var observation: NSKeyValueObservation?
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = navigationAction.request.url
            decisionHandler(url?.scheme == "https" && url?.host == WorkspaceAPI.site.host ? .allow : .cancel)
        }
    }
}

@MainActor
final class SyncProgress: ObservableObject {
    @Published var allowance: ReportAllowance?
    @Published var running = false
    @Published var problems: [UUID:String] = [:]
    @Published var message = ""
    @Published var settingsStatus = ""
    @Published var settingsConflict: String?
    private var disputed: (SharedSettings, String)?
    private var choice: SettingsChoice?
    func resolve(_ value: SettingsChoice) {
        choice = value
        retry()
    }

    @Published var trigger = 0
    @Published var cached = Set<UUID>()
    private var refreshTasks: [UUID: Task<Void, Never>] = [:]

    func refreshReport(_ id: UUID, account: LinkedWorkspace, archive: Archive) {
        guard refreshTasks[id] == nil else { return }
        refreshTasks[id] = Task { @MainActor in
            defer { if !Task.isCancelled { refreshTasks[id] = nil } }
            do {
                _ = try await WorkspaceAPI(account).webReport(id)
                cached.insert(id)
            } catch SyncFailure.access {
                if !Task.isCancelled { forget(id, archive: archive) }
            } catch { /* Keep the last verified copy during a connection failure. */ }
        }
    }

    func forget(_ id: UUID, archive: Archive) {
        refreshTasks.removeValue(forKey: id)?.cancel()
        cached.remove(id)
        archive.evict(id)
    }

    func clearReports(_ archive: Archive) {
        for task in refreshTasks.values { task.cancel() }
        refreshTasks.removeAll()
        cached = []
        try? FileManager.default.removeItem(at: archive.reportDirectory)
    }

    @Published var archived: [SessionChoice] = []
    @Published var reports: [SessionChoice] = []
    @Published var loadedIndex = false
    @Published var choices: [SessionChoice] = []
    @Published var blocked = false
    var refresh = RefreshPolicy()
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor in
                guard let self, self.refresh.networkChanged(available: available) else { return }
                self.trigger += 1
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.profixiq.cred.network"))
    }
    deinit { monitor.cancel() }

    func retry() {
        refresh.invalidate()
        problems = [:]
        blocked = false
        message = "Checking workspace…"
        trigger += 1
    }

    func sync(account: LinkedWorkspace, archive: Archive, jobs: Binding<[Inspection]>,
              preferences: Binding<Preferences>? = nil, canApply: () -> Bool, importing: UUID? = nil) async -> Bool {
        guard !running, !blocked else { return false }
        running = true
        let priorMessage = message
        defer {
            running = false
            if importing != nil && (Task.isCancelled || message == "Downloading inspection…") {
                message = priorMessage
            }
        }
        let api = WorkspaceAPI(account)
        do {
            let quiet = loadedIndex && message == "Workspace synced" && importing == nil
            if !quiet { message = importing == nil ? "Checking workspace…" : "Downloading inspection…" }
            if let importing {
                let remote = try await api.read(importing)
                guard remote.id == importing else { throw SyncFailure.conflict }
                var seed = Inspection(id: remote.id, asset: remote.title, customer: remote.customer,
                    inspector: "", date: Date(timeIntervalSince1970: Double(remote.date)/1000))
                try archive.loadPreferences(defaultInspector: "").applyingDefaults(to: &seed)
                let next = try await api.reconcile(seed, archive: archive, importing: remote)
                try Task.checkCancellation()
                guard canApply() else {
                    message = "Opening paused. Tap the draft again to retry."
                    return false
                }
                try archive.applyVerified(next, replacing: nil, jobs: &jobs.wrappedValue)
                choices.removeAll { $0.id == importing }
                message = "Downloaded for offline use"
                return true
            }
            let drafts = try await api.list()
            let approved = try await api.list(approved: true)
            let inactive = try await api.archivedSessions()
            try Task.checkCancellation()
            let hidden = Set(inactive.map(\.id))
            archived = inactive
            try archive.cacheArchived(inactive)
            choices = drafts.filter { !hidden.contains($0.id) }
            reports = approved.filter { !hidden.contains($0.id) }
            for saved in archive.savedReports() {
                if let current = approved.first(where: { $0.id == saved.id }) {
                    if current.version != saved.version || current.title != saved.title {
                        refreshReport(saved.id, account: account, archive: archive)
                    }
                } else {
                    forget(saved.id, archive: archive)
                }
            }
            loadedIndex = true
            let queue = jobs.wrappedValue.sorted { $0.needsSync && !$1.needsSync }
            for job in queue where !job.editingRevision && !hidden.contains(job.id) && job.locallyArchived != true {
                try Task.checkCancellation()
                guard canApply() else { return false }
                guard problems[job.id] == nil else { continue }
                do {
                    if try archive.voiceJournal(job.id) != nil || archive.pendingDraft(for: job) != nil {
                        problems[job.id] = "Resume the unsaved item before syncing."
                        continue
                    }
                    if !quiet || job.needsSync { message = "Syncing " + job.asset }
                    let next = try await api.reconcile(job, archive: archive)
                    try Task.checkCancellation()
                    guard canApply() else { return false }
                    if next != job { try archive.applyVerified(next, replacing: job, jobs: &jobs.wrappedValue) }
                } catch SyncFailure.temporary { throw SyncFailure.temporary }
                catch SyncFailure.access { throw SyncFailure.access }
                catch is URLError { throw SyncFailure.temporary }
                catch is CancellationError { throw CancellationError() }
                catch { problems[job.id] = error.localizedDescription }
            }
            // Refresh after sending signed receipts. Usage failures never block sync.
            let balance = await api.reportAllowance()
            try Task.checkCancellation()
            guard canApply() else { return false }
            allowance = balance
            if let preferences {
                let local = preferences.wrappedValue
                let decision = choice
                choice = nil
                settingsConflict = nil
                if !quiet { settingsStatus = "Checking settings…" }
                do {
                    let remote = try await api.settings()
                    try Task.checkCancellation()
                    guard canApply(), preferences.wrappedValue == local else { return false }
                    let unchanged = disputed?.0 == local.shared && disputed?.1 == remote.revision
                    let merged: SharedSettings
                    do {
                        merged = try local.merging(remote, choice: unchanged ? decision : nil)
                    } catch let issue as SettingsIssue {
                        disputed = (local.shared, remote.revision)
                        settingsConflict = issue.localizedDescription
                        throw issue
                    }
                    disputed = nil
                    let saved: SettingsSnapshot
                    if merged == remote.value { saved = remote }
                    else { saved = try await api.settings(replacing: remote, with: merged) }
                    try Task.checkCancellation()
                    guard canApply(), preferences.wrappedValue == local else { return false }
                    let next = try local.applying(saved)
                    if next != local {
                        try archive.writePreferences(next)
                        preferences.wrappedValue = next
                    }
                    settingsStatus = "Settings and checklists synced"
                } catch {
                    if Task.isCancelled { return false }
                    settingsStatus = error.localizedDescription
                    message = problems.isEmpty ? "Check settings sync" : "Check settings and inspections"
                    return !(error is URLError || (error as? SyncFailure) == .temporary)
                }
            }
            message = problems.isEmpty ? "Workspace synced" : "Check \(problems.count) inspection(s)"
            return true
        } catch {
            if Task.isCancelled { return false }
            if error is URLError || (error as? SyncFailure) == .temporary {
                message = SyncFailure.temporary.localizedDescription
            } else {
                message = error.localizedDescription
                if (error as? SyncFailure) == .access {
                    allowance = nil
                    archived = []
                    choices = []
                    clearReports(archive)
                    reports = []
                    loadedIndex = false
                }
                blocked = importing == nil
            }
            return false
        }
    }
}

struct SyncPanel: View {
    let account: LinkedWorkspace?
    let connect: (LinkedWorkspace?) throws -> Void
    @ObservedObject var sync: SyncProgress
    @Binding var jobs: [Inspection]
    @Environment(\.inspectionArchive) private var archive
    @Environment(\.dismiss) private var dismiss
    @State private var preview: PDFDocument?
    @State private var finals: [SessionChoice]?
    @State private var resolve = false
    @State private var login = false
    @State private var loginOffered = false
    @State private var candidate: LinkedWorkspace?
    @State private var errorText = ""
    @State private var pending = false

    private func verifyLogin() {
        guard login, !pending else { return }
        pending = true
        Task { @MainActor in
            defer { pending = false }
            do {
                let user = try await WorkspaceAPI(nil).identity()
                guard login else { return }
                if let account {
                    guard account.scope == user.scope else { throw SyncFailure.access }
                    sync.retry()
                } else {
                    candidate = user
                }
            } catch {
                errorText = error.localizedDescription
            }
            login = false
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let account {
                    Section(account.name) {
                        NavigationLink {
                            WebLogin(destination: "dashboard/profile", verify: {})
                                .navigationTitle("My profile").navigationBarTitleDisplayMode(.inline)
                        } label: { Label("My profile", systemImage: "person.crop.circle") }
                        Text(sync.message)
                        Text("Keep CRED open to sync evidence and signed PDFs. Return to the dashboard for web changes. Web reports still need their own approval.")
                            .font(.footnote)
                        Button("Sync now") { sync.retry() }
                        Button("Renew sign-in") { login = true }
                    }
                    Section("Inspection settings") {
                        Text(sync.settingsStatus.isEmpty ? "Sync checklists, branding, inspector name, appearance and voice preferences." : sync.settingsStatus)
                        if sync.settingsConflict != nil {
                            Button("Resolve conflicting edits") { resolve = true }
                                .confirmationDialog("Which settings should win for all conflicting edits? Independent edits will be kept.", isPresented: $resolve, titleVisibility: .visible) {
                                    Button("Keep this device’s edits") { sync.resolve(.local) }
                                    Button("Keep web edits") { sync.resolve(.web) }
                                }
                        }
                        Text("Reusable signatures stay on this device. Existing inspections keep their original branding and checklist.").font(.footnote)
                    }
                    ForEach(jobs) { job in
                        if let error = sync.problems[job.id] {
                            Section(job.asset) { Text(error) }
                        }
                    }
                    Section("Approved web reports") {
                        Button(finals == nil ? "Show reports" : "Refresh reports") {
                            pending = true
                            Task {
                                defer { pending = false }
                                do { finals = try await WorkspaceAPI(account).list(approved: true) }
                                catch { errorText = error.localizedDescription }
                            }
                        }
                        if finals?.isEmpty == true { Text("No approved web reports.") }
                        ForEach(finals ?? sync.reports) { choice in
                            Button {
                                pending = true
                                Task {
                                    defer { pending = false }
                                    do {
                                        if let pdf = PDFDocument(url: archive.cachedPDF(choice.id)), pdf.pageCount > 0 {
                                            preview = pdf
                                            sync.refreshReport(choice.id, account: account, archive: archive)
                                        } else {
                                            preview = try await WorkspaceAPI(account).webReport(choice.id)
                                            sync.cached.insert(choice.id)
                                        }
                                    }
                                    catch { errorText = error.localizedDescription }
                                }
                            } label: { Label(choice.title, systemImage: "doc.richtext") }
                        }
                    }
                    Section("Web drafts available offline after download") {
                        ForEach(sync.choices.filter { choice in !jobs.contains { $0.id == choice.id } }) { choice in
                            Button {
                                Task {
                                    _ = await sync.sync(account: account, archive: archive, jobs: $jobs,
                                                        canApply: { true }, importing: choice.id)
                                }
                            } label: { Label(choice.title, systemImage: "arrow.down.circle") }
                            .disabled(sync.blocked)
                        }
                    }
                    Section {
                        Button("Sign out of CRED", role: .destructive) {
                            pending = true
                            Task {
                                let store = WKWebsiteDataStore.default()
                                await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
                                sync.clearReports(archive)
                                try? connect(nil)
                                pending = false
                            }
                        }
                        Text("This hides the local workspace and pauses uploads. Sign back in with the same account to recover pending changes.")
                    }
                } else if let candidate {
                    Section(candidate.name) {
                        Text("New inspections in this workspace will sync to CRED. Existing device-only inspections stay separate.")
                        Button("Connect workspace") {
                            do { try connect(candidate) } catch { errorText = error.localizedDescription }
                        }
                    }
                } else {
                    Text("Sign in to sync new inspections and download web drafts. Existing local inspections will stay on this device.")
                    Button("Sign in to CRED") { login = true }
                }
            }.disabled(sync.running || pending)
                .onAppear { if !loginOffered && account == nil { loginOffered = true; login = true } }
                .navigationTitle("CRED account").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() }.disabled(pending || sync.running) }
                .interactiveDismissDisabled(pending || sync.running)
                .reportPreview($preview)
                .sheet(isPresented: $login) {
                    NavigationStack {
                        WebLogin(verify: verifyLogin).navigationTitle("CRED").navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .principal) { CredWordmark(height: 24) }
                                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { login = false }.disabled(pending) }
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Continue", action: verifyLogin).disabled(pending)
                                }
                            }
                            .disabled(pending)
                            .overlay { if pending { ProgressView("Checking workspace…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
                    }
                    .interactiveDismissDisabled(pending)
                }.settingsError($errorText)
        }
    }
}
