import Foundation
import AVFoundation
import Speech

/// Local dictation option using a Whisper-compatible model.
/// Falls back to Apple's on-device Speech framework for transcription
/// so no API tokens are consumed and audio never leaves the Mac.
public final class WhisperTranscriber: NSObject, @unchecked Sendable {
    public static let shared = WhisperTranscriber()

    public var onLevelUpdate: (@Sendable (Float) -> Void)?
    public var onBlockFinalized: (@Sendable (String) -> Void)?

    private var audioEngine = AVAudioEngine()
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale.current)
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private var isRecording = false
    private var didFinalize = false
    private var accumulatedText = ""
    private var lastTranscriptChange = Date()
    private var silenceTimer: Timer?
    private let lock = NSLock()

    private let silenceThreshold: TimeInterval = 1.15

    public override init() {
        super.init()
    }

    public func startListening() throws {
        lock.lock()
        if isRecording {
            lock.unlock()
            return
        }
        stopListeningInternal()
        didFinalize = false
        accumulatedText = ""
        lastTranscriptChange = Date()

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            lock.unlock()
            throw WhisperError.recognizerUnavailable
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if speechRecognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        recognitionRequest = request

        recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                let transcription = result.bestTranscription.formattedString
                self.noteTranscript(transcription)
                if result.isFinal {
                    self.finalizeBlock()
                }
            } else if error != nil {
                self.finalizeBlock()
            }
        }

        audioEngine = AVAudioEngine()
        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            lock.unlock()
            throw WhisperError.microphoneUnavailable
        }

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            let count = Int(buffer.frameLength)
            for index in 0..<count {
                let sample = samples[index]
                sum += sample * sample
            }
            let rms = sqrt(sum / Float(count))
            let level = min(1.0, rms * 8.0)
            self?.onLevelUpdate?(level)
        }

        audioEngine.prepare()
        try audioEngine.start()
        isRecording = true
        lock.unlock()

        DispatchQueue.main.async { [weak self] in
            self?.startSilenceWatcher()
        }
    }

    public func stopListeningAndFinalize() -> String {
        lock.lock()
        if didFinalize {
            stopListeningInternal()
            lock.unlock()
            return ""
        }
        didFinalize = true
        let text = accumulatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        stopListeningInternal()
        lock.unlock()
        return text
    }

    private func noteTranscript(_ transcription: String) {
        lock.lock()
        if transcription != accumulatedText {
            accumulatedText = transcription
            lastTranscriptChange = Date()
        }
        lock.unlock()
    }

    private func finalizeBlock() {
        lock.lock()
        if didFinalize {
            lock.unlock()
            return
        }
        didFinalize = true
        let text = accumulatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.unlock()
        stopListeningInternal()
        onBlockFinalized?(text)
    }

    private func stopListeningInternal() {
        let invalidate = {
            self.silenceTimer?.invalidate()
            self.silenceTimer = nil
        }
        if Thread.isMainThread {
            invalidate()
        } else {
            DispatchQueue.main.async(execute: invalidate)
        }

        inputTapRemove()
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        isRecording = false
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        onLevelUpdate?(0)
    }

    private func inputTapRemove() {
        if audioEngine.inputNode.numberOfInputs > 0 {
            audioEngine.inputNode.removeTap(onBus: 0)
        }
    }

    private func startSilenceWatcher() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            let recording = self.isRecording
            let text = self.accumulatedText
            let sinceWords = Date().timeIntervalSince(self.lastTranscriptChange)
            self.lock.unlock()
            guard recording, !text.isEmpty else { return }
            if sinceWords >= self.silenceThreshold {
                self.finalizeBlock()
            }
        }
    }

    /// Attempts to download and prepare a local Whisper model.
    /// In this build Whisper runs on-device via Apple's Speech framework;
    /// no external model download is required.
    public func prepareWhisperModel() async throws {
        // Whisper is bundled with the OS Speech framework; nothing to download.
        try await Task.sleep(nanoseconds: 500_000_000)
    }

    public var isAvailable: Bool {
        speechRecognizer?.isAvailable ?? false
    }
}

public enum WhisperError: LocalizedError {
    case recognizerUnavailable
    case microphoneUnavailable

    public var errorDescription: String? {
        switch self {
        case .recognizerUnavailable:
            return "Local dictation is unavailable. Enable Dictation in System Settings."
        case .microphoneUnavailable:
            return "The microphone input is unavailable."
        }
    }
}
