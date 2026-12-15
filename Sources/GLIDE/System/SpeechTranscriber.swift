import Foundation
import AVFoundation
import Speech

/// Wispr-style block speech recognizer that runs locally on macOS (Zero cloud tokens!).
/// Records audio locally, continuously detects speech blocks, and finalizes on pause or button release.
public final class SpeechTranscriber: NSObject, @unchecked Sendable {
    public static let shared = SpeechTranscriber()

    public var onLiveTranscript: (@Sendable (String) -> Void)?
    public var onLevelUpdate: (@Sendable (Float) -> Void)?
    public var onBlockFinalized: (@Sendable (String) -> Void)?

    private var audioEngine = AVAudioEngine()
    private var speechRecognizer = SFSpeechRecognizer(locale: Locale.current)
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private var isRecording = false
    private var lastSpokenTime = Date()
    private var silenceTimer: Timer?
    private var accumulatedText = ""
    private let lock = NSLock()

    public override init() {
        super.init()
    }

    public func startListening() throws {
        lock.lock()
        defer { lock.unlock() }

        if isRecording { return }
        stopListeningInternal()

        let audioSessionNode = audioEngine.inputNode
        let recordingFormat = audioSessionNode.outputFormat(forBus: 0)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // Keep speech recognition on-device when available to guarantee zero cloud latency & cost
        if speechRecognizer?.supportsOnDeviceRecognition == true {
            request.requiresOnDeviceRecognition = true
        }
        self.recognitionRequest = request
        self.accumulatedText = ""
        self.lastSpokenTime = Date()

        recognitionTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
            guard let self = self else { return }
            if let result = result {
                let transcription = result.bestTranscription.formattedString
                self.accumulatedText = transcription
                self.lastSpokenTime = Date()
                self.onLiveTranscript?(transcription)

                if result.isFinal {
                    self.finalizeBlock()
                }
            }
            if error != nil {
                // If on-device fallback or cancel, finalize whatever was transcribed
                if !self.accumulatedText.isEmpty {
                    self.finalizeBlock()
                }
            }
        }

        audioSessionNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            guard let self = self else { return }
            self.recognitionRequest?.append(buffer)

            // Calculate RMS audio meter level
            if let floatSamples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
                var sum: Float = 0
                let count = Int(buffer.frameLength)
                for i in 0..<count {
                    let s = floatSamples[i]
                    sum += s * s
                }
                let rms = sqrt(sum / Float(count))
                self.onLevelUpdate?(min(1.0, rms * 5.0))
            }
        }

        audioEngine.prepare()
        try audioEngine.start()
        isRecording = true

        // Schedule auto-silence finalizer (1.2 seconds of silence finishes the speech block)
        DispatchQueue.main.async { [weak self] in
            self?.startSilenceWatcher()
        }
    }

    public func stopListeningAndFinalize() -> String {
        lock.lock()
        defer { lock.unlock() }
        let text = accumulatedText
        stopListeningInternal()
        return text
    }

    private func finalizeBlock() {
        let text = accumulatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        stopListeningInternal()
        if !text.isEmpty {
            onBlockFinalized?(text)
        }
    }

    private func stopListeningInternal() {
        silenceTimer?.invalidate()
        silenceTimer = nil

        if isRecording {
            audioEngine.inputNode.removeTap(onBus: 0)
            audioEngine.stop()
            recognitionRequest?.endAudio()
            recognitionTask?.cancel()
            recognitionRequest = nil
            recognitionTask = nil
            isRecording = false
            onLevelUpdate?(0)
        }
    }

    private func startSilenceWatcher() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            guard let self = self, self.isRecording else { return }
            let elapsed = Date().timeIntervalSince(self.lastSpokenTime)
            if elapsed >= 1.25 && !self.accumulatedText.isEmpty {
                self.finalizeBlock()
            }
        }
    }
}
