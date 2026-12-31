import SwiftUI
import UIKit
import Speech
import AVFoundation

@MainActor
final class VoiceMeter: ObservableObject {
    @Published private(set) var bars = Array(repeating: CGFloat(4), count: 19)
    func add(_ peak: Float) {
        bars = Array(bars.dropFirst()) + [4 + 26 * min(1, CGFloat(peak))]
    }
}

// The engine owns one tap. Rotate recognition requests without changing the
// engine graph. The lock fences append/endAudio against request replacement.
private final class VoiceInputGate: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var converter: HeadsetSpeechPCM?
    private var peak: Float = 0
    func configure(_ format: AVAudioFormat) {
        lock.lock(); defer { lock.unlock() }
        converter = HeadsetSpeechPCM(source: format)
    }
    func replace(_ next: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); defer { lock.unlock() }
        request?.endAudio()
        request = next
    }
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard let request else { return }
        if let level = HeadsetSpeechPCM.meter(buffer) { peak = max(peak, level) }
        if let converter {
            if let pcm = converter.convert(buffer) { request.append(pcm) }
        } else { request.append(buffer) }
    }
    func takePeak() -> Float {
        lock.lock(); defer { lock.unlock() }
        let value = peak
        peak = 0
        return value
    }
}

@MainActor
final class Voice: ObservableObject {
    @Published var recording = false
    @Published var partial = ""
    @Published var status = ""
    @Published private(set) var handsFree = false
    @Published private(set) var commandActive = false
    let meter = VoiceMeter()
    @Published private(set) var wake = AssistantWake()
    @Published private(set) var trial: WakeTrial?

    private var speech = SpeechOptions()

    func configureVoice(_ value: AssistantWake, speech: SpeechOptions) {
        self.speech = speech
        guard wake != value else { return }
        wake = value
        if handsFree && engine?.isRunning == true { resetToWake() }
    }

    // Settings owns a separate Voice instance. Never arm it or route test audio to process().
    func testWake(_ value: AssistantWake) {
        guard !recording, !handsFree else { return }
        wake = value
        trial = WakeTrial(wake: value)
        begin(nil)
    }

    private func finishAttempt() {
        guard var result = trial, recording else { return }
        result.score(candidate)
        trial = result
        if result.attempts == 3 { stop("Test complete"); return }
        beginRecognition(prompt: false)
    }

