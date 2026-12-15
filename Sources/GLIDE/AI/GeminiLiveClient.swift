import Foundation

public struct LiveToolCall: Sendable {
    public let id: String
    public let name: String
    public let argsJSON: String
}

/// Real-time bidirectional WebSocket client for Google Gemini Live API (`BidiGenerateContent`).
public final class GeminiLiveClient: NSObject, @unchecked Sendable {
    public enum LiveError: LocalizedError {
        case missingAPIKey
        case invalidURL
        case connectionClosed(String)

        public var errorDescription: String? {
            switch self {
            case .missingAPIKey:
                return "Please add your Google Gemini API key in Settings."
            case .invalidURL:
                return "Could not construct Gemini Live WebSocket URL."
            case let .connectionClosed(reason):
                return "Gemini Live disconnected: \(reason)"
            }
        }
    }

    public var onSetupComplete: (@Sendable () -> Void)?
    public var onAudioOutput24k: (@Sendable (Data) -> Void)?
    public var onOutputTranscript: (@Sendable (String) -> Void)?
    public var onInputTranscript: (@Sendable (String) -> Void)?
    public var onInterrupted: (@Sendable () -> Void)?
    public var onToolCalls: (@Sendable ([LiveToolCall]) -> Void)?
    public var onError: (@Sendable (String) -> Void)?
    public var onDisconnect: (@Sendable () -> Void)?

    private var webSocketTask: URLSessionWebSocketTask?
    private var session: URLSession?
    private var isConnected = false

    public override init() {
        super.init()
    }

    public func connect(apiKey: String, model: String, mode: AssistantMode) throws {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw LiveError.missingAPIKey }

        disconnect()

        let urlString = "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key=\(key)"
        guard let url = URL(string: urlString) else {
            throw LiveError.invalidURL
        }

        let config = URLSessionConfiguration.default
        let urlSession = URLSession(configuration: config)
        self.session = urlSession

        let task = urlSession.webSocketTask(with: url)
        self.webSocketTask = task
        self.isConnected = true
        task.resume()

