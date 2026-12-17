import Foundation

public struct AgentStepResponse: Sendable {
    public let text: String?
    public let actions: [ComputerAction]
}

public enum VisionClientError: LocalizedError {
    case missingAPIKey
    case invalidEndpoint
    case httpError(Int, String)
    case malformedResponse

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "API key is missing. Add your key in GLIDE Settings."
        case .invalidEndpoint:
            return "Invalid API endpoint URL."
        case let .httpError(code, body):
            return "API error (\(code)): \(body)"
        case .malformedResponse:
            return "Could not parse response from the AI provider."
        }
    }
}

/// Step-by-step Vision + Tool-Calling client supporting Gemini REST, OpenAI/OpenAI-Compatible, and Anthropic Claude.
public enum VisionStepClient {
    public static func runStep(
        provider: ProviderKind,
        apiKey: String,
        model: String,
        customBaseURL: String,
        mode: AssistantMode,
        allowShell: Bool,
        userPrompt: String,
        historyText: [String],
        frameJPEG: Data?,
        accessibilitySummary: String
    ) async throws -> AgentStepResponse {
        switch provider {
        case .gemini:
            return try await callGeminiREST(
                apiKey: apiKey,
                model: model,
                mode: mode,
                allowShell: allowShell,
                userPrompt: userPrompt,
                historyText: historyText,
                frameJPEG: frameJPEG,
                accessibilitySummary: accessibilitySummary
            )
        case .openAI:
            return try await callOpenAICompatible(
                baseURL: "https://api.openai.com/v1",
                apiKey: apiKey,
                model: model,
                mode: mode,
                allowShell: allowShell,
                userPrompt: userPrompt,
                historyText: historyText,
                frameJPEG: frameJPEG,
                accessibilitySummary: accessibilitySummary,
                requireKey: true
            )
        case .openAICompatible:
            return try await callOpenAICompatible(
                baseURL: customBaseURL,
                apiKey: apiKey,
                model: model,
                mode: mode,
                allowShell: allowShell,
                userPrompt: userPrompt,
                historyText: historyText,
                frameJPEG: frameJPEG,
                accessibilitySummary: accessibilitySummary,
                requireKey: false
            )
        case .claude:
            return try await callClaudeREST(
                apiKey: apiKey,
                model: model,
                mode: mode,
                allowShell: allowShell,
                userPrompt: userPrompt,
                historyText: historyText,
                frameJPEG: frameJPEG,
                accessibilitySummary: accessibilitySummary
            )
        }
    }

