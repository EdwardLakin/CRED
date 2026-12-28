import SwiftUI

private enum DashboardRoute: Hashable {
    case newInspection, workspace(UUID)
}

struct HomeHeader: View {
    var back: (() -> Void)? = nil
    var settings: (() -> Void)? = nil
    var more: AnyView? = nil

    var body: some View {
        ZStack {
            Text("CRED").font(.system(size: 26, weight: .heavy)).tracking(-0.7)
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
            failure = ""
            ready = true
        } catch {
            failure = "Could not open saved inspections. New writes paused. " + error.localizedDescription
        }
    }

    private func start(_ job: Inspection) throws {
        guard ready else { throw CocoaError(.fileReadUnknown) }
        var job = job
        job.business = preferences.business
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
                                    if sync.running { ProgressView().controlSize(.small) }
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
                .navigationDestination(for: DashboardRoute.self) { route in
                    switch route {
                    case .newInspection:
                        NewInspectionScreen(inspector: preferences.inspector, templates: preferences.templates, start: start)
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
                    var delay = 3
                    while !Task.isCancelled {
                        if sync.running {
                            try? await Task.sleep(for: .seconds(1))
                            continue
                        }
                        guard !sync.blocked else { return }
                        let ok = await sync.sync(account: account, archive: archive, jobs: $jobs, preferences: $preferences,
                                                canApply: { path.isEmpty && !settings && phase == .active })
                        if Task.isCancelled { return }
                        try? await Task.sleep(for: .seconds(ok ? 300 : delay))
                        delay = ok ? 3 : min(180, delay * 2)
                    }
                }
                .onChange(of: path) { _, route in
                    if route.isEmpty { sync.problems = [:]; sync.trigger += 1 }
                }
                .fullScreenCover(isPresented: $settings) {
                    CredSettings(draft: preferences, persistTemplates: { templates in
                        var next = preferences
                        next.templates = templates
                        try archive.writePreferences(next)
                        preferences = next
                    }) { next in
                        try archive.writePreferences(next)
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

    private var recent: some View {
        let matches = filter.results(in: jobs, query: query)
        return LazyVStack(alignment: .leading, spacing: 9) {
            Text("Recent").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if matches.isEmpty {
                if jobs.isEmpty {
                    Text("Start a new inspection to see it here.").foregroundStyle(Color.credMuted)
                } else {
                    Text("No matching inspections.").foregroundStyle(Color.credMuted)
                    Button("Clear filters") { query = ""; filter = .all }.foregroundStyle(Color.credBlue)
                }
            }
            ForEach(matches) { job in
                Button { path.append(.workspace(job.id)) } label: {
                    InspectionCard(job: job, state: account == nil ? nil : SaveState(job: job, connected: true, problem: sync.problems[job.id] != nil))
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
                if let state { SaveStateLabel(state: state).font(.caption) }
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
