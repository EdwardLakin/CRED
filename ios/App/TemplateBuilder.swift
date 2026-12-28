import SwiftUI

struct TemplateLibrary: View {
    @Binding var draft: Preferences
    let persist: (Preferences) throws -> Void
    @State private var editing: Checklist?
    @State private var removal: Checklist?
    @State private var failure = ""

    private func store(_ next: Preferences) throws {
        try persist(next)
        draft = next
    }

    var body: some View {
        List {
            ForEach(draft.templates) { template in
                Button { editing = template } label: {
                    VStack(alignment: .leading) {
                        Text(template.name).font(.headline)
                        Text(template.sections.map(\.name).joined(separator: ", ")).foregroundStyle(.secondary)
                    }
                }.swipeActions {
                    Button("Delete", role: .destructive) { removal = template }
                }
            }
            Button("New template", systemImage: "plus.circle") { editing = Checklist() }
        }.navigationTitle("Inspection templates")
            .fullScreenCover(item: $editing) { value in
                TemplateBuilder(value: value) { template in
                    var next = draft
                    try next.saveTemplate(template)
                    try store(next)
                }
            }
            .confirmationDialog("Delete template? Existing inspections will keep their copy.",
                                isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                                titleVisibility: .visible) {
                if let selected = removal {
                    Button("Delete template", role: .destructive) {
                        var next = draft
                        next.templates.removeAll { $0.id == selected.id }
                        do { try store(next) } catch { failure = error.localizedDescription }
                    }
                }
            }.settingsError($failure)
    }
}

private struct TemplateBuilder: View {
    @State var value: Checklist
    let save: (Checklist) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var editing: ChecklistSection?
    @State private var ordering = false
    @State private var failure = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HomeHeader(back: { dismiss() }, more: AnyView(
                    Button("Add section", systemImage: "plus") { editing = ChecklistSection() }
                ))
                List {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Template Builder").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        Text("Template name").font(.headline)
                        TextField("Template name", text: $value.name).reportCard()
                        AdaptiveRow {
                            Text("Sections").font(.title2.bold())
                            Spacer()
                            Button {
                                ordering.toggle()
                            } label: {
                                Label(ordering ? "Done" : "Reorder", systemImage: ordering ? "checkmark" : "arrow.up.arrow.down")
                                    .foregroundStyle(Color.credBlue)
                            }.disabled(value.sections.count < 2)
                        }.padding(.top, 6)
                    }.builderRow()
                    ForEach(value.sections) { section in
                        Button { editing = section } label: {
                            HStack(spacing: 14) {
                                Text(String((value.sections.firstIndex(of: section) ?? 0) + 1))
                                    .font(.headline).foregroundStyle(Color.credBlue).frame(width: 36, height: 36)
                                    .background(Color.credBlue.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(section.name).font(.headline)
                                    if !section.items.isEmpty { Text(section.items).font(.subheadline).lineLimit(2) }
                                }
                                Spacer()
                                if !ordering { Image(systemName: "line.3.horizontal").foregroundStyle(Color.credMuted) }
                            }.reportCard()
                        }.builderRow()
                    }.onMove { value.sections.move(fromOffsets: $0, toOffset: $1) }
                    Button { editing = ChecklistSection() } label: {
                        Label("Add section", systemImage: "plus.circle.fill").font(.headline)
                            .foregroundStyle(Color.credBlue).reportCard()
                    }.builderRow()
                    Toggle(isOn: $value.requirePhotos) {
                        Label("Require photos", systemImage: "photo")
                    }.tint(.green).reportCard().padding(.top, 12).builderRow()
                }.listStyle(.plain).scrollContentBackground(.hidden)
                    .environment(\.editMode, .constant(ordering ? .active : .inactive))
                    .scrollDismissesKeyboard(.interactively)
                Button {
                    value.name = value.name.trimmed
                    do { try save(value); dismiss() } catch { failure = error.localizedDescription }
                } label: { ActionFace(label: "Save template") }.bottomBar()
            }.homeStyle().settingsError($failure)
                .sheet(item: $editing) { section in
                    SectionForm(section: section, existing: value.sections.contains(section)) { result in
                        if let result {
                            if let i = value.sections.firstIndex(where: { $0.id == result.id }) {
                                value.sections[i] = result
                            } else { value.sections.append(result) }
                        } else {
                            value.sections.removeAll { $0.id == section.id }
                        }
                        ordering = false
                        editing = nil
                    }
                }
        }
    }
}

private extension View {
    func builderRow() -> some View {
        listRowSeparator(.hidden).listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    }
}

private struct SectionForm: View {
    @State var section: ChecklistSection
    let existing: Bool
    let finish: (ChecklistSection?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Section name") { TextField("Bathroom", text: $section.name) }
                Section("Items separated by commas") {
                    TextField("Flooring, fixtures", text: $section.items, axis: .vertical)
                }
                if existing { Button("Remove section", role: .destructive) { finish(nil) } }
            }.navigationTitle("Section").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            section.name = section.name.trimmed
                            section.items = section.prompts.joined(separator: ", ")
                            finish(section)
                        }.disabled(section.name.trimmed.isEmpty)
                    }
                }
        }.presentationDetents([.medium, .large])
    }
}
