// Screenshot harness only. No listening or speech synthesis during capture.
import Foundation
actor VoiceARenderer {
    static let shared = VoiceARenderer()
    func prepare() {}
    func render(_ text: String, options: SpeechOptions = SpeechOptions()) throws -> [Float] {
        throw CancellationError()
    }
}
