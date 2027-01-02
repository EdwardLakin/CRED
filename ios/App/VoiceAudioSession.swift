import AVFoundation

// The session is shared with dictation and video capture. Scope the recording
// preference to the wake listener, including its spoken replies and wake test.
struct VoiceAudioSession {
    private var previousAlerts: Bool?

    mutating func configure(_ session: AVAudioSession, listening: Bool, speaking: Bool = false) throws {
        var options: AVAudioSession.CategoryOptions = [.allowBluetoothHFP, .defaultToSpeaker, .mixWithOthers]
        if speaking { options.insert(.duckOthers) }
        if listening && previousAlerts == nil {
            previousAlerts = session.allowHapticsAndSystemSoundsDuringRecording
        }
        try session.setCategory(.playAndRecord, mode: .default, options: options)
        // Mixing alone doesn't enable iOS notification tones during mic input.
        // Don't disable voice if a route cannot honor this preference.
        if listening && !session.allowHapticsAndSystemSoundsDuringRecording {
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        }
    }

    mutating func restore(_ session: AVAudioSession) {
        guard let previousAlerts else { return }
        self.previousAlerts = nil
        if session.allowHapticsAndSystemSoundsDuringRecording != previousAlerts {
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(previousAlerts)
        }
    }
}
