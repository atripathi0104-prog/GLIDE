import Foundation
import AppKit
import SwiftUI

public struct PendingConfirmation: Identifiable, Sendable {
    public let id = UUID()
    public let action: ComputerAction
    public let title: String
    public let detail: String
}

@MainActor
public final class GlideController: ObservableObject {
    public static let shared = GlideController()

    @Published public var isHUDVisible: Bool = false
    @Published public var isLiveConnected: Bool = false
    @Published public var isRunningTask: Bool = false
    @Published public var micLevel: Float = 0
    @Published public var promptText: String = ""
    @Published public var logs: [LogEntry] = []
    @Published public var pendingConfirmation: PendingConfirmation?

    public let settings = AppSettings.shared
    public let permissions = PermissionManager.shared
    public let overlayState = OverlayState()

    private let capturer = ScreenCapturer()
    private let executor = InputExecutor()
    private let safetyMonitor = SafetyMonitor()
    private let audioEngine = AudioEngine()
    private let speechTranscriber = SpeechTranscriber.shared
    private let whisperTranscriber = WhisperTranscriber.shared
    private let speechSynthesizer = SpeechSynthesizer.shared
    private let intentCompressor = LocalIntentCompressor.shared
    private let liveClient = GeminiLiveClient()
    private lazy var overlayController = OverlayWindowController(overlayState: overlayState)

    private var hudWindow: NSPanel?
    private var settingsWindow: NSWindow?
    private var hotKey: GlobalHotKey?

    private var frameStreamTask: Task<Void, Never>?
    private var stepLoopTask: Task<Void, Never>?
    private var confirmationContinuation: CheckedContinuation<Bool, Never>?
    private var isVoiceSessionPersistent: Bool = false
    private var lastDisplayBounds: CGRect = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

    private init() {
        setupSafetyMonitor()
        setupAudioCallbacks()
        setupSpeechCallbacks()
        setupLiveCallbacks()
        setupHotKey()
    }

    // MARK: - Window & Hotkey Management

    public func toggleHUD() {
        if isHUDVisible {
            hideHUD()
        } else {
            showHUD()
        }
    }