    private func sample(_ words: String?, final: Bool) {
        if let words, !words.isEmpty {
            candidate = words
            silence?.cancel()
            let current = cycle
            silence = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1800))
                guard let self, !Task.isCancelled, self.cycle == current else { return }
                self.finishAttempt()
            }
        }
        if final { finishAttempt() }
    }
    private let gate = VoiceInputGate()
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var recognizer: SFSpeechRecognizer?
    private var recognition: SFSpeechRecognitionTask?
    private var setup = SpokenInspection()
    private var launchID: UUID?
    private var createInspection: ((String) throws -> UUID)?

    func configureHome(_ create: ((String) throws -> UUID)?) {
        createInspection = create
        setup = SpokenInspection()
        if create != nil { launchID = nil }
        if scope == nil && handsFree && engine?.isRunning == true { resetToWake() }
    }

    func enterInspection(_ id: UUID) -> Bool {
        guard launchID == id, handsFree, scope != nil else { return false }
        launchID = nil
        // The asset sheet starts the setup conversation.
        return true
    }

    var assetAction: ((String) -> Bool)?
    private var assetInput: ((String) -> Void)?
    func bindAssets(_ id: UUID, receive: @escaping (String) -> Void) {
        setContext(id) { _ in nil }
        assetInput = receive
    }
    func askAsset(_ text: String) {
        guard handsFree, engine?.isRunning == true else { return }
        player?.stop()
        speak(text, expectsAnswer: true)
    }
    func awaitWake() {
        if handsFree && engine?.isRunning == true { resetToWake() }
    }

    private var scope: UUID?
    private var handler: ((VoiceIntent) -> String?)?
    private var lifetime = UUID()
    private var cycle = UUID()
    private var silence: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var meterTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var observerTask: Task<Void, Never>?
    private var routeTask: Task<Void, Never>?
    private var resetTask: Task<Void, Never>?
    private var candidate = ""
    private var conversation = CaptureConversation()
    private var hasDraft: (() -> Bool)?
    private var inspectionContext: (() -> String)?
    private var inference: Task<Void, Never>?
    private var prompted = false
    private var activated = false
    private var ducked = false
    private var duckUnavailable = false
    private var tapped = false
    private var failures = 0
    private var interruption = VoiceInterruption()

    // A screen can only clear its own registration; late callbacks cannot
    // send a command to a previous inspection.
    func setContext(_ id: UUID, hasDraft: @escaping () -> Bool = { false }, context: @escaping () -> String = { "" }, _ handle: @escaping (VoiceIntent) -> String?) {
        let changed = scope != id
        assetInput = nil
        assetAction = nil
        scope = id
        self.hasDraft = hasDraft
        inspectionContext = context
        handler = handle
        if changed && handsFree && engine?.isRunning == true { resetToWake() }
    }
    func clearContext(_ id: UUID) {
        guard scope == id else { return }
        assetInput = nil
        assetAction = nil
        scope = nil
        hasDraft = nil
        inspectionContext = nil
        handler = nil
        if handsFree && engine?.isRunning == true { resetToWake() }
    }
    private func resetToWake() {
        player?.stop()
        renderTask?.cancel()
        beginRecognition(prompt: false)
    }

    func arm(reply: String? = nil) {
        guard !recording else { return }
        handsFree = true
        begin(reply)
    }
    func start() {
        guard !recording else { return }
        handsFree = false
        begin(nil)
    }
    private func begin(_ reply: String?) {
        recording = true
        partial = ""
        status = "Checking permissions…"
        failures = 0
        duckUnavailable = false
        lifetime = UUID()
        let current = lifetime
        Task {
            let permission = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard current == lifetime else { return }
            // AVAudioApplication is available on CRED's iOS 17 minimum.
            let mic = await AVAudioApplication.requestRecordPermission()
            guard current == lifetime else { return }
            guard permission == .authorized, mic else {
                stop("Allow microphone and speech in Settings, then tap Resume.")
                return
            }
            recognizer = ["en-CA", "en-US"].compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
                .first { $0.supportsOnDeviceRecognition && $0.isAvailable }
            guard recognizer != nil else { stop("On-device English speech unavailable. Type your note."); return }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playAndRecord, mode: .default,
                                        options: [.allowBluetooth, .defaultToSpeaker, .mixWithOthers])
                try session.setActive(true)
                activated = true
                if let headset = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }),
                   !session.currentRoute.inputs.contains(where: { $0.uid == headset.uid }) {
                    try? session.setPreferredInput(headset)
                    try? await Task.sleep(for: .milliseconds(350))
                }
                guard current == lifetime else { return }
                try buildEngine()
                observeAudio()
                monitor()
                if handsFree, reply == nil {
                    Task(priority: .utility) { await VoiceARenderer.shared.prepare() }
                }
                if let reply, handsFree { speak(reply, expectsAnswer: reply.hasSuffix("?")) }
                else { beginRecognition(prompt: false) }
            } catch { stop("Could not start the microphone. Tap Resume or type your note.") }
        }
    }
    private func buildEngine() throws {
        let next = AVAudioEngine()
        engine = next
        let input = next.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate.isFinite, format.sampleRate > 0, format.channelCount > 0,
              let output = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)
        else { throw CocoaError(.featureUnsupported) }
        let node = AVAudioPlayerNode()
        player = node
        next.attach(node)
        next.connect(node, to: next.mainMixerNode, format: output)
        gate.configure(format)
        let inputGate = gate
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in inputGate.append(buffer) }
        tapped = true
        next.prepare()
        try next.start()
    }
    private func endRecognition() {
        cycle = UUID()
        inference?.cancel()
        inference = nil
        silence?.cancel()
        deadline?.cancel()
        gate.replace(nil)
        recognition?.cancel()
        recognition = nil
    }
    // Like the technician app, change mixing options only for a reply. If
    // the OS invalidates the engine, stop rather than manipulate a live tap.
    private func restoreMusic() -> Bool {
        guard ducked else { return true }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default,
                options: [.allowBluetooth, .defaultToSpeaker, .mixWithOthers])
            ducked = false
            return true
        } catch {
            stop("Could not restore audio mixing. Tap Resume.")
            return false
        }
    }
    private func lowerMusic() -> Bool {
        guard !duckUnavailable, !ducked else { return true }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default,
                options: [.allowBluetooth, .defaultToSpeaker, .mixWithOthers, .duckOthers])
            ducked = true
        } catch { duckUnavailable = true; return true }
        if engine?.isRunning != true {
            duckUnavailable = true
            guard restoreMusic(), engine?.isRunning == true else {
                stop("Audio route changed. Tap Resume.")
                return false
            }
        }
        return true
    }
    private func beginRecognition(prompt: Bool) {
        endRecognition()
        guard restoreMusic() else { return }
        guard recording, let recognizer, recognizer.isAvailable, engine?.isRunning == true else {
            stop("Microphone unavailable. Tap Resume."); return
        }
        candidate = ""
        partial = ""
        if !prompt { conversation = CaptureConversation(); setup = SpokenInspection() }
        prompted = prompt
        commandActive = prompt
        status = handsFree ? (prompt ? "Conversation active…" : wake.listening) : "Listening…"
        let current = cycle
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.contextualStrings = [wake.name, wake.greeting, "Start a new house inspection", "Start a new inspection", "Add finding", "Add an item", "Add item", "Save item", "New item", "Add note", "Hydraulics", "Hour meter", "Take a picture", "Record a video"]
        gate.replace(request)
        recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let words = result?.bestTranscription.formattedString
            let done = result?.isFinal == true
            let failed = error != nil
            let noSpeech = (error as NSError?)?.code == 1110
            Task { @MainActor in
                guard let self, self.cycle == current else { return }
                if self.trial != nil {
                    if failed && !noSpeech { self.stop("Speech interrupted. Please retry."); return }
                    self.sample(words, final: done || noSpeech)
                    return
                }
                if !self.handsFree {
                    if let words, !words.isEmpty { self.partial = words }
                    if failed || done { self.stop(failed && !noSpeech ? "Speech interrupted. Check the text." : "") }
                    return
                }
                if failed && !noSpeech {
                    self.failures += 1
                    if self.failures > 2 { self.stop("Voice interrupted. Tap Resume and repeat the last command."); return }
                    // Never execute a partial command after an unexpected error.
                    self.endRecognition()
                    let retry = self.cycle
                    self.deadline = Task { [weak self] in
                        try? await Task.sleep(for: .seconds(1))
                        guard let self, !Task.isCancelled, self.cycle == retry else { return }
                        self.beginRecognition(prompt: false)
                    }
                    return
                }
                if let words, !words.isEmpty {
                    self.failures = 0
                    // Idle conversation is neither shown nor retained.
                    if VoiceIntent.parse(words, prompted: self.prompted, wake: self.wake) != nil {
                        self.candidate = words
                        self.partial = words
                        self.commandActive = true
                    } else {
                        self.candidate = ""
                        self.partial = ""
                        self.commandActive = self.prompted
                    }
                }
                if done || noSpeech { self.process(); return }
                self.silence?.cancel()
                guard !self.candidate.isEmpty else { return }
                self.silence = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(1800))
                    guard let self, !Task.isCancelled, self.cycle == current else { return }
                    self.process()
                }
            }
        }
        if let trial {
            status = "Listening · Attempt \(trial.attempts + 1) of 3"
            deadline = Task { [weak self] in
                try? await Task.sleep(for: .seconds(7))
                guard let self, !Task.isCancelled, self.cycle == current else { return }
                self.finishAttempt()
            }
        } else if handsFree {
            let timeout = prompt ? wake.seconds : 40
            deadline = Task { [weak self] in
                try? await Task.sleep(for: .seconds(timeout))
                guard let self, !Task.isCancelled, self.cycle == current else { return }
                // An in-progress utterance has its own end-of-speech timer.
                if prompt && !self.candidate.isEmpty { return }
                self.process()
            }
        }
    }
    private func process() {
        let input = candidate
        let intent = VoiceIntent.parse(input, prompted: prompted, wake: wake)
        endRecognition()
        partial = ""
        candidate = ""
        guard handsFree else { return }
        guard var intent else { beginRecognition(prompt: false); return }
        if intent == .stop { stop("Voice paused"); return }
        if CaptureConversation.ends(input, wake: wake) { beginRecognition(prompt: false); return }
        if let assetInput {
            assetInput(SpokenInspection.body(input, wake: wake))
            return
        }
        if scope == nil, let createInspection {
            let event: SpokenInspection.Outcome = AssetProfile.launch(input, wake: wake) == nil ? setup.hear(input, wake: wake) : .create(input)
            switch event {
            case .ask(let question): speak(question, expectsAnswer: true)
            case .finish(let message): speak(message, expectsAnswer: false)
            case .create(let title):
                do {
                    launchID = try createInspection(title)
                    beginRecognition(prompt: false)
                } catch {
                    speak("Could not start the inspection. Check the dashboard.", expectsAnswer: false)
                }
            }
            return
        }
        if scope != nil, let assetAction, assetAction(SpokenInspection.body(input, wake: wake)) {
            beginRecognition(prompt: false)
            return
        }
        if scope != nil, SpokenInspection.requestedType(input, wake: wake) != nil {
            speak("Return to Inspections to start another report.", expectsAnswer: false)
            return
        }
        if scope != nil {
            intent = conversation.capture(intent, input: input, wake: wake, hasDraft: hasDraft?() ?? false)
        }
        if intent == .unknown, let context = inspectionContext?() {
            let current = cycle
            let history = conversation.turns
            status = "Thinking…"
            let question = SpokenInspection.body(input, wake: wake)
            inference = Task { [weak self] in
                let (action, answer) = await CaptureAssistant.respond(input: question, context: context, history: history)
                guard let self, !Task.isCancelled, self.cycle == current, self.handsFree else { return }
                guard self.inspectionContext?() == context else { self.beginRecognition(prompt: false); return }
                if let action { self.apply(action, input: input) }
                else { self.respond(answer, input: input) }
            }
            deadline = Task { [weak self] in
                try? await Task.sleep(for: .seconds(12))
                guard let self, !Task.isCancelled, self.cycle == current else { return }
                self.speak("That took too long. Say \(self.wake.name) to try again.", expectsAnswer: false)
            }
            return
        }
        apply(intent, input: input)
    }
    private func apply(_ intent: VoiceIntent, input: String) {
        let before = cycle
        let reply = handler?(intent) ?? (scope == nil ? "Open an inspection to capture items." : nil)
        guard handsFree, cycle == before else { return }
        if let reply { respond(reply, input: input) }
        else { beginRecognition(prompt: false) }
    }
    private func respond(_ reply: String, input: String) {
        if scope != nil { conversation.remember(input, reply) }
        speak(reply, expectsAnswer: scope != nil)
    }
    func readFindings(_ parts: [String]) {
        guard let first = parts.first else { return }
        speak(first, expectsAnswer: true, remaining: parts.dropFirst())
    }
    private func speak(_ reply: String, expectsAnswer: Bool, remaining: ArraySlice<String> = []) {
        endRecognition()
        commandActive = true
        status = reply
        let current = cycle
        renderTask?.cancel()
        let options = speech
        renderTask = Task { [weak self] in
            do {
                let samples = try await VoiceARenderer.shared.render(String(reply.prefix(220)), options: options)
                guard let self, !Task.isCancelled, self.cycle == current, let player = self.player,
                      self.engine?.isRunning == true,
                      let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1),
                      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
                      let channel = buffer.floatChannelData?[0] else { return }
                buffer.frameLength = AVAudioFrameCount(samples.count)
                samples.withUnsafeBufferPointer { source in
                    if let base = source.baseAddress { channel.update(from: base, count: samples.count) }
                }
                guard self.lowerMusic(), self.cycle == current else { return }
                player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, self.cycle == current else { return }
                        if let next = remaining.first {
                            self.speak(next, expectsAnswer: expectsAnswer, remaining: remaining.dropFirst())
                        } else {
                            self.beginRecognition(prompt: expectsAnswer)
                        }
                    }
                }
                self.watchReply(current, seconds: Double(buffer.frameLength) / format.sampleRate + 5, timeout: "Playback interrupted. " + reply)
                player.play()
            } catch {
                guard let self, self.cycle == current, !Task.isCancelled else { return }
                // Do not silently switch to the old robotic voice.
                self.beginRecognition(prompt: expectsAnswer)
                self.status = "Voice A unavailable. " + reply
            }
        }
        // Model startup must never consume the time needed to play the reply.
        watchReply(current, seconds: 25, timeout: "Voice took too long. " + reply)
    }
    private func watchReply(_ current: UUID, seconds: Double, timeout: String) {
        deadline?.cancel()
        deadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled, self.cycle == current else { return }
            self.renderTask?.cancel()
            self.player?.stop()
            self.beginRecognition(prompt: false)
            if self.engine?.isRunning == true { self.status = timeout }
        }
    }
    private func monitor() {
        meterTask?.cancel()
        meterTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                if self.engine?.isRunning != true {
                    self.stop("Audio route changed. Tap Resume.")
                    return
                }
                if self.handsFree && UIApplication.shared.applicationState == .active {
                    self.meter.add(self.gate.takePeak())
                }
            }
        }
    }
    private func observeAudio() {
        observerTask?.cancel()
        routeTask?.cancel()
        resetTask?.cancel()
        routeTask = Task { [weak self] in
            for await event in NotificationCenter.default.notifications(named: AVAudioSession.routeChangeNotification) {
                guard let self, !Task.isCancelled,
                      let raw = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { continue }
                self.stop("Audio device disconnected. Tap Resume when ready.")
            }
        }
        resetTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: AVAudioSession.mediaServicesWereResetNotification) {
                guard let self, !Task.isCancelled else { return }
                self.stop("Audio services restarted. Tap Resume.")
            }
        }
        observerTask = Task { [weak self] in
            for await event in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification) {
                guard let self, !Task.isCancelled,
                      let raw = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw) else { continue }
                if type == .began {
                    let resume = self.handsFree
                    self.stop("Voice paused during audio interruption.", preserveObserver: true)
                    self.interruption.begin(listening: resume)
                } else {
                    let options = AVAudioSession.InterruptionOptions(rawValue: event.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                    if self.interruption.end(allowed: options.contains(.shouldResume)) { self.arm() }
                }
            }
        }
    }
    func finish() {
        guard !handsFree, recording, recognition != nil else { stop(); return }
        gate.replace(nil)
        status = "Finishing transcript…"
        let current = cycle
        deadline?.cancel()
        deadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled, self.cycle == current else { return }
            self.stop("Check the last words before applying.")
        }
    }
    func stop(_ message: String = "", preserveObserver: Bool = false) {
        setup = SpokenInspection()
        launchID = nil
        lifetime = UUID()
        endRecognition()
        renderTask?.cancel()
        meterTask?.cancel()
        routeTask?.cancel()
        resetTask?.cancel()
        if !preserveObserver { observerTask?.cancel(); interruption.cancel() }
        player?.stop()
        engine?.stop()
        if tapped { engine?.inputNode.removeTap(onBus: 0); tapped = false }
        player = nil
        engine = nil
        recognizer = nil
        if activated {
            if ducked {
                try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default,
                    options: [.allowBluetooth, .defaultToSpeaker, .mixWithOthers])
            }
            ducked = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            activated = false
        }
        if handsFree { partial = "" }
        candidate = ""
        conversation = CaptureConversation()
        prompted = false
        handsFree = false
        commandActive = false
        recording = false
        status = message
    }
}
