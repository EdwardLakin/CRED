import SwiftUI
import Speech
import AVFoundation

@MainActor
final class VoiceMeter: ObservableObject {
    @Published private(set) var bars = Array(repeating: CGFloat(4), count: 19)
    private var lastUpdate = Date.distantPast

    func add(_ peak: Float) {
        guard Date().timeIntervalSince(lastUpdate) > 0.055 else { return }
        lastUpdate = Date()
        bars = Array(bars.dropFirst()) + [4 + 26 * min(1, CGFloat(peak) * 5)]
    }
}

@MainActor
final class Voice: ObservableObject {
    @Published var recording = false
    @Published var partial = ""
    @Published var status = ""
    @Published private(set) var handsFree = false
    let meter = VoiceMeter()
    var wake = WakeWord.cred
    private let speaker = AVSpeechSynthesizer()
    private var silence: Task<Void, Never>?
    private var recycle: Task<Void, Never>?
    private var promptedUntil = Date.distantPast
    private var initialReply: String?
    private var handler: ((VoiceIntent) -> String?)?
    private var recognizer: SFSpeechRecognizer?
    private let engine = AVAudioEngine()
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var token = UUID()
    private var tapped = false
    private var active = false

    func listen(_ handle: @escaping (VoiceIntent) -> String?, reply: String? = nil) {
        guard !recording else { return }
        handsFree = true
        initialReply = reply
        handler = handle
        start()
    }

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
                try setDucking(initialReply != nil)
                active = true
                self.recognizer = recognizer
                if let reply = initialReply {
                    initialReply = nil
                    speaker.speak(AVSpeechUtterance(string: reply))
                    repeat {
                        try? await Task.sleep(for: .milliseconds(250))
                        guard current == token else { return }
                    } while speaker.isSpeaking
                    try setDucking(false)
                    promptedUntil = Date().addingTimeInterval(10)
                }
                try listenAgain()
            } catch { stop("Could not start the microphone. Try typing.") }
        }
    }

    // Only duck other playback for speech, never for the open listening window.
    private func setDucking(_ enabled: Bool) throws {
        var options: AVAudioSession.CategoryOptions = [.allowBluetooth, .defaultToSpeaker, .mixWithOthers]
        if enabled { options.insert(.duckOthers) }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: options)
        try session.setActive(true)
    }

    private func listenAgain() throws {
        guard let recognizer, recording else { return }
        token = UUID()
        let current = token
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            stop("No microphone available.")
            return
        }
        let buffer = SFSpeechAudioBufferRecognitionRequest()
        buffer.requiresOnDeviceRecognition = true
        buffer.shouldReportPartialResults = true
        buffer.contextualStrings = [wake.rawValue, "Hydraulics", "Hour meter", "Add finding", "Save item",
                                    "Add another photo", "New item", "Add note", "Take a picture"]
        request = buffer
        let monitor = handsFree
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] samples, _ in
            buffer.append(samples)
            guard monitor, let channel = samples.floatChannelData?[0] else { return }
            var peak: Float = 0
            for index in stride(from: 0, to: Int(samples.frameLength), by: 8) {
                peak = max(peak, abs(channel[index]))
            }
            Task { @MainActor [weak self, peak] in
                guard let self, self.token == current else { return }
                self.meter.add(peak)
            }
        }
        tapped = true
        if !engine.isRunning { try engine.start() }
        status = handsFree ? "Listening for \(wake.rawValue)…" : "Listening…"
        task = recognizer.recognitionTask(with: buffer) { [weak self] result, error in
            let words = result?.bestTranscription.formattedString
            let done = result?.isFinal == true
            let failed = error != nil
            let noSpeech = (error as NSError?)?.code == 1110
            Task { @MainActor in
                guard let self, self.token == current else { return }
                if self.handsFree {
                    if failed && !noSpeech { self.stop("Voice interrupted. Tap Resume and repeat the last command."); return }
                    if let words, !words.isEmpty { self.partial = words }
                    if done || noSpeech { self.process(); return }
                    self.silence?.cancel()
                    self.silence = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(1550))
                        guard !Task.isCancelled, self.token == current else { return }
                        self.process()
                    }
                } else {
                    if let words, !words.isEmpty { self.partial = words }
                    if failed || done { self.stop(failed ? "Speech interrupted. Check the text." : "") }
                }
            }
        }
        if handsFree {
            recycle = Task { [weak self] in
                try? await Task.sleep(for: .seconds(48))
                guard !Task.isCancelled, let self, self.token == current, self.partial.isEmpty else { return }
                self.process()
            }
        }
    }

    private func process() {
        let intent = VoiceIntent.parse(partial, prompted: Date() < promptedUntil, wake: wake)
        partial = ""
        promptedUntil = .distantPast
        token = UUID()
        let current = token
        silence?.cancel()
        recycle?.cancel()
        if tapped { engine.inputNode.removeTap(onBus: 0); tapped = false }
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        if intent == .stop { stop("Voice off"); return }
        let reply = intent.flatMap { handler?($0) }
        guard handsFree else { return }
        if let reply {
            status = reply
            engine.stop()
            do { try setDucking(true) }
            catch { stop("Audio route changed. Tap Resume."); return }
            speaker.speak(AVSpeechUtterance(string: reply))
        }
        Task { [weak self] in
            guard let self else { return }
            repeat {
                try? await Task.sleep(for: .milliseconds(250))
                guard self.token == current else { return }
            } while self.speaker.isSpeaking
            do {
                if reply != nil {
                    try self.setDucking(false)
                    self.promptedUntil = Date().addingTimeInterval(10)
                }
                try self.listenAgain()
            } catch { self.stop("Voice interrupted. Tap Resume.") }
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
        silence?.cancel()
        recycle?.cancel()
        speaker.stopSpeaking(at: .immediate)
        if handsFree { partial = "" }
        initialReply = nil
        handsFree = false
        promptedUntil = .distantPast
        handler = nil
        recognizer = nil
        if engine.isRunning { engine.stop() }
        if tapped {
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
