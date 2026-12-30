import SwiftUI
import PencilKit
import PhotosUI

struct CredSettings: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: Preferences
    let persistTemplates: ([Checklist]) throws -> Void
    let persist: (Preferences) throws -> Void
    @State private var errorText = ""

    private var profile: some View {
        HStack(spacing: 14) {
            Group {
                if let bytes = draft.business.logo, let logo = UIImage(data: bytes) {
                    Image(uiImage: logo).resizable().scaledToFit()
                } else {
                    Image(systemName: "building.2").font(.largeTitle).foregroundStyle(Color.credBlue)
                }
            }.frame(width: 56, height: 56).padding(5).outlined()
            VStack(alignment: .leading, spacing: 5) {
                Text(draft.business.name.trimmed.isEmpty ? "Business profile" : draft.business.title).font(.headline)
                Text(draft.inspector.isEmpty ? "Add inspector" : draft.inspector).foregroundStyle(Color.credMuted)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Color.credMuted)
        }.reportCard()
    }

    private func row(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Color.credBlue).frame(width: 24)
            Text(text)
            Spacer()
            Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(Color.credMuted)
        }.frame(minHeight: 43).contentShape(Rectangle())
    }

    private func preferenceRow(_ title: String, _ icon: String, _ value: String) -> some View {
        AdaptiveRow {
            Image(systemName: icon).foregroundStyle(Color.credBlue).frame(width: 24)
            Text(title)
            Spacer()
            Text(value).foregroundStyle(Color.credMuted)
            Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(Color.credMuted)
        }.frame(minHeight: 43).contentShape(Rectangle())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HomeHeader(back: { dismiss() }, more: AnyView(
                    Button("Discard unsaved changes", role: .destructive) { dismiss() }
                ))
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Settings").font(.largeTitle.bold())
                        NavigationLink { BrandingForm(draft: $draft) } label: { profile }
                        Text("Reports").font(.title2.bold())
                        VStack(spacing: 4) {
                            NavigationLink { BrandingForm(draft: $draft) } label: { row("Business branding", "building.2") }
                            Divider()
                            NavigationLink {
                                DesignScreen(draft: draft) { updated in
                                    try persist(updated)
                                    draft = updated
                                    dismiss()
                                }
                            } label: { row("Report design", "paintpalette") }
                            Divider()
                            NavigationLink { SignatureSetting(data: $draft.signature) } label: { row("Signature", "signature") }
                            Divider()
                            NavigationLink {
                                TemplateLibrary(draft: $draft, persist: { try persistTemplates($0.templates) })
                            } label: { row("Inspection templates", "square.3.layers.3d") }
                        }.reportCard()
                        Text("Preferences").font(.title2.bold())
                        VStack(spacing: 4) {
                            Toggle(isOn: $draft.voice) {
                                Label {
                                    Text("Hands-free voice")
                                } icon: { Image(systemName: "waveform").foregroundStyle(Color.credBlue) }
                            }.tint(.green).frame(minHeight: 43)
                            Divider()
                            NavigationLink {
                                VoicePreferences(draft: $draft)
                            } label: {
                                preferenceRow("CRED Voice", "waveform.path", "\(draft.voiceSettings.name) · \(draft.voiceSettings.seconds)s")
                            }
                            Text("After sign-in, listen on this device even while locked. Pause from Inspections or turn off hands-free voice here.")
                                .font(.caption).foregroundStyle(Color.credMuted)
                            Divider()
                            Menu {
                                Picker("Appearance", selection: $draft.appearance) {
                                    ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                }
                            } label: {
                                preferenceRow("Appearance", "sun.max", draft.appearance.rawValue)
                            }
                        }.reportCard()
                    }.padding(16)
                }
                Button {
                    do { try persist(draft); dismiss() }
                    catch { errorText = error.localizedDescription }
                } label: { ActionFace(label: "Save changes") }.bottomBar()
            }.homeStyle().settingsError($errorText)
        }.tint(Color.credBlue)
    }
}

extension View {
    func settingsError(_ message: Binding<String>) -> some View {
        alert("CRED", isPresented: Binding(get: { !message.wrappedValue.isEmpty },
              set: { if !$0 { message.wrappedValue = "" } })) {
            Button("OK") { message.wrappedValue = "" }
        } message: { Text(message.wrappedValue) }
    }
}

struct BrandingForm: View {
    @Binding var draft: Preferences
    @State private var photo: PhotosPickerItem?
    @State private var errorText = ""

