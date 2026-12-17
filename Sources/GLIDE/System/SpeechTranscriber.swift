import Foundation
import AVFoundation
import Speech

/// Wispr-style block listener.
/// The microphone stays open for one continuous phrase. Nothing is sent to an API
/// until silence (or an explicit stop) closes the block.
public final class SpeechTranscriber: NSObject, @unchecked Sendable {
    public static let shared = SpeechTranscriber()

    public var onLiveTranscript: (@Sendable (String) -> Void)?
    public var onLevelUpdate: (@Sendable (Float) -> Void)?
    public var onBlockFinalized: (@Sendable (String) -> Void)?

    private var audioEngine = AVAudioEngine()
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale.current)
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private var isRecording = false
    private var tapInstalled = false
    private var didFinalize = false
    private var accumulatedText = ""
    private var lastTranscriptChange = Date()
    private var lastLoudTime = Date()
    private var silenceTimer: Timer?
    private let lock = NSLock()

    /// Pause this long after speech and loud audio both stop before the block is closed.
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
        lastLoudTime = Date()

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            lock.unlock()
            throw SpeechTranscriberError.recognizerUnavailable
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
            throw SpeechTranscriberError.microphoneUnavailable
        }

        tapInstalled = true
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
            if level > 0.08 {
                self?.lock.lock()
                self?.lastLoudTime = Date()
                self?.lock.unlock()
            }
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

    /// Stops the mic and returns the phrase if this caller is the one closing the block.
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
        onLiveTranscript?(transcription)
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

        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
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

    private func startSilenceWatcher() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            let recording = self.isRecording
            let text = self.accumulatedText
            let sinceWords = Date().timeIntervalSince(self.lastTranscriptChange)
            let sinceLoud = Date().timeIntervalSince(self.lastLoudTime)
            self.lock.unlock()
            guard recording, !text.isEmpty else { return }
            if sinceWords >= self.silenceThreshold && sinceLoud >= self.silenceThreshold {
                self.finalizeBlock()
            }
        }
    }
}

public enum SpeechTranscriberError: LocalizedError {
    case recognizerUnavailable
    case microphoneUnavailable

    public var errorDescription: String? {
        switch self {
        case .recognizerUnavailable:
            return "On-device speech recognition is unavailable. Check Settings → Privacy & Security → Speech Recognition."
        case .microphoneUnavailable:
            return "The microphone input is unavailable."
        }
    }
}