        sendSetup(model: model, mode: mode)
        listenLoop()
    }

    public func disconnect() {
        isConnected = false
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
        session?.invalidateAndCancel()
        session = nil
    }

    public func sendAudioChunk(_ pcm16kData: Data) {
        guard isConnected, !pcm16kData.isEmpty else { return }
        let payload: [String: Any] = [
            "realtimeInput": [
                "mediaChunks": [
                    [
                        "mimeType": "audio/pcm;rate=16000",
                        "data": pcm16kData.base64EncodedString()
                    ]
                ]
            ]
        ]
        sendJSON(payload)
    }

    public func sendVideoFrame(_ jpegData: Data) {
        guard isConnected, !jpegData.isEmpty else { return }
        let payload: [String: Any] = [
            "realtimeInput": [
                "mediaChunks": [
                    [
                        "mimeType": "image/jpeg",
                        "data": jpegData.base64EncodedString()
                    ]
                ]
            ]
        ]
        sendJSON(payload)
    }

    public func sendTextTurn(_ text: String, accessibilitySummary: String? = nil) {
        guard isConnected else { return }
        var fullText = text
        if let ax = accessibilitySummary, !ax.isEmpty {
            fullText += "\n\n[macOS Accessibility Context]\n\(ax)"
        }
        let payload: [String: Any] = [
            "clientContent": [
                "turns": [
                    [
                        "role": "user",
                        "parts": [
                            ["text": fullText]
                        ]
                    ]
                ],
                "turnComplete": true
            ]
        ]
        sendJSON(payload)
    }

    public func sendToolResponses(_ responses: [(id: String, name: String, result: String)]) {
        guard isConnected, !responses.isEmpty else { return }
        let formatted: [[String: Any]] = responses.map { item in
            [
                "id": item.id,
                "name": item.name,
                "response": [
                    "result": item.result
                ]
            ]
        }
        let payload: [String: Any] = [
            "toolResponse": [
                "functionResponses": formatted
            ]
        ]
        sendJSON(payload)
    }

    private func sendSetup(model: String, mode: AssistantMode) {
        let modelPath = model.hasPrefix("models/") ? model : "models/\(model)"
        let decls = ToolSchema.geminiFunctionDeclarations(mode: mode)

        let payload: [String: Any] = [
            "setup": [
                "model": modelPath,
                "generationConfig": [
                    "responseModalities": ["AUDIO"]
                ],
                "systemInstruction": [
                    "parts": [
                        ["text": ToolSchema.systemInstruction(mode: mode)]
                    ]
                ],
                "inputAudioTranscription": [:] as [String: Any],
                "outputAudioTranscription": [:] as [String: Any],
                "tools": [
                    ["functionDeclarations": decls]
                ]
            ]
        ]
        sendJSON(payload)
    }

    private func sendJSON(_ object: [String: Any]) {
        guard let task = webSocketTask,
              let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        task.send(.string(text)) { [weak self] error in
            if let error, self?.isConnected == true {
                self?.onError?(error.localizedDescription)
            }
        }
    }

    private func listenLoop() {
        webSocketTask?.receive { [weak self] result in
            guard let self, self.isConnected else { return }

            switch result {
            case let .success(message):
                switch message {
                case let .string(text):
                    if let data = text.data(using: .utf8) {
                        self.handleServerMessage(data)
                    }
                case let .data(data):
                    self.handleServerMessage(data)
                @unknown default:
                    break
                }
                self.listenLoop()

            case let .failure(error):
                if self.isConnected {
                    self.isConnected = false
                    self.onError?(error.localizedDescription)
                    self.onDisconnect?()
                }
            }
        }
    }

    private func handleServerMessage(_ data: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        if let errorObj = json["error"] as? [String: Any],
           let message = errorObj["message"] as? String {
            onError?(message)
            return
        }

        if json["setupComplete"] != nil {
            onSetupComplete?()
        }

        if let serverContent = json["serverContent"] as? [String: Any] {
            if let interrupted = serverContent["interrupted"] as? Bool, interrupted {
                onInterrupted?()
            }

            if let inputTrans = serverContent["inputTranscription"] as? [String: Any],
               let text = inputTrans["text"] as? String, !text.isEmpty {
                onInputTranscript?(text)
            }

            if let outputTrans = serverContent["outputTranscription"] as? [String: Any],
               let text = outputTrans["text"] as? String, !text.isEmpty {
                onOutputTranscript?(text)
            }

            if let modelTurn = serverContent["modelTurn"] as? [String: Any],
               let parts = modelTurn["parts"] as? [[String: Any]] {
                for part in parts {
                    if let inlineData = part["inlineData"] as? [String: Any],
                       let mime = inlineData["mimeType"] as? String,
                       mime.hasPrefix("audio/pcm"),
                       let b64 = inlineData["data"] as? String,
                       let pcm = Data(base64Encoded: b64) {
                        onAudioOutput24k?(pcm)
                    }
                    if let text = part["text"] as? String, !text.isEmpty {
                        onOutputTranscript?(text)
                    }
                }
            }
        }

        if let toolCall = json["toolCall"] as? [String: Any],
           let calls = toolCall["functionCalls"] as? [[String: Any]] {
            var parsed: [LiveToolCall] = []
            for call in calls {
                let id = (call["id"] as? String) ?? UUID().uuidString
                let name = (call["name"] as? String) ?? ""
                let args = (call["args"] as? [String: Any]) ?? [:]
                let argsData = (try? JSONSerialization.data(withJSONObject: args)) ?? Data("{}".utf8)
                let argsJSON = String(data: argsData, encoding: .utf8) ?? "{}"
                if !name.isEmpty {
                    parsed.append(LiveToolCall(id: id, name: name, argsJSON: argsJSON))
                }
            }
            if !parsed.isEmpty {
                onToolCalls?(parsed)
            }
        }
    }
}
