import Foundation
import AVFoundation

/// Captures 16 kHz mono Int16 PCM microphone audio and plays 24 kHz mono Int16 PCM output with barge-in stop.
public final class AudioEngine: @unchecked Sendable {
    public var onMicPCM16k: (@Sendable (Data) -> Void)?
    public var onInputLevel: (@Sendable (Float) -> Void)?

    private let captureEngine = AVAudioEngine()
    private let playbackEngine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()

    private var converter: AVAudioConverter?
    private let targetInputFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: 16_000,
        channels: 1,
        interleaved: true
    )!

    private let playbackFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 24_000,
        channels: 1,
        interleaved: false
    )!

    private var isCapturing = false
    private let lock = NSLock()

    public init() {
        setupPlayback()
    }

    deinit {
        stopCapture()
        playbackEngine.stop()
    }

    private func setupPlayback() {
        playbackEngine.attach(playerNode)
        playbackEngine.connect(playerNode, to: playbackEngine.mainMixerNode, format: playbackFormat)
        try? playbackEngine.start()
        playerNode.play()
    }

    public func startCapture() throws {
        lock.lock()
        defer { lock.unlock() }
        if isCapturing { return }

        let inputNode = captureEngine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        converter = AVAudioConverter(from: hwFormat, to: targetInputFormat)

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: hwFormat) { [weak self] buffer, _ in
            guard let self else { return }
            self.processInputBuffer(buffer)
        }

        captureEngine.prepare()
        try captureEngine.start()
        isCapturing = true
    }

    public func stopCapture() {
        lock.lock()
        defer { lock.unlock() }
        if !isCapturing { return }
        captureEngine.inputNode.removeTap(onBus: 0)
        captureEngine.stop()
        converter = nil
        isCapturing = false
        onInputLevel?(0)
    }

    public func enqueuePlaybackPCM24k(_ pcmData: Data) {
        let sampleCount = pcmData.count / MemoryLayout<Int16>.size
        guard sampleCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: playbackFormat, frameCapacity: AVAudioFrameCount(sampleCount)),
              let channelData = buffer.floatChannelData?[0] else {
            return
        }

        buffer.frameLength = AVAudioFrameCount(sampleCount)
        pcmData.withUnsafeBytes { rawBuffer in
            let samples = rawBuffer.bindMemory(to: Int16.self)
            for i in 0..<sampleCount {
                channelData[i] = Float(samples[i]) / Float(Int16.max)
            }
        }

        if !playbackEngine.isRunning {
            try? playbackEngine.start()
        }
        if !playerNode.isPlaying {
            playerNode.play()
        }
        playerNode.scheduleBuffer(buffer)
    }

    public func stopPlayback() {
        playerNode.stop()
        playerNode.play()
    }

    private func processInputBuffer(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }

        // Compute RMS level for visual mic meter
        if let floatSamples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
            var sum: Float = 0
            let count = Int(buffer.frameLength)
            for i in 0..<count {
                let s = floatSamples[i]
                sum += s * s
            }
            let rms = sqrt(sum / Float(count))
            onInputLevel?(min(1.0, rms * 6.0))
        }

        let ratio = targetInputFormat.sampleRate / buffer.format.sampleRate
        let outFrames = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio)) + 16
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetInputFormat, frameCapacity: outFrames) else {
            return
        }

        var error: NSError?
        var inputConsumed = false
        converter.convert(to: outBuffer, error: &error) { _, outStatus in
            if inputConsumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            inputConsumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        guard error == nil,
              outBuffer.frameLength > 0,
              let int16Ptr = outBuffer.int16ChannelData?[0] else {
            return
        }

        let byteCount = Int(outBuffer.frameLength) * MemoryLayout<Int16>.size
        let data = Data(bytes: int16Ptr, count: byteCount)
        onMicPCM16k?(data)
    }
}
