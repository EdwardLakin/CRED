import Foundation
import SherpaOnnx

/// Serialize model initialization and inference off the audio and UI actors.
actor VoiceARenderer {
    static let shared = VoiceARenderer()
    private let resources: URL?
    init(resources: URL? = Bundle.main.resourceURL) { self.resources = resources }
    private var engine: SherpaOnnxOfflineTtsWrapper?
    private var cached: (text: String, options: SpeechOptions, samples: [Float])?

    // Pay first-inference costs while listening for the wake word.
    func prepare() {
        guard engine == nil else { return }
        _ = try? render("Ready.")
    }

    func render(_ text: String, options: SpeechOptions = SpeechOptions()) throws -> [Float] {
        try Task.checkCancellation()
        if let cached, cached.text == text, cached.options == options { return cached.samples }
        guard !text.isEmpty, text.count <= 240 else { throw RenderError.invalidAudio }
        let tts = try loadEngine()
        var samples: [Float] = []
        let phrases = VoiceASpokenText.phrases(text, options: options)
        guard !phrases.isEmpty, phrases.reduce(0, { $0 + $1.text.count }) <= 1200 else {
            throw RenderError.invalidAudio
        }
        for phrase in phrases {
            try Task.checkCancellation()
            let frames: [Float] = try autoreleasepool {
                let audio = tts.generate(text: phrase.text, sid: 3, speed: options.rate) // Kokoro af_heart
                guard audio.sampleRate == 24_000 else { throw RenderError.invalidAudio }
                return audio.samples
            }
            guard frames.allSatisfy({ $0.isFinite }),
                  let start = frames.firstIndex(where: { abs($0) > 0.001 }),
                  let end = frames.lastIndex(where: { abs($0) > 0.001 }) else {
                throw RenderError.invalidAudio
            }
            // Leave a short safety margin around speech, replacing model silence
            // with a predictable pause at each clause boundary.
            let clip = frames[max(0, start - 480)..<min(frames.count, end + 721)]
            guard samples.count + clip.count + phrase.pauseMS * 24 <= 480_000 else {
                throw RenderError.invalidAudio
            }
            samples.append(contentsOf: clip)
            samples.append(contentsOf: repeatElement(Float.zero, count: phrase.pauseMS * 24))
        }
        guard samples.count >= 2400, let peak = samples.lazy.map({ abs($0) }).max(), peak > 0.01
        else { throw RenderError.invalidAudio }
        let gain = Float(0.8) / peak
        samples = samples.map { $0 * gain }
        try Task.checkCancellation()
        cached = (text, options, samples)
        return samples
    }

    private func loadEngine() throws -> SherpaOnnxOfflineTtsWrapper {
        if let engine { return engine }
        guard let dir = resources?.appendingPathComponent("VoiceAModel", isDirectory: true)
        else { throw RenderError.modelUnavailable }
        func asset(_ name: String) throws -> String {
            let path = dir.appendingPathComponent(name).path
            guard FileManager.default.isReadableFile(atPath: path) else { throw RenderError.modelUnavailable }
            return path
        }
        let kokoro = sherpaOnnxOfflineTtsKokoroModelConfig(
            model: try asset("model.onnx"),
            voices: try asset("voices.bin"),
            tokens: try asset("tokens.txt"),
            lexicon: try asset("lexicon-us-en.txt") + "," + asset("lexicon-zh.txt")
        )
        let model = sherpaOnnxOfflineTtsModelConfig(kokoro: kokoro, numThreads: 2, provider: "cpu")
        var config = sherpaOnnxOfflineTtsConfig(model: model)
        let loaded = SherpaOnnxOfflineTtsWrapper(config: &config)
        guard loaded.tts != nil, loaded.sampleRate == 24_000, loaded.numSpeakers > 3
        else { throw RenderError.modelUnavailable }
        engine = loaded
        return loaded
    }

    private enum RenderError: Error { case modelUnavailable, invalidAudio }
}
