import Foundation
import SherpaOnnx

/// Serialize model initialization and inference off the audio and UI actors.
actor VoiceARenderer {
    static let shared = VoiceARenderer()
    private var engine: SherpaOnnxOfflineTtsWrapper?
    private var cached: (text: String, samples: [Float])?

    func render(_ text: String) throws -> [Float] {
        try Task.checkCancellation()
        if let cached, cached.text == text { return cached.samples }
        guard !text.isEmpty, text.count <= 240 else { throw RenderError.invalidAudio }
        let samples = try autoreleasepool {
            let tts = try loadEngine()
            let audio = tts.generate(text: VoiceASpokenText.expandDigits(text), sid: 3, speed: 1.0) // Kokoro 1.0 af_heart
            guard audio.sampleRate == 24_000 else { throw RenderError.invalidAudio }
            let frames = audio.samples
            guard (2_400...360_000).contains(frames.count),
                  frames.allSatisfy({ $0.isFinite }),
                  let peak = frames.lazy.map({ abs($0) }).max(), peak > 0.01
            else { throw RenderError.invalidAudio }
            let gain = Float(0.8) / peak
            return frames.map { $0 * gain }
        }
        try Task.checkCancellation()
        cached = (text, samples)
        return samples
    }

    private func loadEngine() throws -> SherpaOnnxOfflineTtsWrapper {
        if let engine { return engine }
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("VoiceAModel", isDirectory: true)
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
