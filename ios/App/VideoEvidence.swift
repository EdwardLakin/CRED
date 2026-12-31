import SwiftUI
import AVKit
import PhotosUI
import UniformTypeIdentifiers
import CoreTransferable

private struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return Self(url: copy)
        }
    }
}

struct VideoRecorder: UIViewControllerRepresentable {
    let complete: (URL?) -> Void
    static var available: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera) &&
        (UIImagePickerController.availableMediaTypes(for: .camera)?.contains(UTType.movie.identifier) == true)
    }
    static func permission() async -> Bool {
        guard available, await AVCaptureDevice.requestAccess(for: .video) else { return false }
        return await AVCaptureDevice.requestAccess(for: .audio)
    }
    func makeCoordinator() -> Coordinator { Coordinator(complete) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.movie.identifier]
        picker.cameraCaptureMode = .video
        picker.videoMaximumDuration = VideoClip.limit
        picker.videoQuality = .typeHigh
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let complete: (URL?) -> Void
        init(_ complete: @escaping (URL?) -> Void) { self.complete = complete }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { complete(nil) }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            complete(info[.mediaURL] as? URL)
        }
    }
}

struct ClipPlayer: View {
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer
    init(url: URL) { _player = State(initialValue: AVPlayer(url: url)) }
    var body: some View {
        NavigationStack {
            VideoPlayer(player: player).onAppear { player.play() }.onDisappear { player.pause() }
                .toolbar { Button("Done") { dismiss() } }
        }
    }
}

struct VideoEvidence: View {
    @Environment(\.inspectionArchive) private var archive
    @Binding var item: Finding
    @Binding var loading: Bool
    @Binding var failure: String
    @Binding var added: [VideoClip]
    let launch: Launch
    @State private var gallery = false
    let checkpoint: () -> Void
    @State private var recording = false
    @State private var started = false
    @State private var selection: [PhotosPickerItem] = []
    @State private var playing: VideoClip?
    @State private var removing: VideoClip?

    private func record() {
        loading = true
        Task {
            defer { loading = false }
            if await VideoRecorder.permission() { recording = true }
            else { failure = "Check camera and microphone access or choose a saved video." }
        }
    }
    private func attach(_ url: URL) async throws {
        let clip = try await ClipCodec.compress(url, into: archive)
        added.append(clip)
        item.clips.append(clip)
        checkpoint()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AdaptiveRow(spacing: 10) {
                Button(action: record) { Label("Record video", systemImage: "video") }
                Button { gallery = true } label: { Label("Choose videos", systemImage: "film") }
            }.buttonStyle(.bordered)
            Text("Up to 60 seconds each. Anyone with the signed PDF link can watch after sync.")
                .font(.footnote).foregroundStyle(Color.credMuted)
            ForEach(item.clips) { clip in
                HStack {
                    Button { playing = clip } label: {
                        if let image = UIImage(contentsOfFile: archive.poster(clip.id).path) {
                            Image(uiImage: image).resizable().scaledToFit().frame(width: 110, height: 72)
                        }
                        Label("Play video", systemImage: "play.circle.fill")
                    }
                    Spacer()
                    if added.contains(clip) {
                        Button(role: .destructive) { removing = clip } label: {
                            Image(systemName: "trash").padding()
                        }.accessibilityLabel("Remove video")
                    }
                }
            }
        }
        .photosPicker(isPresented: $gallery, selection: $selection, maxSelectionCount: 10,
                      selectionBehavior: .ordered, matching: .videos)
        .task {
            guard !started else { return }
            started = true
            await Task.yield()
            if launch == .video { record() }
            if launch == .videos { gallery = true }
        }
        .alert("Remove this video?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { clip in
            Button("Remove", role: .destructive) {
                item.clips.removeAll { $0.id == clip.id }
                checkpoint()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $playing) { clip in ClipPlayer(url: archive.movie(clip.id)) }
        .fullScreenCover(isPresented: $recording) {
            VideoRecorder { url in
                guard let url else { recording = false; return }
                loading = true
                failure = ""
                Task {
                    defer {
                        try? FileManager.default.removeItem(at: url)
                        loading = false
                        recording = false
                    }
                    do { try await attach(url) } catch { failure = error.localizedDescription }
                }
            }.ignoresSafeArea().overlay { if loading { ProgressView("Saving video…").padding().background(.regularMaterial) } }
        }
        .onChange(of: selection) { _, picks in
            guard !picks.isEmpty else { return }
            loading = true
            failure = ""
            Task {
                defer { loading = false; selection = [] }
                for pick in picks {
                    do {
                        guard let file = try await pick.loadTransferable(type: PickedMovie.self) else { throw ClipCodec.Failure.format }
                        defer { try? FileManager.default.removeItem(at: file.url) }
                        try await attach(file.url)
                    } catch { failure = error.localizedDescription }
                }
            }
        }
    }
}