    public static func fetchGeminiModels(apiKey: String) async throws -> [String] {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw VisionClientError.missingAPIKey }
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models?key=\(key)") else {
            throw VisionClientError.invalidEndpoint
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw VisionClientError.httpError(status, body)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            return []
        }
        return models.compactMap { item in
            (item["name"] as? String)?.replacingOccurrences(of: "models/", with: "")
        }
    }

    // MARK: - Google Gemini REST
    private static func callGeminiREST(
        apiKey: String,
        model: String,
        mode: AssistantMode,
        allowShell: Bool,
        userPrompt: String,
        historyText: [String],
        frameJPEG: Data?,
        accessibilitySummary: String
    ) async throws -> AgentStepResponse {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw VisionClientError.missingAPIKey }

        let cleanModel = model.replacingOccurrences(of: "models/", with: "")
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(cleanModel):generateContent?key=\(key)") else {
            throw VisionClientError.invalidEndpoint
        }

        let contextPrompt = buildStepPrompt(userPrompt: userPrompt, historyText: historyText, accessibilitySummary: accessibilitySummary)
        var userParts: [[String: Any]] = [["text": contextPrompt]]
        if let frameJPEG {
            userParts.append([
                "inlineData": [
                    "mimeType": "image/jpeg",
                    "data": frameJPEG.base64EncodedString()
                ]
            ])
        }

        let payload: [String: Any] = [
            "systemInstruction": [
                "parts": [["text": ToolSchema.systemInstruction(mode: mode)]]
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": userParts
                ]
            ],
            "tools": [
                ["functionDeclarations": ToolSchema.geminiFunctionDeclarations(mode: mode, allowShell: allowShell)]
            ]
        ]

        let data = try await postJSON(url: url, headers: [:], body: payload)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw VisionClientError.malformedResponse
        }

        var textPieces: [String] = []
        var actions: [ComputerAction] = []
        for part in parts {
            if let text = part["text"] as? String, !text.isEmpty {
                textPieces.append(text)
            }
            if let fc = part["functionCall"] as? [String: Any],
               let name = fc["name"] as? String {
                let args = (fc["args"] as? [String: Any]) ?? [:]
                if let action = ToolSchema.parseAction(name: name, args: args) {
                    actions.append(action)
                }
            }
        }
        return AgentStepResponse(text: textPieces.isEmpty ? nil : textPieces.joined(separator: "\n"), actions: actions)
    }

    // MARK: - OpenAI / Compatible REST
    private static func callOpenAICompatible(
        baseURL: String,
        apiKey: String,
        model: String,
        mode: AssistantMode,
        allowShell: Bool,
        userPrompt: String,
        historyText: [String],
        frameJPEG: Data?,
        accessibilitySummary: String,
        requireKey: Bool
    ) async throws -> AgentStepResponse {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if requireKey && key.isEmpty { throw VisionClientError.missingAPIKey }

        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmedBase)/chat/completions") else {
            throw VisionClientError.invalidEndpoint
        }

        let contextPrompt = buildStepPrompt(userPrompt: userPrompt, historyText: historyText, accessibilitySummary: accessibilitySummary)
        var contentItems: [[String: Any]] = [["type": "text", "text": contextPrompt]]
        if let frameJPEG {
            let dataURI = "data:image/jpeg;base64,\(frameJPEG.base64EncodedString())"
            contentItems.append(["type": "image_url", "image_url": ["url": dataURI]])
        }

        let payload: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": ToolSchema.systemInstruction(mode: mode)],
                ["role": "user", "content": contentItems]
            ],
            "tools": ToolSchema.openAITools(mode: mode, allowShell: allowShell),
            "tool_choice": "auto"
        ]

        var headers: [String: String] = [:]
        if !key.isEmpty {
            headers["Authorization"] = "Bearer \(key)"
        }

        let data = try await postJSON(url: url, headers: headers, body: payload)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else {
            throw VisionClientError.malformedResponse
        }

        let text = message["content"] as? String
        var actions: [ComputerAction] = []
        if let toolCalls = message["tool_calls"] as? [[String: Any]] {
            for call in toolCalls {
                if let fn = call["function"] as? [String: Any],
                   let name = fn["name"] as? String {
                    let argString = (fn["arguments"] as? String) ?? "{}"
                    let args = (try? JSONSerialization.jsonObject(with: Data(argString.utf8)) as? [String: Any]) ?? [:]
                    if let action = ToolSchema.parseAction(name: name, args: args) {
                        actions.append(action)
                    }
                }
            }
        }
        return AgentStepResponse(text: text, actions: actions)
    }

    // MARK: - Anthropic Claude REST
    private static func callClaudeREST(
        apiKey: String,
        model: String,
        mode: AssistantMode,
        allowShell: Bool,
        userPrompt: String,
        historyText: [String],
        frameJPEG: Data?,
        accessibilitySummary: String
    ) async throws -> AgentStepResponse {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw VisionClientError.missingAPIKey }

        guard let url = URL(string: "https://api.anthropic.com/v1/messages") else {
            throw VisionClientError.invalidEndpoint
        }

        let contextPrompt = buildStepPrompt(userPrompt: userPrompt, historyText: historyText, accessibilitySummary: accessibilitySummary)
        var contentItems: [[String: Any]] = []
        if let frameJPEG {
            contentItems.append([
                "type": "image",
                "source": [
                    "type": "base64",
                    "media_type": "image/jpeg",
                    "data": frameJPEG.base64EncodedString()
                ]
            ])
        }
        contentItems.append(["type": "text", "text": contextPrompt])

        let payload: [String: Any] = [
            "model": model,
            "max_tokens": 1500,
            "system": ToolSchema.systemInstruction(mode: mode),
            "messages": [
                ["role": "user", "content": contentItems]
            ],
            "tools": ToolSchema.claudeTools(mode: mode, allowShell: allowShell)
        ]

        let headers = [
            "x-api-key": key,
            "anthropic-version": "2023-06-01"
        ]

        let data = try await postJSON(url: url, headers: headers, body: payload)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]] else {
            throw VisionClientError.malformedResponse
        }

        var texts: [String] = []
        var actions: [ComputerAction] = []
        for block in content {
            let type = block["type"] as? String
            if type == "text", let text = block["text"] as? String, !text.isEmpty {
                texts.append(text)
            } else if type == "tool_use", let name = block["name"] as? String {
                let args = (block["input"] as? [String: Any]) ?? [:]
                if let action = ToolSchema.parseAction(name: name, args: args) {
                    actions.append(action)
                }
            }
        }
        return AgentStepResponse(text: texts.isEmpty ? nil : texts.joined(separator: "\n"), actions: actions)
    }

    private static func buildStepPrompt(userPrompt: String, historyText: [String], accessibilitySummary: String) -> String {
        var sections: [String] = ["User Goal: \(userPrompt)"]
        if !historyText.isEmpty {
            let recent = historyText.suffix(4).map { entry -> String in
                entry.count > 700 ? String(entry.prefix(700)) + "…" : entry
            }
            sections.append("Previous Steps & Tool Outputs:\n" + recent.joined(separator: "\n\n"))
        }
        if !accessibilitySummary.isEmpty {
            sections.append("Current Screen Accessibility Context:\n\(accessibilitySummary)")
        }
        sections.append("""
        Environment: macOS user home is \(NSHomeDirectory()).
        If the goal is a function list, call those tools in order and do not add extra work.
        When finished, call task_complete. Keep replies under two sentences.
        """)
        return sections.joined(separator: "\n\n")
    }

    private static func postJSON(url: URL, headers: [String: String], body: [String: Any]) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let errBody = String(data: data, encoding: .utf8) ?? ""
            throw VisionClientError.httpError(status, errBody)
        }
        return data
    }
}
