import SwiftUI
import Speech
import AVFoundation

@MainActor
final class Voice: ObservableObject {
    @Published var recording = false
    @Published var partial = ""
    @Published var status = ""
    private let engine = AVAudioEngine()
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var token = UUID()
    private var tapped = false
    private var active = false

    func start() {
        guard !recording else { return }
        recording = true
        partial = ""
        status = "Checking permissions…"
        token = UUID()
        let current = token
        Task {
            let speech = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard current == token else { return }
            guard speech == .authorized, await AVAudioApplication.requestRecordPermission() else {
                if current == token { stop("Allow microphone and speech in Settings or type your note.") }
                return
            }
            guard current == token else { return }
            guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
                  recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
                stop("On-device English speech unavailable. Type your note.")
                return
            }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement)
                try session.setActive(true)
                active = true
                let input = engine.inputNode
                let format = input.outputFormat(forBus: 0)
                guard format.channelCount > 0, format.sampleRate > 0 else {
                    stop("No microphone available.")
                    return
                }
                let buffer = SFSpeechAudioBufferRecognitionRequest()
                buffer.requiresOnDeviceRecognition = true
                buffer.shouldReportPartialResults = true
                request = buffer
                input.installTap(onBus: 0, bufferSize: 1024, format: format) { samples, _ in
                    buffer.append(samples)
                }
                tapped = true
                try engine.start()
                status = "Listening…"
                task = recognizer.recognitionTask(with: buffer) { [weak self] result, error in
                    let text = result?.bestTranscription.formattedString
                    let done = result?.isFinal == true
                    let failed = error != nil
                    Task { @MainActor in
                        guard let self, self.token == current else { return }
                        if let text, !text.isEmpty { self.partial = text }
                        if failed || done { self.stop(failed ? "Speech interrupted. Check the text." : "") }
                    }
                }
            } catch { stop("Could not start the microphone. Try typing.") }
        }
    }

    func finish() {
        guard tapped else { stop(); return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        tapped = false
        request?.endAudio()
        status = "Finishing transcript…"
        let current = token
        Task {
            try? await Task.sleep(for: .seconds(2))
            if current == token { stop("Check the last words before applying.") }
        }
    }

    func stop(_ message: String = "") {
        token = UUID()
        if tapped {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        if active {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            active = false
        }
        recording = false
        status = message
    }
}
