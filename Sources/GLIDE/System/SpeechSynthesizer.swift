import Foundation
import AVFoundation

/// Free, on-device text-to-speech using macOS's built-in speech synthesizer.
/// No API key, no network, no audio leaves your Mac.
public final class SpeechSynthesizer: NSObject, @unchecked Sendable, AVSpeechSynthesizerDelegate {
    public static let shared = SpeechSynthesizer()

    private let synthesizer = AVSpeechSynthesizer()
    public private(set) var isSpeaking: Bool = false

    /// Voice identifier to use. Nil lets the system pick the default free voice.
    public var voiceIdentifier: String? {
        didSet { defaults.set(voiceIdentifier, forKey: "glide.tts.voice") }
    }
    public var enabled: Bool {
        didSet { defaults.set(enabled, forKey: "glide.tts.enabled") }
    }
    public var rate: Float {
        didSet { defaults.set(rate, forKey: "glide.tts.rate") }
    }

    private let defaults = UserDefaults.standard

    private override init() {
        self.enabled = defaults.object(forKey: "glide.tts.enabled") == nil
            ? true
            : defaults.bool(forKey: "glide.tts.enabled")
        self.rate = defaults.object(forKey: "glide.tts.rate") as? Float ?? AVSpeechUtteranceDefaultSpeechRate
        self.voiceIdentifier = defaults.string(forKey: "glide.tts.voice")
        super.init()
        synthesizer.delegate = self
    }

    public func speak(_ text: String) {
        guard enabled, !text.isEmpty else { return }

        // Stop any current speech before starting a new one
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = rate
        utterance.volume = 1.0
        utterance.pitchMultiplier = 1.0

        if let voiceIdentifier, let voice = AVSpeechSynthesisVoice(identifier: voiceIdentifier) {
            utterance.voice = voice
        } else {
            // Use the default system voice (free, built-in)
            utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        }

        synthesizer.speak(utterance)
    }

    public func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    public var availableVoices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
    }

    // MARK: - AVSpeechSynthesizerDelegate

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        isSpeaking = true
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        isSpeaking = false
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        isSpeaking = false
    }
}
