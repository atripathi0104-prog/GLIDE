import SwiftUI

/// Holds mutable onboarding state so the view can use @ObservedObject instead of @State macros.
@MainActor
private final class OnboardingState: ObservableObject {
    @Published var step: Int = 0
    @Published var providerSelected: ProviderKind = .gemini
    @Published var dictationSelected: DictationType = .personal
    @Published var apiKeyInput: String = ""
    @Published var isDownloadingWhisper = false
    @Published var whisperReady = false
    @Published var showingOllamaHelp = false

    let totalSteps = 6
}

/// First-run onboarding: welcome, provider choice, dictation type, permissions, API key.
public struct OnboardingView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var permissions = PermissionManager.shared
    @ObservedObject private var state = OnboardingState()

    public init() {}

    private let totalSteps = 6

    public var body: some View {
        VStack(spacing: 0) {
            switch state.step {
            case 0:
                welcomeStep
            case 1:
                providerStep
            case 2:
                dictationStep
            case 3:
                whisperDownloadStep
            case 4:
                permissionsStep
            case 5:
                apiKeyStep
            default:
                EmptyView()
            }
        }
        .frame(width: 720, height: 560)
        .background(Color.glideBackground)
        .onAppear {
            state.providerSelected = settings.selectedProvider
            state.dictationSelected = settings.dictationType
        }
        .onChange(of: settings.hasCompletedOnboarding) { _, completed in
            if completed {
                NSApp.keyWindow?.close()
            }
        }
    }

    // MARK: - Step 0: Welcome

    private var welcomeStep: some View {
        VStack(spacing: 32) {
            Spacer()

            ZStack {
                Circle()
                    .stroke(Color.glideAccent.opacity(0.25), lineWidth: 2)
                    .frame(width: 120, height: 120)
                Circle()
                    .fill(Color.glideAccent)
                    .frame(width: 16, height: 16)
                    .offset(x: -44, y: -44)
                    .animation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true), value: state.step)
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 0))
                    path.addCurve(
                        to: CGPoint(x: 60, y: -60),
                        control1: CGPoint(x: 20, y: -20),
                        control2: CGPoint(x: 40, y: -40)
                    )
                }
                .stroke(Color.glideAccent.opacity(0.5), lineWidth: 2)
                .offset(x: 30, y: -30)
                .animation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true), value: state.step)
            }

            VStack(spacing: 12) {
                Text("Welcome to Glide")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.glideText)

                Text("Thanks for downloading. Glide is your macOS AI co-pilot — see your screen, run terminal commands, and control apps by voice.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.glideTextMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            Spacer()

            HStack(spacing: 12) {
                Button("Skip setup") {
                    completeOnboarding()
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.glideTextMuted)

                Spacer()

                Button("Next") {
                    state.step = 1
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.glideAccent)
            }
        }
        .padding(40)
    }

    // MARK: - Step 1: Provider

    private var providerStep: some View {
        VStack(spacing: 32) {
            Spacer()

            VStack(alignment: .leading, spacing: 12) {
                Text("Choose your AI provider")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.glideText)

                Text("GLIDE works with Google Gemini, OpenAI, Anthropic Claude, or a local OpenAI-compatible endpoint such as Ollama.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.glideTextMuted)
                    .frame(maxWidth: 460, alignment: .leading)
            }

            VStack(spacing: 10) {
                ForEach(ProviderKind.allCases, id: \.self) { provider in
                    Button {
                        state.providerSelected = provider
                        settings.selectedProvider = provider
                    } label: {
                        HStack {
                            Text(provider.rawValue)
                                .font(.system(size: 14))
                                .foregroundStyle(Color.glideText)
                            Spacer()
                            if state.providerSelected == provider {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.glideAccent)
                            }
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(state.providerSelected == provider ? Color.glideAccent.opacity(0.15) : Color.glideSurface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.glideBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 460)

            Spacer()

            HStack(spacing: 12) {
                Button("Back") {
                    state.step = 0
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.glideTextMuted)

                Spacer()

                Button("Next") {
                    state.step = 2
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.glideAccent)
            }
        }
        .padding(40)
    }

    // MARK: - Step 2: Dictation

    private var dictationStep: some View {
        VStack(spacing: 32) {
            Spacer()

            VStack(alignment: .leading, spacing: 12) {
                Text("Choose voice input")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.glideText)

                Text("Personal dictation uses Apple's on-device speech recognition. Whisper runs a local model so no audio leaves your Mac.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.glideTextMuted)
                    .frame(maxWidth: 460, alignment: .leading)
            }

            VStack(spacing: 10) {
                ForEach(DictationType.allCases, id: \.self) { type in
                    Button {
                        state.dictationSelected = type
                        settings.dictationType = type
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(type.rawValue)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Color.glideText)
                                Text(type == .personal ? "Apple Speech, on-device" : "Local Whisper model, private")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.glideTextMuted)
                            }
                            Spacer()
                            if state.dictationSelected == type {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.glideAccent)
                            }
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(state.dictationSelected == type ? Color.glideAccent.opacity(0.15) : Color.glideSurface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.glideBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 460)

            Spacer()

            HStack(spacing: 12) {
                Button("Back") {
                    state.step = 1
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.glideTextMuted)

                Spacer()

                Button("Next") {
                    settings.dictationType = state.dictationSelected
                    if state.dictationSelected == .whisper {
                        state.step = 3
                    } else {
                        state.step = 4
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.glideAccent)
            }
        }
        .padding(40)
    }

    // MARK: - Step 3: Whisper Download

    private var whisperDownloadStep: some View {
        VStack(spacing: 32) {
            Spacer()

            VStack(alignment: .leading, spacing: 12) {
                Text("Prepare Whisper")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.glideText)

                Text("Whisper runs entirely on your Mac. No API key is needed for voice transcription.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.glideTextMuted)
                    .frame(maxWidth: 460, alignment: .leading)
            }

            VStack(spacing: 16) {
                Button {
                    Task {
                        state.isDownloadingWhisper = true
                        try? await whisperTranscriber.prepareWhisperModel()
                        state.whisperReady = true
                        state.isDownloadingWhisper = false
                    }
                } label: {
                    HStack {
                        if state.isDownloadingWhisper {
                            ProgressView()
                                .controlSize(.small)
                                .foregroundStyle(Color.white)
                        } else {
                            Image(systemName: "arrow.down.circle.fill")
                        }
                        Text(state.whisperReady ? "Whisper ready" : "Prepare Whisper model")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                        .fill(state.whisperReady ? Color.green : Color.glideAccent)
                    )
                }
                .buttonStyle(.plain)
                .disabled(state.whisperReady)

                if state.whisperReady {
                    Text("Whisper is ready to use locally on this Mac.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.green)
                }
            }
            .frame(maxWidth: 460)

            Spacer()

            HStack(spacing: 12) {
                Button("Back") {
                    state.step = 2
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.glideTextMuted)

                Spacer()

                Button(state.whisperReady ? "Continue" : "Prepare Whisper") {
                    state.step = 4
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.glideAccent)
                .disabled(!state.whisperReady && !state.isDownloadingWhisper)
            }
        }
        .padding(40)
    }

    // MARK: - Step 4: Permissions

    private var permissionsStep: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(alignment: .leading, spacing: 12) {
                Text("System permissions")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.glideText)

                Text("GLIDE needs these permissions to see your screen, hear your voice, and control apps.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.glideTextMuted)
                    .frame(maxWidth: 460, alignment: .leading)
            }

            VStack(spacing: 12) {
                permissionRow(
                    icon: "display",
                    title: "Screen Recording",
                    detail: "Lets Glide see your screen for visual guidance",
                    granted: permissions.hasScreenRecording,
                    action: { permissions.requestScreenRecording() }
                )
                permissionRow(
                    icon: "mic",
                    title: "Microphone",
                    detail: "Lets Glide hear your voice commands",
                    granted: permissions.hasMicrophone,
                    action: { Task { await permissions.requestMicrophone() } }
                )
                permissionRow(
                    icon: "keyboard",
                    title: "Accessibility",
                    detail: "Lets Glide click, type, and control apps",
                    granted: permissions.hasAccessibility,
                    action: { permissions.requestAccessibility() }
                )
                permissionRow(
                    icon: "lock.shield",
                    title: "Automation",
                    detail: "Lets Glide control Mail, Calendar, Finder",
                    granted: permissions.hasAutomationAccess,
                    action: { Task { await permissions.requestAutomation() } }
                )
            }
            .frame(maxWidth: 460)

            Spacer()

            HStack(spacing: 12) {
                Button("Back") {
                    state.step = state.dictationSelected == .whisper ? 3 : 2
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.glideTextMuted)

                Spacer()

                Button("Next") {
                    state.step = 5
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.glideAccent)
            }
        }
        .padding(40)
    }

    private func permissionRow(
        icon: String,
        title: String,
        detail: String,
        granted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(granted ? Color.green : Color.glideTextMuted)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.glideText)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.glideTextMuted)
            }

            Spacer()

            if granted {
                Text("Granted")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.green)
            } else {
                Button("Allow", action: action)
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color.glideAccent)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.glideSurface)
        )
    }

    // MARK: - Step 5: API Key

    private var apiKeyStep: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(alignment: .leading, spacing: 12) {
                Text("API key")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.glideText)

                Text("Enter your \(state.providerSelected.rawValue) API key. It is stored only in your Mac's Keychain — never uploaded.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.glideTextMuted)
                    .frame(maxWidth: 460, alignment: .leading)

                if state.providerSelected == .openAICompatible {
                    Text("For Ollama, leave the key blank and set the base URL in Settings later.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.glideTextMuted)
                }
            }

            SecureField("Paste \(state.providerSelected.rawValue) API key", text: $state.apiKeyInput)
                .font(.system(size: 13))
                .padding(12)
                .background(Color.glideSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.glideBorder, lineWidth: 1)
                )
                .frame(maxWidth: 460)

            Link("Get an API key →", destination: URL(string: settings.apiKeyLink)!)
                .font(.system(size: 12))
                .foregroundStyle(Color.glideAccent)

            if state.providerSelected == .openAICompatible {
                Button("Set up Ollama locally") {
                    state.showingOllamaHelp = true
                }
                .buttonStyle(.borderless)
                .font(.system(size: 12))
                .foregroundStyle(Color.glideTextMuted)
            }

            Spacer()

            HStack(spacing: 12) {
                Button("Back") {
                    state.step = 4
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.glideTextMuted)

                Spacer()

                Button("Finish setup") {
                    if !state.apiKeyInput.isEmpty || state.providerSelected == .openAICompatible {
                        settings.updateAPIKey(state.apiKeyInput, for: state.providerSelected)
                        completeOnboarding()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.glideAccent)
                .disabled(state.apiKeyInput.isEmpty && state.providerSelected != .openAICompatible)
            }
        }
        .padding(40)
        .sheet(isPresented: $state.showingOllamaHelp) {
            OllamaHelpView()
        }
    }

    private func completeOnboarding() {
        settings.hasCompletedOnboarding = true
        AppState.shared.showOnboarding = false
        NSApp.keyWindow?.close()
    }

    private var whisperTranscriber: WhisperTranscriber {
        WhisperTranscriber.shared
    }
}

/// Ollama setup instructions sheet.
private struct OllamaHelpView: View {
    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Run Ollama locally")
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.glideText)

            Text("1. Install Ollama from https://ollama.com")
                .font(.system(size: 13))
                .foregroundStyle(Color.glideTextMuted)
            Text("2. Run a fast vision-capable model in Terminal:")
                .font(.system(size: 13))
                .foregroundStyle(Color.glideTextMuted)
            Text("ollama run gemma3:4b")
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Color.glideAccent)
            Text("3. In GLIDE Settings, choose Custom / Local and set base URL to http://localhost:11434/v1")
                .font(.system(size: 13))
                .foregroundStyle(Color.glideTextMuted)
            Text("Gemma3 4B is fast, lightweight, and good at reading screenshots.")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.glideText)
        }
        .padding(24)
        .frame(width: 420, height: 320)
        .background(Color.glideBackground)
    }
}
