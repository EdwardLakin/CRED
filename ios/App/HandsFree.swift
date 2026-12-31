import SwiftUI

struct HandsFreeCapture: View {
    @Environment(\.inspectionArchive) private var archive
    let job: Inspection
    let draft: Finding?
    @ObservedObject var voice: Voice
    let failure: String
    let pendingUnlock: Bool
    let cameraBusy: Bool
    let takePhoto: () -> Void
    let takeVideo: () -> Void
    let toggle: () -> Void
    let edit: () -> Void
    let save: () -> Void

    private var listening: Bool { voice.handsFree && voice.status.hasPrefix("Listening") }
    private var canSave: Bool {
        guard let draft, draft.hasEvidence, !cameraBusy, voice.partial.isEmpty else { return false }
        return !job.needsPhoto || !draft.photoIDs.isEmpty
    }

    private var capturedItems: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Captured items").font(.title2.bold())
                Text(String(job.findings.count)).font(.subheadline.bold())
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Color.credBlue.opacity(0.08), in: Capsule())
            }
            if job.findings.isEmpty {
                Text("Saved items will appear here as you capture them.").font(.subheadline).foregroundStyle(Color.credMuted)
            }
            ForEach(Array(job.findings.reversed())) { item in
                Divider()
                HStack(alignment: .top, spacing: 12) {
                    if let first = item.photoIDs.first, let image = photoPreview(archive, item.displayed(first), size: 180) {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: 58, height: 48).clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Image(systemName: "note.text").foregroundStyle(Color.credBlue)
                            .frame(width: 58, height: 48).background(Color.credBlue.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.displayTitle).font(.headline)
                        if !item.note.isEmpty, item.note != item.displayTitle {
                            Text(item.note).font(.subheadline).lineLimit(3)
                        }
                        Text(item.countLabel + (item.severity.map { " · " + $0.rawValue.capitalized } ?? ""))
                            .font(.caption).foregroundStyle(Color.credMuted)
                    }
                    Spacer()
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        .accessibilityLabel("Saved")
                }
            }
        }.reportCard()
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft?.name ?? draft?.step?.rawValue ?? "New item").font(.title3.bold())
            if let draft, let id = draft.photoIDs.first, let image = photoPreview(archive, draft.displayed(id), size: 900) {
                Button(action: edit) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 245)
                        .background(Color.black.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(alignment: .bottomTrailing) {
                            Text(draft.countLabel).font(.caption.bold()).foregroundStyle(.white)
                                .padding(8).background(.black.opacity(0.66), in: Capsule()).padding(8)
                        }
                }.accessibilityLabel("Edit photos and markup")
                Text("Say “\(voice.wake.name), add another photo” to keep it with this item.")
                    .font(.footnote).foregroundStyle(Color.credMuted)
            } else {
                Button(action: takePhoto) {
                    Label("Take photo", systemImage: "camera").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 128).foregroundStyle(Color.credBlue)
                        .background(Color.credBlue.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                }.disabled(!voice.partial.isEmpty)
            }
            if let draft, !draft.clips.isEmpty {
                Button(action: edit) { Label(draft.countLabel, systemImage: "play.rectangle") }
            }
            if let severity = draft?.severity { Text(severity.rawValue.capitalized).font(.subheadline.bold()) }
            VStack(spacing: 10) {
                VoiceWaveform(meter: voice.meter, active: listening)
                if let draft, !draft.note.isEmpty { Text(draft.note) }
                if !voice.partial.isEmpty { Text(voice.partial).foregroundStyle(Color.credBlue) }
                Divider()
                Text(draft == nil ? "Say “\(voice.wake.name), new item, \(job.nextPrompt ?? job.missing.first?.rawValue ?? "bathroom flooring")”" :
                        (job.needsPhoto && draft?.photoIDs.isEmpty == true ? "Add a photo to save this item." :
                            "Say “\(voice.wake.name), save item”"))
                    .font(.subheadline).foregroundStyle(Color.credMuted)
            }.frame(maxWidth: .infinity).multilineTextAlignment(.center)
        }.reportCard()
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("CRED Voice").font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer()
                        HStack(spacing: 5) {
                            Circle().frame(width: 9, height: 9)
                            Text(listening ? (voice.commandActive ? "Command" : "Listening") : (voice.handsFree ? "Active" : "Paused"))
                        }.font(.subheadline.bold()).foregroundStyle(listening ? Color.green : Color.credMuted)
                    }
                    Text(job.asset).font(.title3).padding(.top, -10)
                    preview
                    if pendingUnlock { Text("Saved on this device. Report updates when unlocked.").foregroundStyle(.orange) }
                    if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
                    if !listening && !voice.status.isEmpty { Text(voice.status).font(.footnote) }
                    AdaptiveRow {
                        Button(action: takePhoto) {
                            Label("Add photo", systemImage: "camera").frame(maxWidth: .infinity).reportCard()
                        }.disabled(!voice.partial.isEmpty)
                        Button(action: takeVideo) {
                            Label("Video", systemImage: "video").frame(maxWidth: .infinity).reportCard()
                        }.disabled(!voice.partial.isEmpty)
                        Button(action: toggle) {
                            Label(voice.handsFree ? "Pause" : "Resume", systemImage: voice.handsFree ? "pause" : "play")
                                .frame(maxWidth: .infinity).reportCard()
                        }
                    }.font(.headline).foregroundStyle(Color.credBlue)
                    capturedItems
                }.padding(16)
            }
            Button(action: save) { ActionFace(label: "Save item", icon: "checkmark") }
                .disabled(!canSave).opacity(canSave ? 1 : 0.45).bottomBar()
        }.disabled(cameraBusy)
    }
}


private struct VoiceWaveform: View {
    @ObservedObject var meter: VoiceMeter
    let active: Bool

    var body: some View {
        HStack(spacing: 4) {
            ForEach(meter.bars.indices, id: \.self) { i in
                Capsule().fill(Color.credBlue).frame(width: 4, height: active ? meter.bars[i] : 4)
            }
        }.frame(height: 32).accessibilityHidden(true)
    }
}
