import SwiftUI

struct TemplateIcon: View {
    let template: Template
    var body: some View {
        Group {
            if template == .general {
                Image(systemName: "list.clipboard").font(.system(size: 40, weight: .medium))
            } else {
                Path { path in
                    path.move(to: CGPoint(x: 4, y: 32))
                    path.addLine(to: CGPoint(x: 2, y: 32))
                    path.addLine(to: CGPoint(x: 2, y: 19))
                    path.addLine(to: CGPoint(x: 12, y: 19))
                    path.addLine(to: CGPoint(x: 12, y: 4))
                    path.addLine(to: CGPoint(x: 24, y: 4))
                    path.addLine(to: CGPoint(x: 33, y: 22))
                    path.addLine(to: CGPoint(x: 18, y: 22))
                    path.addLine(to: CGPoint(x: 12, y: 19))
                    path.move(to: CGPoint(x: 14, y: 32))
                    path.addLine(to: CGPoint(x: 24, y: 32))
                    path.move(to: CGPoint(x: 38, y: 2))
                    path.addLine(to: CGPoint(x: 38, y: 32))
                    path.addLine(to: CGPoint(x: 53, y: 32))
                    path.addEllipse(in: CGRect(x: 4, y: 27, width: 10, height: 10))
                    path.addEllipse(in: CGRect(x: 24, y: 26, width: 12, height: 12))
                }.stroke(style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round))
                    .frame(width: 55, height: 41)
            }
        }.frame(height: 46).accessibilityHidden(true)
    }
}

struct NewInspectionScreen: View {
    @Environment(\.inspectionArchive) private var archive
    let templates: [Checklist]
    let start: (Inspection) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var setup: InspectionSetup
    @State private var failure = ""
    @State private var starting = false
    private enum Field { case asset, customer, inspector }
    @FocusState private var focus: Field?

    init(inspector: String, templates: [Checklist], start: @escaping (Inspection) throws -> Void) {
        _setup = State(initialValue: InspectionSetup(inspector: inspector))
        self.templates = templates
        self.start = start
    }

    var body: some View {
        VStack(spacing: 0) {
            HomeHeader(back: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 23) {
                    Text("New inspection").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Template").font(.title2.bold())
                        AdaptiveRow {
                            templateCard(.general, title: "General")
                            templateCard(.forklift, title: "Forklift")
                        }
                        Menu {
                            ForEach(Checklist.starters) { sample in
                                Button(sample.name) {
                                    setup.template = .general
                                    setup.checklist = sample
                                }
                            }
                        } label: {
                            Label("Starter checklists", systemImage: "checklist").foregroundStyle(Color.credBlue)
                                .frame(maxWidth: .infinity, alignment: .leading).reportCard()
                        }
                        if let list = setup.checklist {
                            DisclosureGroup(list.name) {
                                ForEach(list.sections) { section in
                                    Text(section.name + " · " + section.items)
                                        .frame(maxWidth: .infinity, alignment: .leading).font(.footnote)
                                }
                                Text("Observation guide only. Use the required official form for regulated inspections.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if !templates.isEmpty {
                            Menu {
                                ForEach(templates) { template in
                                    Button(template.name) {
                                        setup.template = .general
                                        setup.checklist = template
                                    }
                                }
                            } label: {
                                HStack {
                                    Label("My templates", systemImage: "square.3.layers.3d")
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down")
                                }.foregroundStyle(Color.credBlue).reportCard()
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Inspection name").font(.headline)
                        TextField(setup.checklist?.name ?? (setup.template == .forklift ? "Forklift 12 or unit number" : "e.g. Rental walkthrough"), text: $setup.asset)
                            .focused($focus, equals: .asset).submitLabel(.next)
                            .onSubmit { focus = .customer }.reportCard()
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Customer").font(.headline)
                            Spacer()
                            Text("Optional").foregroundStyle(Color.credMuted).font(.subheadline)
                        }
                        TextField("Name or company", text: $setup.customer)
                            .focused($focus, equals: .customer).submitLabel(.next)
                            .onSubmit { focus = .inspector }.reportCard()
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Inspector").font(.headline)
                            Spacer()
                            if setup.template == .forklift {
                                Text("Required").foregroundStyle(Color.credMuted).font(.subheadline)
                            }
                        }
                        HStack {
                            TextField("Inspector name", text: $setup.inspector).textContentType(.name)
                                .focused($focus, equals: .inspector).submitLabel(.done)
                            Button { focus = .inspector } label: {
                                Image(systemName: "pencil").font(.title2).foregroundStyle(Color.credBlue)
                            }.accessibilityLabel("Edit inspector")
                        }.reportCard()
                    }
                    Label(archive.directory == deviceArchive.directory ? "Saved on this device" : "Saved locally and synced when online", systemImage: "lock")
                        .font(.subheadline).foregroundStyle(Color.credMuted)
                }.frame(maxWidth: 620, alignment: .leading).padding(16)
            }.scrollDismissesKeyboard(.interactively)
            Button {
                guard !starting, let job = setup.makeInspection() else { return }
                starting = true
                focus = nil
                do { try start(job) }
                catch { starting = false; failure = error.localizedDescription }
            } label: {
                ActionFace(label: "Start inspection", forward: true)
            }.bottomBar().disabled(starting || !setup.canStart).opacity(setup.canStart ? 1 : 0.45)
        }.homeStyle()
            .alert("Could not save inspection", isPresented: Binding(
                get: { !failure.isEmpty }, set: { if !$0 { failure = "" } }
            )) { Button("OK") { failure = "" } } message: { Text(failure) }
    }

    private func templateCard(_ choice: Template, title: String) -> some View {
        let selected = setup.template == choice && setup.checklist == nil
        return Button { setup.checklist = nil; setup.template = choice } label: {
            VStack(spacing: 9) {
                TemplateIcon(template: choice).foregroundStyle(Color.credBlue)
                Text(title).font(.headline)
            }.frame(maxWidth: .infinity, minHeight: 116)
                .background(selected ? Color.credBlue.opacity(0.06) : Color.credSurface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14)
                    .stroke(selected ? Color.credBlue : Color.credLine, lineWidth: selected ? 2 : 1))
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.credBlue)
                            .font(.title3).padding(8).accessibilityHidden(true)
                    }
                }.contentShape(Rectangle())
        }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}