    var body: some View {
        Form {
            Section("Business branding") {
                TextField("Business name", text: $draft.business.name)
                if let bytes = draft.business.logo, let image = UIImage(data: bytes) {
                    Image(uiImage: image).resizable().scaledToFit().frame(height: 80)
                    Button("Remove logo", role: .destructive) { draft.business.logo = nil; photo = nil }
                }
                PhotosPicker("Choose logo", selection: $photo, matching: .images)
            }
            Section("Default inspector") {
                TextField("Inspector name", text: $draft.inspector).textContentType(.name)
            }
            Text("Branding applies to new inspections. Save changes in Settings.")
        }.navigationTitle("Business branding").settingsError($errorText)
            .task(id: photo) {
                guard let photo else { return }
                do {
                    guard let bytes = try await photo.loadTransferable(type: Data.self),
                          let image = UIImage(data: bytes), image.size.width > 0, image.size.height > 0 else {
                        throw SettingsError.logo
                    }
                    let scale = min(1, 512 / max(image.size.width, image.size.height))
                    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                    let format = UIGraphicsImageRendererFormat()
                    format.scale = 1
                    try Task.checkCancellation()
                    draft.business.logo = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
                        image.draw(in: CGRect(origin: .zero, size: size))
                    }
                } catch { if !Task.isCancelled { errorText = error.localizedDescription } }
            }
    }
}

private struct SignatureSetting: View {
    @Binding var data: Data?
    @State private var pad = PKCanvasView()
    @Environment(\.dismiss) private var dismiss
    @State private var errorText = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Draw your signature. You can choose to use it when approving a report.")
            SignatureCanvas(pad: pad).frame(height: 180).outlined()
            Button("Clear") { pad.drawing = PKDrawing() }
            if data != nil {
                Button("Remove saved signature", role: .destructive) { data = nil; dismiss() }
            }
            Spacer()
            Button {
                guard pad.drawing.bounds.width > 8, !pad.drawing.strokes.isEmpty else {
                    errorText = "Draw a signature first."; return
                }
                data = pad.drawing.dataRepresentation()
                dismiss()
            } label: { ActionFace(label: "Use signature") }
        }.padding().navigationTitle("Signature").settingsError($errorText)
            .onAppear { if let data, let drawing = try? PKDrawing(data: data) { pad.drawing = drawing } }
    }
}


private struct VoicePreferences: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: Preferences
    @StateObject private var tester = Voice()
    @State private var name = ""
    @State private var seconds = 5
    @State private var loaded = false
    @State private var showResult = false
    @FocusState private var editing: Bool

    private var choice: AssistantWake { AssistantWake(name, seconds: seconds) }
    private var valid: Bool { AssistantWake.valid(name.trimmed) }

    var body: some View {
        Form {
            Section("Assistant name") {
                TextField("Assistant name", text: $name)
                    .focused($editing).autocorrectionDisabled()
                    .textInputAutocapitalization(.words)
                    .disabled(tester.recording)
                    .onChange(of: name) { _, _ in showResult = false }
                if valid {
                    Text("Say “\(choice.name)” or “\(choice.greeting)” followed by your command.")
                } else {
                    Text("Use 2–32 letters in one to three words. Avoid “Hey” and command words like “Start” or “Save”.")
                        .foregroundStyle(.orange)
                }
                Button("Reset to CRED") { name = "CRED" }.disabled(tester.recording)
            }
            Section("Wake word test") {
                Text("Say the name once per attempt, then pause until the number changes. Try it with and without “Hey”. No commands run during this test.")
                if showResult {
                    Text(tester.status).font(.headline)
                    if let trial = tester.trial, trial.attempts > 0 {
                        Text("\(trial.matches) of \(trial.attempts) recognized")
                        if trial.attempts == 3 {
                            Text(trial.matches == 3 ? "All three recognized." : "Try a quieter spot or a more distinctive name.")
                        } else {
                            Text(trial.lastMatch ? "Name recognized." : "No match that time.")
                        }
                    }
                }
                Button {
                    editing = false
                    if tester.recording { tester.stop("Test stopped") }
                    else { showResult = true; tester.testWake(choice) }
                } label: {
                    Label(tester.recording ? "Stop test" : "Test wake word", systemImage: tester.recording ? "stop.circle" : "mic.circle")
                }.disabled(!valid || phase != .active)
            }
            Section("Conversation window") {
                Picker("Listen after a reply", selection: $seconds) {
                    ForEach(AssistantWake.windows, id: \.self) { Text("\($0)s").tag($0) }
                }.pickerStyle(.segmented).disabled(tester.recording)
                Text("After a question or capture reply, you have \(seconds) seconds to start speaking without repeating the name. Say “go to sleep” to end the conversation.")
            }
            Section {
                Button("Apply to settings") {
                    draft.assistantName = choice.name
                    draft.conversationSeconds = choice.seconds
                    dismiss()
                }.disabled(!valid || tester.recording)
            } footer: {
                Text("Tap Save changes on the Settings screen to keep these choices.")
            }
        }
        .navigationTitle("CRED Voice")
        .onAppear {
            guard !loaded else { return }
            name = draft.voiceSettings.name
            seconds = draft.voiceSettings.seconds
            loaded = true
        }
        .onDisappear { tester.stop() }
        .onChange(of: phase) { _, next in
            if next == .background && tester.recording { tester.stop("Test stopped") }
        }
    }
}
