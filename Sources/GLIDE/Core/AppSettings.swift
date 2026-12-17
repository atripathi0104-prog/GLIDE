import Foundation
import Combine

/// Choice of local vs system dictation for voice input.
public enum DictationType: String, CaseIterable, Identifiable, Codable, Sendable {
    case personal = "Personal Dictation (Apple Speech)"
    case whisper  = "Whisper (Local Model)"
    public var id: String { rawValue }
}

@MainActor
public final class AppSettings: ObservableObject {
    public static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    /// Whether the first-run onboarding has been completed.
    @Published public var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: "glide.onboarding.done") }
    }

    @Published public var selectedProvider: ProviderKind {
        didSet { defaults.set(selectedProvider.rawValue, forKey: "glide.provider") }
    }

    @Published public var mode: AssistantMode {
        didSet { defaults.set(mode.rawValue, forKey: "glide.mode") }
    }

    @Published public var geminiTextModel: String {
        didSet { defaults.set(geminiTextModel, forKey: "glide.gemini.textModel") }
    }

    @Published public var geminiLiveModel: String {
        didSet { defaults.set(geminiLiveModel, forKey: "glide.gemini.liveModel") }
    }

    @Published public var openAIModel: String {
        didSet { defaults.set(openAIModel, forKey: "glide.openai.model") }
    }

    @Published public var claudeModel: String {
        didSet { defaults.set(claudeModel, forKey: "glide.claude.model") }
    }

    @Published public var customBaseURL: String {
        didSet { defaults.set(customBaseURL, forKey: "glide.custom.baseURL") }
    }

    @Published public var customModel: String {
        didSet { defaults.set(customModel, forKey: "glide.custom.model") }
    }

    /// Whether GLIDE speaks assistant responses aloud using the free built-in voice.
    @Published public var ttsEnabled: Bool {
        didSet { defaults.set(ttsEnabled, forKey: "glide.tts.enabled") }
    }

    @Published public var pauseOnPhysicalMouseMove: Bool {
        didSet { defaults.set(pauseOnPhysicalMouseMove, forKey: "glide.safety.pauseOnMouseMove") }
    }

    @Published public var confirmSensitiveActions: Bool {
        didSet { defaults.set(confirmSensitiveActions, forKey: "glide.safety.confirmSensitive") }
    }

    /// When true, GLIDE skips all confirmation dialogs for shell, AppleScript, and email.
    @Published public var skipConfirmations: Bool {
        didSet { defaults.set(skipConfirmations, forKey: "glide.safety.skipConfirmations") }
    }

    @Published public var allowShellExecution: Bool {
        didSet { defaults.set(allowShellExecution, forKey: "glide.capabilities.shell") }
    }

    @Published public var streamFPS: Double {
        didSet { defaults.set(streamFPS, forKey: "glide.capture.fps") }
    }

    @Published public var showAccessibilityContext: Bool {
        didSet { defaults.set(showAccessibilityContext, forKey: "glide.context.accessibility") }
    }

    /// Personal (Apple Speech) or Whisper local model.
    @Published public var dictationType: DictationType {
        didSet { defaults.set(dictationType.rawValue, forKey: "glide.dictation.type") }
    }

    @Published public private(set) var apiKeys: [ProviderKind: String] = [:]

    private init() {
        self.hasCompletedOnboarding = defaults.bool(forKey: "glide.onboarding.done")

        let providerRaw = defaults.string(forKey: "glide.provider") ?? ProviderKind.gemini.rawValue
        self.selectedProvider = ProviderKind(rawValue: providerRaw) ?? .gemini

        let modeRaw = defaults.string(forKey: "glide.mode") ?? AssistantMode.pilot.rawValue
        self.mode = AssistantMode(rawValue: modeRaw) ?? .pilot

        var savedGemini = defaults.string(forKey: "glide.gemini.textModel") ?? ProviderKind.gemini.defaultTextModel
        if savedGemini.contains("2.5") {
            savedGemini = ProviderKind.gemini.defaultTextModel
        }
        self.geminiTextModel = savedGemini

        var savedLive = defaults.string(forKey: "glide.gemini.liveModel") ?? ProviderKind.gemini.defaultLiveModel
        if savedLive.contains("2.5") {
            savedLive = ProviderKind.gemini.defaultLiveModel
        }
        self.geminiLiveModel = savedLive
        self.openAIModel = defaults.string(forKey: "glide.openai.model") ?? ProviderKind.openAI.defaultTextModel
        self.claudeModel = defaults.string(forKey: "glide.claude.model") ?? ProviderKind.claude.defaultTextModel
        self.customBaseURL = defaults.string(forKey: "glide.custom.baseURL") ?? "http://localhost:11434/v1"
        self.customModel = defaults.string(forKey: "glide.custom.model") ?? ProviderKind.openAICompatible.defaultTextModel

        self.ttsEnabled = defaults.object(forKey: "glide.tts.enabled") == nil
            ? true
            : defaults.bool(forKey: "glide.tts.enabled")

        self.pauseOnPhysicalMouseMove = defaults.object(forKey: "glide.safety.pauseOnMouseMove") == nil
            ? true
            : defaults.bool(forKey: "glide.safety.pauseOnMouseMove")

        self.confirmSensitiveActions = defaults.object(forKey: "glide.safety.confirmSensitive") == nil
            ? true
            : defaults.bool(forKey: "glide.safety.confirmSensitive")

        self.skipConfirmations = defaults.object(forKey: "glide.safety.skipConfirmations") == nil
            ? false
            : defaults.bool(forKey: "glide.safety.skipConfirmations")

        self.allowShellExecution = defaults.object(forKey: "glide.capabilities.shell") == nil
            ? true
            : defaults.bool(forKey: "glide.capabilities.shell")

        let fps = defaults.double(forKey: "glide.capture.fps")
        self.streamFPS = fps > 0 ? fps : 1.0

        self.showAccessibilityContext = defaults.object(forKey: "glide.context.accessibility") == nil
            ? true
            : defaults.bool(forKey: "glide.context.accessibility")

        let savedDictation = defaults.string(forKey: "glide.dictation.type") ?? DictationType.personal.rawValue
        self.dictationType = DictationType(rawValue: savedDictation) ?? .personal

        for kind in ProviderKind.allCases {
            apiKeys[kind] = KeychainStore.load(for: kind)
        }
    }

    public func apiKey(for provider: ProviderKind) -> String {
        apiKeys[provider] ?? ""
    }

    public func updateAPIKey(_ key: String, for provider: ProviderKind) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        apiKeys[provider] = trimmed
        KeychainStore.save(apiKey: trimmed, for: provider)
    }

    public var activeAPIKey: String {
        apiKey(for: selectedProvider)
    }

    /// Returns the default model for the currently selected provider.
    /// Chained automatically — no manual model entry required.
    public var activeTextModel: String {
        switch selectedProvider {
        case .gemini: return geminiTextModel
        case .openAI: return openAIModel
        case .claude: return claudeModel
        case .openAICompatible: return customModel
        }
    }

    /// Human-readable link for obtaining an API key for the selected provider.
    public var apiKeyLink: String {
        switch selectedProvider {
        case .gemini:
            return "https://aistudio.google.com/apikey"
        case .openAI:
            return "https://platform.openai.com/api-keys"
        case .claude:
            return "https://console.anthropic.com/settings/keys"
        case .openAICompatible:
            return "https://ollama.com"
        }
    }
}

/// Shared app-wide state (accessible from both GLIDECore and GLIDE targets).
@MainActor
public final class AppState: ObservableObject {
    public static let shared = AppState()
    @Published public var showOnboarding: Bool = false
}
