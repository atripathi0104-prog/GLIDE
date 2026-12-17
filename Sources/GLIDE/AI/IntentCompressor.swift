import Foundation

/// Protocol for local neural or rule-based intent compression.
/// Swap in your own offline network later. This protocol never calls a cloud model.
public protocol IntentCompressorProtocol: Sendable {
    func compress(rawTranscript: String, mode: AssistantMode) -> CompressedIntent
}

public struct CompressedIntent: Equatable, Sendable {
    public let originalText: String
    public let optimizedPrompt: String
    public let estimatedTokensSaved: Int
    public let inferredActionHint: String?
    /// Compact on-device function calls. This is what the cloud model receives.
    public let functionCalls: [String]
    /// When false, GLIDE must not attach a screenshot. That is the main quota saving.
    public let needsScreenVision: Bool

    public init(
        originalText: String,
        optimizedPrompt: String,
        estimatedTokensSaved: Int,
        inferredActionHint: String? = nil,
        functionCalls: [String] = [],
        needsScreenVision: Bool = false
    ) {
        self.originalText = originalText
        self.optimizedPrompt = optimizedPrompt
        self.estimatedTokensSaved = estimatedTokensSaved
        self.inferredActionHint = inferredActionHint
        self.functionCalls = functionCalls
        self.needsScreenVision = needsScreenVision
    }
}

/// Local compressor:
/// 1. Drops spoken filler and preamble without changing the requested outcome.
/// 2. Keeps the action-bearing sentences and drops the ramble around them.
/// 3. Decides whether a screenshot is actually required.
public final class LocalIntentCompressor: IntentCompressorProtocol {
    public static let shared = LocalIntentCompressor()

    public init() {}

    private let fillerPatterns: [String] = [
        "\\b(um+|uh+|ah+|er+|hmm+|you know|so basically|kind of|sort of|i mean|i guess)\\b",
        "\\b(can you please|could you please|would you please|please go ahead and|would you mind)\\b",
        "\\b(hey glide|hi glide|ok glide|okay glide|glide please|glide can you|hey can you)\\b",
        "\\b(i want you to|what i want is( to)?|i need you to|i'd like you to|i would like you to)\\b"
    ]

    private let leadingHedges: [String] = [
        "^(hey|hi|hello|ok|okay|so|well|yeah|yep|right|anyway)[,\\s]+",
        "^(please|just|quickly|actually|basically)[,\\s]+"
    ]

    private let visionCues = [
        "screen", "click", "double-click", "double click", "highlight", "where is", "where do i",
        "where's", "button", "window", "menu", "scroll", "cursor", "look at", "on screen",
        "point to", "show me where", "this page", "circle"
    ]

    private let nonVisualCues = [
        "calendar", "schedule", "meeting", "email", "e-mail", "inbox", "mail",
        "file", "folder", "code", "script", "terminal", "shell", "python", "swift",
        "git", "clipboard", "note", "write", "create"
    ]

    public func compress(rawTranscript: String) -> CompressedIntent {
        compress(rawTranscript: rawTranscript, mode: .pilot)
    }

    public func compress(rawTranscript: String, mode: AssistantMode) -> CompressedIntent {
        let trimmed = rawTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return CompressedIntent(originalText: "", optimizedPrompt: "", estimatedTokensSaved: 0)
        }

        var cleaned = trimmed
        for pattern in fillerPatterns {
            cleaned = replacing(cleaned, pattern: pattern, with: " ")
        }
        cleaned = collapseWhitespace(cleaned)

        for _ in 0..<3 {
            var changed = false
            for pattern in leadingHedges {
                let next = replacing(cleaned, pattern: pattern, with: "")
                if next != cleaned {
                    cleaned = collapseWhitespace(next)
                    changed = true
                }
            }
            if !changed { break }
        }

        let plan = LocalFunctionPlanner.plan(cleanedText: cleaned)
        var optimized = plan.calls.joined(separator: "\n")
        optimized = collapseWhitespaceKeepingLines(optimized)
        if optimized.count < 2 {
            optimized = collapseWhitespace(trimmed)
        }

        let origTokens = max(1, trimmed.count / 4)
        let cleanTokens = max(1, optimized.count / 4)
        let saved = max(0, origTokens - cleanTokens)
        let hint = inferActionHint(from: optimized)
        let unclassified = plan.calls.allSatisfy { !$0.contains("(") }
        let vision = plan.needsScreenVision || (unclassified && needsVision(cleaned, mode: mode))

        return CompressedIntent(
            originalText: trimmed,
            optimizedPrompt: optimized,
            estimatedTokensSaved: saved,
            inferredActionHint: hint,
            functionCalls: plan.calls,
            needsScreenVision: vision
        )
    }

    private func collapseWhitespaceKeepingLines(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { collapseWhitespace(String($0)) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private func needsVision(_ text: String, mode: AssistantMode) -> Bool {
        let lower = text.lowercased()
        if visionCues.contains(where: { lower.contains($0) }) {
            return true
        }
        if nonVisualCues.contains(where: { lower.contains($0) }) {
            return false
        }
        return mode == .guide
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
        if visionCues.contains(where: { lower.contains($0) }) {
            return "gui"
        }
        return nil
    }

    private func replacing(_ text: String, pattern: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return text
        }
        let range = NSRange(location: 0, length: text.utf16.count)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }

    private func collapseWhitespace(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
