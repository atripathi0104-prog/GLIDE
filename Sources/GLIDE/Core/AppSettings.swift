import Foundation
import Combine

@MainActor
public final class AppSettings: ObservableObject {
    public static let shared = AppSettings()

    private let defaults = UserDefaults.standard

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

    @Published public var pauseOnPhysicalMouseMove: Bool {
        didSet { defaults.set(pauseOnPhysicalMouseMove, forKey: "glide.safety.pauseOnMouseMove") }
    }

    @Published public var confirmSensitiveActions: Bool {
        didSet { defaults.set(confirmSensitiveActions, forKey: "glide.safety.confirmSensitive") }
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

    @Published public private(set) var apiKeys: [ProviderKind: String] = [:]

    private init() {
        let providerRaw = defaults.string(forKey: "glide.provider") ?? ProviderKind.gemini.rawValue
        self.selectedProvider = ProviderKind(rawValue: providerRaw) ?? .gemini

        let modeRaw = defaults.string(forKey: "glide.mode") ?? AssistantMode.pilot.rawValue
        self.mode = AssistantMode(rawValue: modeRaw) ?? .pilot

        self.geminiTextModel = defaults.string(forKey: "glide.gemini.textModel") ?? ProviderKind.gemini.defaultTextModel
        self.geminiLiveModel = defaults.string(forKey: "glide.gemini.liveModel") ?? ProviderKind.gemini.defaultLiveModel
        self.openAIModel = defaults.string(forKey: "glide.openai.model") ?? ProviderKind.openAI.defaultTextModel
        self.claudeModel = defaults.string(forKey: "glide.claude.model") ?? ProviderKind.claude.defaultTextModel
        self.customBaseURL = defaults.string(forKey: "glide.custom.baseURL") ?? "http://localhost:11434/v1"
        self.customModel = defaults.string(forKey: "glide.custom.model") ?? ProviderKind.openAICompatible.defaultTextModel

        self.pauseOnPhysicalMouseMove = defaults.object(forKey: "glide.safety.pauseOnMouseMove") == nil
            ? true
            : defaults.bool(forKey: "glide.safety.pauseOnMouseMove")

        self.confirmSensitiveActions = defaults.object(forKey: "glide.safety.confirmSensitive") == nil
            ? true
            : defaults.bool(forKey: "glide.safety.confirmSensitive")

        self.allowShellExecution = defaults.object(forKey: "glide.capabilities.shell") == nil
            ? true
            : defaults.bool(forKey: "glide.capabilities.shell")

        let fps = defaults.double(forKey: "glide.capture.fps")
        self.streamFPS = fps > 0 ? fps : 1.0

        self.showAccessibilityContext = defaults.object(forKey: "glide.context.accessibility") == nil
            ? true
            : defaults.bool(forKey: "glide.context.accessibility")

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

    public var activeTextModel: String {
        switch selectedProvider {
        case .gemini: return geminiTextModel
        case .openAI: return openAIModel
        case .claude: return claudeModel
        case .openAICompatible: return customModel
        }
    }
}
