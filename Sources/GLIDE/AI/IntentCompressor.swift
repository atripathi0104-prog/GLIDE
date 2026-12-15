import Foundation

/// Protocol for local neural or rule-based intent compression.
/// You can replace the default implementation with your own custom Neural Network framework later!
public protocol IntentCompressorProtocol: Sendable {
    func compress(rawTranscript: String) -> CompressedIntent
}

public struct CompressedIntent: Equatable, Sendable {
    public let originalText: String
    public let optimizedPrompt: String
    public let estimatedTokensSaved: Int
    public let inferredActionHint: String?

    public init(
        originalText: String,
        optimizedPrompt: String,
        estimatedTokensSaved: Int,
        inferredActionHint: String? = nil
    ) {
        self.originalText = originalText
        self.optimizedPrompt = optimizedPrompt
        self.estimatedTokensSaved = estimatedTokensSaved
        self.inferredActionHint = inferredActionHint
    }
}

/// Local Intent Compressor:
/// 1. Strips verbal filler words & rambling speech (Wispr style).
/// 2. Condenses verbose paragraphs into high-density intent.
/// 3. Pluggable architecture ready for your own offline Neural Network.
public final class LocalIntentCompressor: IntentCompressorProtocol {
    public static let shared = LocalIntentCompressor()

    public init() {}

    private let fillerPatterns: [String] = [
        "\\b(um+|uh+|ah+|er+|like|you know|so basically|kind of|sort of)\\b",
        "\\b(can you please|could you please|please go ahead and|would you mind)\\b",
        "\\b(hey glide|ok glide|glide please|glide can you)\\b",
        "\\b(i want you to|what i want is to|i need you to)\\b"
    ]

    public func compress(rawTranscript: String) -> CompressedIntent {
        let trimmed = rawTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return CompressedIntent(originalText: "", optimizedPrompt: "", estimatedTokensSaved: 0)
        }

        var cleaned = trimmed
        for pattern in fillerPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let range = NSRange(location: 0, length: cleaned.utf16.count)
                cleaned = regex.stringByReplacingMatches(in: cleaned, options: [], range: range, withTemplate: "")
            }
        }

        // Collapse duplicate whitespaces & punctuation
        cleaned = cleaned.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        // If aggressive cleaning made it too short, keep the original trimmed
        if cleaned.count < 3 {
            cleaned = trimmed
        }

        // Token savings estimate (~4 chars per token)
        let origTokenEst = max(1, trimmed.count / 4)
        let cleanTokenEst = max(1, cleaned.count / 4)
        let saved = max(0, origTokenEst - cleanTokenEst)

        // Detect high-level hint for visual screen need
        let hint = inferActionHint(from: cleaned)

        return CompressedIntent(
            originalText: trimmed,
            optimizedPrompt: cleaned,
            estimatedTokensSaved: saved,
            inferredActionHint: hint
        )
    }

    private func inferActionHint(from text: String) -> String? {
        let lower = text.lowercased()
        if lower.contains("calendar") || lower.contains("schedule") || lower.contains("meeting") {
            return "calendar"
        }
        if lower.contains("email") || lower.contains("mail") || lower.contains("inbox") {
            return "mail"
        }
        if lower.contains("file") || lower.contains("code") || lower.contains("script") || lower.contains("write") || lower.contains("terminal") {
            return "system"
        }
        if lower.contains("click") || lower.contains("highlight") || lower.contains("where is") || lower.contains("button") {
            return "gui"
        }
        return nil
    }
}