    public func showHUD() {
        permissions.refresh()
        if hudWindow == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 660, height: 470),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.minSize = NSSize(width: 540, height: 360)
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.level = .floating
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(rootView: HUDView(controller: self))
            hudWindow = panel
        }

        if let panel = hudWindow, !isHUDVisible {
            if let screen = NSScreen.main {
                let frame = screen.visibleFrame
                let x = frame.midX - panel.frame.width / 2
                let y = frame.minY + 72
                panel.setFrameOrigin(NSPoint(x: x, y: y))
            }
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            isHUDVisible = true
        }
    }

    public func hideHUD() {
        hudWindow?.orderOut(nil)
        isHUDVisible = false
    }

    public func openSettings() {
        permissions.refresh()
        if settingsWindow == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 600, height: 540),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            win.title = "GLIDE Settings"
            win.center()
            win.isReleasedWhenClosed = false
            win.contentView = NSHostingView(rootView: SettingsView(controller: self))
            settingsWindow = win
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func clearConversation() {
        logs.removeAll()
        overlayState.clear()
    }

    // MARK: - Confirmation Flow

    public func resolveConfirmation(allowed: Bool) {
        pendingConfirmation = nil
        confirmationContinuation?.resume(returning: allowed)
        confirmationContinuation = nil
    }

    private func requestConfirmation(for action: ComputerAction) async -> Bool {
        let detail: String
        switch action {
        case let .runShell(cmd, wd):
            detail = wd.map { "[\($0)] \(cmd)" } ?? cmd
        case let .sendMail(to, subject, _, _):
            detail = "Send immediately to \(to) — \"\(subject)\""
        case let .runAppleScript(script):
            detail = script
        default:
            detail = action.humanSummary
        }

        showHUD()
        return await withCheckedContinuation { continuation in
            self.confirmationContinuation = continuation
            self.pendingConfirmation = PendingConfirmation(
                action: action,
                title: "Confirm \(action.humanSummary)",
                detail: detail
            )
        }
    }

    // MARK: - Wispr-Style Voice Dictation & Execution (Zero Idle Cloud Tokens)

    public func toggleLiveSession() {
        if overlayState.isListening {
            // User explicitly stopping voice — end the persistent session.
            isVoiceSessionPersistent = false
            stopListeningVoice()
        } else {
            startListeningVoice()
        }
    }

    public func startListeningVoice() {
        permissions.refresh()
        stepLoopTask?.cancel()
        isRunningTask = false
        Task {
            if !permissions.hasMicrophone {
                await permissions.requestMicrophone()
                permissions.refresh()
                guard permissions.hasMicrophone else {
                    appendLog(.error, "Microphone permission is required for voice commands.")
                    return
                }
            }
            let speechGranted = await permissions.requestSpeechRecognition()
            guard speechGranted else {
                appendLog(.error, "Speech Recognition permission is required. Audio stays on this Mac and is not sent to the API while you talk.")
                permissions.openPrivacyPane("Privacy_SpeechRecognition")
                return
            }

            do {
                isVoiceSessionPersistent = true
                overlayController.show(on: NSScreen.main)
                overlayState.isIslandActive = true
                overlayState.isListening = true
                overlayState.isProcessing = false
                overlayState.islandText = nil

                if settings.dictationType == .whisper {
                    try whisperTranscriber.startListening()
                } else {
                    try speechTranscriber.startListening()
                }
                isLiveConnected = true
            } catch {
                isVoiceSessionPersistent = false
                overlayState.clear()
                overlayController.hide()
                isLiveConnected = false
                appendLog(.error, "Failed to start microphone: \(error.localizedDescription)")
            }
        }
    }

    public func stopListeningVoice() {
        // Keep the voice session persistent so it auto-resumes after each task.
        // Only stopAll() or an explicit user toggle should end continuous listening.
        let transcript: String
        if settings.dictationType == .whisper {
            transcript = whisperTranscriber.stopListeningAndFinalize()
        } else {
            transcript = speechTranscriber.stopListeningAndFinalize()
        }
        overlayState.isListening = false
        isLiveConnected = false

        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            // No speech detected — keep the island alive and resume listening.
            if isVoiceSessionPersistent {
                overlayState.isIslandActive = true
                overlayState.isListening = true
                overlayState.islandText = nil
                isLiveConnected = true
                if settings.dictationType == .whisper {
                    try? whisperTranscriber.startListening()
                } else {
                    try? speechTranscriber.startListening()
                }
            } else {
                overlayState.clear()
                overlayController.hide()
            }
            return
        }

        processVoiceSpeechBlock(rawTranscript: trimmed)
    }

    private func processVoiceSpeechBlock(rawTranscript: String) {
        let trimmed = rawTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            overlayState.clear()
            overlayController.hide()
            return
        }

        let compressed = intentCompressor.compress(rawTranscript: trimmed, mode: settings.mode)

        overlayState.isProcessing = true
        overlayState.isListening = false
        overlayState.islandText = nil
        appendLog(.user, compressed.originalText)

        if compressed.estimatedTokensSaved > 0 {
            appendLog(.system, "Local compressor shortened the phrase by ~\(compressed.estimatedTokensSaved) tokens.", iconName: "leaf.fill")
        }
        if !compressed.needsScreenVision {
            appendLog(.system, "No screenshot sent. This request does not need screen vision.", iconName: "eye.slash")
        }

        runTextAgentLoop(prompt: compressed.optimizedPrompt, needsScreenVision: compressed.needsScreenVision)
    }

    private func setupSpeechCallbacks() {
        speechTranscriber.onLiveTranscript = nil

        speechTranscriber.onLevelUpdate = { [weak self] level in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.overlayState.micLevel = level
                self.micLevel = level
            }
        }

        speechTranscriber.onBlockFinalized = { [weak self] finalTranscript in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.settings.dictationType != .whisper else { return }
                self.overlayState.isListening = false
                self.isLiveConnected = false
                self.processVoiceSpeechBlock(rawTranscript: finalTranscript)
            }
        }

        whisperTranscriber.onLevelUpdate = { [weak self] level in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.overlayState.micLevel = level
                self.micLevel = level
            }
        }

        whisperTranscriber.onBlockFinalized = { [weak self] finalTranscript in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.settings.dictationType == .whisper else { return }
                self.overlayState.isListening = false
                self.isLiveConnected = false
                self.processVoiceSpeechBlock(rawTranscript: finalTranscript)
            }
        }
    }

    // MARK: - Text Command Execution

    public func runQuickPrompt(_ prompt: String) {
        promptText = prompt
        submitPrompt()
    }

    public func submitPrompt() {
        let prompt = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        promptText = ""
        appendLog(.user, prompt)

        if overlayState.isListening {
            if settings.dictationType == .whisper {
                _ = whisperTranscriber.stopListeningAndFinalize()
            } else {
                _ = speechTranscriber.stopListeningAndFinalize()
            }
            isLiveConnected = false
            overlayState.isListening = false
        }

        let compressed = intentCompressor.compress(rawTranscript: prompt, mode: settings.mode)
        runTextAgentLoop(prompt: compressed.optimizedPrompt, needsScreenVision: compressed.needsScreenVision)
    }

    private func runTextAgentLoop(prompt: String, needsScreenVision: Bool = false) {
        permissions.refresh()
        guard !settings.activeAPIKey.isEmpty || settings.selectedProvider == .openAICompatible else {
            appendLog(.error, "Add your \(settings.selectedProvider.rawValue) API key in Settings first.")
            overlayState.clear()
            overlayController.hide()
            openSettings()
            return
        }

        stepLoopTask?.cancel()
        isRunningTask = true
        safetyMonitor.pauseOnMouseMove = settings.pauseOnPhysicalMouseMove
        safetyMonitor.isPilotActive = false
        overlayController.show(on: NSScreen.main)
        overlayState.isIslandActive = true
        overlayState.isProcessing = true

        stepLoopTask = Task { [weak self] in
            guard let self else { return }
            defer {
                Task { @MainActor in
                    self.isRunningTask = false
                    self.safetyMonitor.isPilotActive = false
                    self.overlayState.isProcessing = false
                    if self.isVoiceSessionPersistent {
                        // Keep voice mode alive after task finishes! Automatically resume listening
                        self.overlayState.isIslandActive = true
                        self.overlayState.isListening = true
                        self.overlayState.islandText = nil
                        self.isLiveConnected = true
                        try? self.speechTranscriber.startListening()
                    } else if !self.overlayState.isListening {
                        self.overlayState.clear()
                        self.overlayController.hide()
                    }
                }
            }

            var history: [String] = []
            var captureAgainAfterGUI = false
            let maxSteps = (settings.mode == .pilot) ? 8 : 3

            for step in 1...maxSteps {
                if Task.isCancelled { break }

                do {
                    var frameJPEG: Data?
                    var axSummary = ""
                    let shouldCapture = needsScreenVision && (step == 1 || captureAgainAfterGUI)
                    captureAgainAfterGUI = false

                    if shouldCapture, let frame = try? await capturer.captureFrame() {
                        lastDisplayBounds = frame.displayBounds
                        frameJPEG = frame.jpegData
                        if settings.showAccessibilityContext {
                            let snapshot = AccessibilityInspector.snapshot(displayBounds: frame.displayBounds)
                            axSummary = snapshot.count > 1800 ? String(snapshot.prefix(1800)) + "…" : snapshot
                        }
                    }

                    let response = try await VisionStepClient.runStep(
                        provider: settings.selectedProvider,
                        apiKey: settings.activeAPIKey,
                        model: settings.activeTextModel,
                        customBaseURL: settings.customBaseURL,
                        mode: settings.mode,
                        allowShell: settings.allowShellExecution,
                        userPrompt: prompt,
                        historyText: history,
                        frameJPEG: frameJPEG,
                        accessibilitySummary: axSummary
                    )

                    if Task.isCancelled { break }

                    if let text = response.text, !text.isEmpty {
                        appendLog(.assistant, text)
                        history.append("Step \(step) Assistant Response:\n\(text)")
                    }

                    if response.actions.isEmpty {
                        break
                    }

                    var finished = false
                    for action in response.actions {
                        if Task.isCancelled { break }
                        let result = try await executeSingleAction(action, displayBounds: lastDisplayBounds)
                        if action.usesPhysicalPointer || action.humanSummary.lowercased().contains("click") {
                            captureAgainAfterGUI = needsScreenVision
                        }
                        let clipped = result.count > 700 ? String(result.prefix(700)) + "…" : result
                        history.append("Step \(step) [\(action.humanSummary)]: \(clipped)")
                        if case .complete = action {
                            finished = true
                        }
                    }

                    if finished {
                        break
                    }

                    try await Task.sleep(nanoseconds: 250_000_000)
                } catch is CancellationError {
                    break
                } catch {
                    appendLog(.error, error.localizedDescription)
                    break
                }
            }
        }
    }

    public func stopAll(reason: String? = nil) {
        isVoiceSessionPersistent = false
        if pendingConfirmation != nil {
            resolveConfirmation(allowed: false)
        }
        stepLoopTask?.cancel()
        stepLoopTask = nil
        frameStreamTask?.cancel()
        frameStreamTask = nil

        liveClient.disconnect()
        _ = speechTranscriber.stopListeningAndFinalize()
        audioEngine.stopCapture()
        audioEngine.stopPlayback()

        isLiveConnected = false
        isRunningTask = false
        safetyMonitor.isPilotActive = false
        overlayState.clear()
        overlayController.hide()

        if let reason {
            appendLog(.system, reason)
        }
    }

    // MARK: - Action Execution

    private func executeSingleAction(_ action: ComputerAction, displayBounds: CGRect) async throws -> String {
        if action.isMutatingInput && settings.mode == .guide {
            let msg = "Blocked in Guide mode (switch to Pilot mode to modify files, run commands, or control UI)."
            appendLog(.system, msg, iconName: "shield.lefthalf.filled")
            return msg
        }

        if case .runShell = action, !settings.allowShellExecution {
            let msg = "Shell execution is disabled in Settings → Capabilities & Safety."
            appendLog(.system, msg, iconName: "shield.slash")
            return msg
        }

        if action.requiresConfirmation && settings.confirmSensitiveActions && !settings.skipConfirmations {
            let allowed = await requestConfirmation(for: action)
            if !allowed {
                let msg = "Denied by user: \(action.humanSummary)"
                appendLog(.system, msg, iconName: "hand.raised.fill")
                return msg
            }
        }

        switch action {
        case let .annotate(annotation):
            overlayController.show(on: NSScreen.main)
            overlayState.add(annotation)
            appendLog(.action, action.humanSummary, iconName: action.iconName)
            return "Displayed overlay annotation."

        case .clearAnnotations:
            overlayState.clear()
            appendLog(.action, action.humanSummary, iconName: action.iconName)
            return "Cleared annotations."

        case let .complete(summary):
            overlayState.islandText = summary
            appendLog(.assistant, summary, iconName: action.iconName)
            return summary

        case let .readFile(path, maxLines):
            let out = SystemTools.readFile(path: path, maxLines: maxLines)
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case let .writeFile(path, content, append):
            let out = SystemTools.writeFile(path: path, content: content, append: append)
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case let .listDirectory(path):
            let out = SystemTools.listDirectory(path: path)
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case let .findFiles(query, directory):
            let out = await SystemTools.findFiles(query: query, directory: directory)
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case let .openPath(target):
            let out = SystemTools.openPath(target: target)
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case let .runShell(command, wd):
            let out = await SystemTools.runShell(command: command, workingDirectory: wd)
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case let .listCalendarEvents(daysAhead):
            let out = await SystemTools.listCalendarEvents(daysAhead: daysAhead)
            permissions.refresh()
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case let .createCalendarEvent(title, startISO, endISO, notes):
            let out = await SystemTools.createCalendarEvent(title: title, startISO: startISO, endISO: endISO, notes: notes)
            permissions.refresh()
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case let .checkMail(limit, unreadOnly):
            let out = await SystemTools.checkMail(limit: limit, unreadOnly: unreadOnly)
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case let .sendMail(to, subject, body, sendImmediately):
            let out = await SystemTools.sendMail(to: to, subject: subject, body: body, sendImmediately: sendImmediately)
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case let .runAppleScript(script):
            let out = await SystemTools.runAppleScript(script: script)
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case .getClipboard:
            let out = SystemTools.getClipboard()
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        case let .setClipboard(text):
            let out = SystemTools.setClipboard(text: text)
            appendLog(.action, action.humanSummary, detail: out, iconName: action.iconName)
            return out

        default:
            if action.usesPhysicalPointer {
                safetyMonitor.isPilotActive = true
            }
            if case let .click(x, y, _, _) = action {
                overlayState.add(OverlayAnnotation(kind: .cursorPulse, x: x, y: y, duration: 1.5))
            }
            appendLog(.action, action.humanSummary, iconName: action.iconName)
            try await executor.execute(action, displayBounds: displayBounds)
            if action.usesPhysicalPointer && !isLiveConnected {
                safetyMonitor.isPilotActive = false
            }
            return "OK"
        }
    }

    // MARK: - Internal Callbacks

    private func setupHotKey() {
        let hk = GlobalHotKey { [weak self] in
            self?.toggleLiveSession()
        }
        hk.registerControlSpace()
        self.hotKey = hk
    }

    private func setupSafetyMonitor() {
        safetyMonitor.onEmergencyStop = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isLiveConnected || self.isRunningTask || !self.overlayState.annotations.isEmpty || self.pendingConfirmation != nil {
                    self.stopAll(reason: "Emergency stop (Esc ×2).")
                }
            }
        }
        safetyMonitor.onPhysicalMouseOverride = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isRunningTask && self.safetyMonitor.isPilotActive {
                    self.stepLoopTask?.cancel()
                    self.isRunningTask = false
                    self.safetyMonitor.isPilotActive = false
                    self.appendLog(.system, "Paused: physical mouse movement detected.")
                }
            }
        }
        safetyMonitor.start()
    }

    private func setupAudioCallbacks() {
        audioEngine.onMicPCM16k = nil
        audioEngine.onInputLevel = { [weak self] level in
            Task { @MainActor [weak self] in
                self?.micLevel = level
            }
        }
    }

    private func setupLiveCallbacks() {
        liveClient.onSetupComplete = {}
        liveClient.onAudioOutput24k = { [weak self] pcm in
            self?.audioEngine.enqueuePlaybackPCM24k(pcm)
        }
        liveClient.onInterrupted = { [weak self] in
            self?.audioEngine.stopPlayback()
        }
        liveClient.onInputTranscript = { [weak self] text in
            Task { @MainActor [weak self] in
                self?.appendLog(.user, text)
            }
        }
        liveClient.onOutputTranscript = { [weak self] text in
            Task { @MainActor [weak self] in
                self?.appendLog(.assistant, text)
            }
        }
        liveClient.onError = { [weak self] err in
            Task { @MainActor [weak self] in
                self?.appendLog(.error, err)
            }
        }
        liveClient.onDisconnect = { [weak self] in
            Task { @MainActor [weak self] in
                if self?.isLiveConnected == true {
                    self?.stopAll(reason: "Live connection closed.")
                }
            }
        }
        liveClient.onToolCalls = { [weak self] calls in
            Task { @MainActor [weak self] in
                guard let self else { return }
                var responses: [(id: String, name: String, result: String)] = []
                for call in calls {
                    let argsData = call.argsJSON.data(using: .utf8) ?? Data("{}".utf8)
                    let args = (try? JSONSerialization.jsonObject(with: argsData) as? [String: Any]) ?? [:]
                    if let action = ToolSchema.parseAction(name: call.name, args: args) {
                        do {
                            let res = try await self.executeSingleAction(action, displayBounds: self.lastDisplayBounds)
                            responses.append((call.id, call.name, res))
                        } catch {
                            responses.append((call.id, call.name, "Error: \(error.localizedDescription)"))
                        }
                    } else {
                        responses.append((call.id, call.name, "Unknown tool or invalid arguments."))
                    }
                }
                self.liveClient.sendToolResponses(responses)
            }
        }
    }

    public func appendLog(_ role: LogEntry.Role, _ text: String, detail: String? = nil, iconName: String? = nil) {
        logs.append(LogEntry(role: role, text: text, detail: detail, iconName: iconName))
        if logs.count > 150 {
            logs.removeFirst(logs.count - 150)
        }

        // Speak assistant responses aloud using the free built-in voice
        if role == .assistant, settings.ttsEnabled {
            speechSynthesizer.speak(text)
        }
    }
}
