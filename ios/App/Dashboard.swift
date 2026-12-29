import PDFKit
import SwiftUI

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

struct Dashboard: View {
    let account: LinkedWorkspace?
    let connect: (LinkedWorkspace?) throws -> Void
    @StateObject private var sync = SyncProgress()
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
    @State private var filter = InspectionFilter.all
    @State private var settings = false
    @State private var preferences = Preferences()
    @AppStorage("cred.defaultInspector") private var defaultInspector = ""

    private func load() {
        do {
            preferences = try archive.loadPreferences(defaultInspector: account == nil ? defaultInspector : "")
            jobs = try archive.load()
            if account != nil {
                do {
                    localPreferences = try deviceArchive.loadPreferences(defaultInspector: defaultInspector)
                    localJobs = try deviceArchive.load()
                    localError = ""
                } catch { localError = "Could not open device-only inspections." }
            }
            failure = ""
            ready = true
        } catch {
            failure = "Could not open saved inspections. New writes paused. " + error.localizedDescription
        }
    }

    private func start(_ job: Inspection) throws {
        guard ready else { throw CocoaError(.fileReadUnknown) }
        var job = job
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
                HomeHeader(settings: { settings = true }).disabled(!ready)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Inspections").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        if ready {
                            Button { panel = true } label: {
                                HStack {
                                    if sync.running && sync.message != "Workspace synced" { ProgressView().controlSize(.small) }
                                    else { Image(systemName: account == nil ? "iphone" : "icloud") }
                                    Text(account == nil ? "Saved on this device" : (sync.message.isEmpty ? "Saved locally" : sync.message))
                                        .lineLimit(2)
                                    Spacer()
                                    Text(account == nil ? "Connect" : "Sync")
                                    Image(systemName: "chevron.right")
                                }.font(.subheadline).foregroundStyle(Color.credBlue)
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
                .disabled(opening != nil)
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
                .settingsError($openError)
                .navigationDestination(for: DashboardRoute.self) { route in
                    switch route {
                    case .newInspection:
                        NewInspectionScreen(inspector: preferences.inspector, templates: preferences.templates, start: start)
                    case .device(let id):
                        if let index = localJobs.firstIndex(where: { $0.id == id }) {
                            Workspace(jobs: $localJobs, index: index, preferences: localPreferences, account: nil)
                                .environment(\.inspectionArchive, deviceArchive)
                        }
                    case .workspace(let id):
                        if let index = jobs.firstIndex(where: { $0.id == id }) {
                            Workspace(jobs: $jobs, index: index, preferences: preferences, account: account)
                        }
                    }
                }
                .task { if !ready { load() } }
                .sheet(isPresented: $panel) {
                    SyncPanel(account: account, connect: connect, sync: sync, jobs: $jobs)
                }
                .task(id: SyncTrigger(active: ready && phase == .active && path.isEmpty && !settings, tick: sync.trigger)) {
                    guard let account, ready, phase == .active, path.isEmpty, !settings else { return }
                    let wait = jobs.contains(where: { $0.needsSync }) ? 0 : sync.refresh.wait(at: ProcessInfo.processInfo.systemUptime)
                    if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                    var delay = 15
                    while !Task.isCancelled {
                        if sync.running {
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
                .fullScreenCover(isPresented: $settings) {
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
        }.preferredColorScheme(preferences.appearance.scheme).tint(Color.credBlue)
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
        Picker("Inspection status", selection: $filter) {
            ForEach(InspectionFilter.allCases, id: \.self) { option in
                Text(option.rawValue).tag(option)
            }
        }.pickerStyle(.segmented)
    }

    private func openWeb(_ row: SessionChoice, approved: Bool) {
        guard let account, opening == nil, !sync.running else { return }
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
                    if !Task.isCancelled { preview = pdf }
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
                    Text(approved ? "Approved · View PDF online" : "Draft · Download and open")
                        .font(.subheadline).foregroundStyle(Color.credMuted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Color.credMuted)
            }.reportCard().contentShape(Rectangle())
        }
    }

    private var recent: some View {
        let matches = filter.results(in: jobs, query: query)
        let local = filter.results(in: localJobs, query: query)
        let remote = filter.webRows(drafts: sync.choices, approved: sync.reports,
                                    saved: Set(jobs.map(\.id)),
                                    savedApproved: Set(jobs.filter(\.isApproved).map(\.id)), query: query)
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
            ForEach(matches) { job in
                Button { path.append(.workspace(job.id)) } label: {
                    InspectionCard(job: job, state: account == nil ? nil : SaveState(job: job, connected: true, problem: sync.problems[job.id] != nil))
                }
            }
            VStack(spacing: 9) {
                ForEach(remote) { row in
                    webCard(row, approved: sync.reports.contains { $0.id == row.id })
                }
            }.disabled(sync.running)
            if !localError.isEmpty { Text(localError).foregroundStyle(.red) }
            if !local.isEmpty {
                Text("On this iPhone").font(.title2.bold()).padding(.top, 10).accessibilityAddTraits(.isHeader)
                Text("Saved only on this device.").font(.footnote).foregroundStyle(Color.credMuted)
                ForEach(local) { job in
                    Button { path.append(.device(job.id)) } label: {
                        InspectionCard(job: job, state: nil).environment(\.inspectionArchive, deviceArchive)
                    }
                }
            }
        }
    }

}

private struct InspectionCard: View {
    @Environment(\.inspectionArchive) private var archive
    let job: Inspection
    let state: SaveState?
    private var date: String {
        if Calendar.current.isDateInToday(job.date) { return "Today" }
        if Calendar.current.isDateInYesterday(job.date) { return "Yesterday" }
        if Calendar.current.isDate(job.date, equalTo: Date(), toGranularity: .year) {
            return job.date.formatted(.dateTime.month().day())
        }
        return job.date.formatted(date: .abbreviated, time: .omitted)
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
                if let state, state.isVisibleOnDashboard(for: job) {
                    SaveStateLabel(state: state).font(.caption)
                }
                let color = job.isApproved ? Color.credSuccess : Color.credBlue
                HStack(spacing: 4) {
                    if job.isApproved { Image(systemName: "checkmark.circle.fill") }
                    Text(job.isApproved ? "Approved" : "Draft")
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
