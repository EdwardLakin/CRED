import AVFoundation

// Keep the headset's negotiated sample rate/format out of the recognizer.
// One converter per engine preserves the resampler state across tap buffers.
final class HeadsetSpeechPCM {
    private let converter: AVAudioConverter
    private let target: AVAudioFormat

    init?(source: AVAudioFormat) {
        guard source.sampleRate > 0, source.channelCount > 0,
              let target = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
              let converter = AVAudioConverter(from: source, to: target) else { return nil }
        self.converter = converter
        self.target = target
    }

    func convert(_ input: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard input.frameLength > 0, input.format == converter.inputFormat else { return nil }
        let capacity = AVAudioFrameCount(ceil(Double(input.frameLength) * target.sampleRate / input.format.sampleRate)) + 32
        guard let result = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var supplied = false
        var failure: NSError?
        let status = converter.convert(to: result, error: &failure) { _, inputStatus in
            if supplied {
                inputStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            inputStatus.pointee = .haveData
            return input
        }
        return status == .error || failure != nil || result.frameLength == 0 ? nil : result
    }

    static func meter(_ input: AVAudioPCMBuffer) -> Float? {
        guard input.frameLength > 0, let samples = input.floatChannelData?[0] else { return nil }
        let n = Int(input.frameLength)
        let stride = input.format.isInterleaved ? Int(input.format.channelCount) : 1
        var energy: Float = 0
        for i in 0..<n { let s = samples[i * stride]; energy += s * s }
        let rms = sqrt(energy / Float(n))
        return min(1, max(0, (20 * log10(max(rms, 0.000_01)) + 65) / 65))
    }
}
