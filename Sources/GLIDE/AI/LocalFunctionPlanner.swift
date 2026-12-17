import Foundation

/// Turns a cleaned spoken paragraph into a short list of tool-shaped functions.
/// Runs entirely on device. No network and no external model.
public struct LocalFunctionPlan: Equatable, Sendable {
    public let calls: [String]
    public let needsScreenVision: Bool
}

public enum LocalFunctionPlanner {
    private static let clauseVerbs: Set<String> = [
        "look", "check", "open", "create", "write", "read", "click", "highlight",
        "find", "send", "run", "list", "make", "search", "show", "launch", "save", "add"
    ]

    public static func plan(cleanedText: String) -> LocalFunctionPlan {
        let trimmed = cleanedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return LocalFunctionPlan(calls: [], needsScreenVision: false)
        }

        let clauses = splitClauses(protectExtensions(trimmed)).map(restoreExtensions)
        var calls: [String] = []
        var lastPath: String?
        var vision = false

        for clause in clauses {
            let planned = callsForClause(clause, lastPath: &lastPath)
            if planned.calls.isEmpty {
                let kept = clause.trimmingCharacters(in: .whitespacesAndNewlines)
                if kept.count >= 2 {
                    calls.append(kept)
                }
            } else {
                calls.append(contentsOf: planned.calls)
            }
            vision = vision || planned.vision
        }

        if calls.isEmpty {
            calls = [trimmed]
        }

        return LocalFunctionPlan(calls: calls, needsScreenVision: vision)
    }

    private static let fileExtensions = ["py", "txt", "md", "js", "swift", "json", "csv", "html", "css"]

    private static func protectExtensions(_ text: String) -> String {
        var result = text
        for ext in fileExtensions {
            result = result.replacingOccurrences(of: ".\(ext)", with: "¤\(ext)", options: .caseInsensitive)
        }
        return result
    }

    private static func restoreExtensions(_ text: String) -> String {
        var result = text
        for ext in fileExtensions {
            result = result.replacingOccurrences(of: "¤\(ext)", with: ".\(ext)", options: .caseInsensitive)
        }
        return result
    }

    private static func splitClauses(_ text: String) -> [String] {
        let pieces = text.components(separatedBy: CharacterSet(charactersIn: ".!?;\n"))
        var clauses: [String] = []
        for piece in pieces {
            let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            clauses.append(contentsOf: splitOnActionAnd(trimmed))
        }
        return clauses
    }

    /// Splits "check my email and also look at my calendar" without breaking "check email and summarize".
    private static func splitOnActionAnd(_ text: String) -> [String] {
        let pattern = "(?i)\\s+(?:and then|and also|after that|then|also|and)\\s+"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [text] }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [text] }

        var parts: [String] = []
        var cursor = 0
        for match in matches {
            let left = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rightStart = match.range.location + match.range.length
            let right = ns.substring(from: rightStart).trimmingCharacters(in: .whitespacesAndNewlines)
            let nextWord = right.split(separator: " ").first.map { String($0).lowercased() } ?? ""
            let nextIsVerb = clauseVerbs.contains(nextWord) || nextWord == "it" || nextWord == "that"
            if nextIsVerb {
                if !left.isEmpty { parts.append(left) }
                cursor = rightStart
            }
        }
        let tail = ns.substring(from: cursor).trimmingCharacters(in: .whitespacesAndNewlines)
        if parts.isEmpty {
            return [text]
        }
        if !tail.isEmpty { parts.append(tail) }
        return parts
    }

    private static func callsForClause(_ clause: String, lastPath: inout String?) -> (calls: [String], vision: Bool) {
        let lower = clause.lowercased()
        let tool = classify(lower)
        guard let tool else {
            return ([], mentionsVision(lower))
        }

        switch tool {
        case "check_mail":
            let unread = lower.contains("unread")
            return (["check_mail(unreadOnly=\(unread), limit=8)"], false)

        case "list_calendar_events":
            let days = (lower.contains("week") || lower.contains("upcoming")) ? 7 : 1
            return (["list_calendar_events(daysAhead=\(days))"], false)

        case "create_calendar_event":
            let title = quoted(extractTitle(from: clause) ?? clause)
            return (["create_calendar_event(title=\(title))"], false)

        case "send_mail":
            return (["send_mail(request=\(quoted(clause)))"], false)

        case "write_file":
            let path = extractPath(from: clause) ?? "~/Desktop/note.txt"
            lastPath = path
            var calls = ["write_file(path=\(quoted(path)), request=\(quoted(clause)))"]
            if lower.contains("run it") || lower.contains("and run") || lower.contains("execute") {
                calls.append(shellCall(for: path))
            }
            return (calls, false)

        case "read_file":
            if let path = extractPath(from: clause) {
                lastPath = path
                return (["read_file(path=\(quoted(path)))"], false)
            }
            return (["read_file(request=\(quoted(clause)))"], false)

        case "find_files":
            let query = extractFileToken(from: clause) ?? firstNounish(clause)
            return (["find_files(query=\(quoted(query)))"], false)

        case "list_directory":
            let path = extractDirectory(from: lower) ?? "~"
            return (["list_directory(path=\(quoted(path)))"], false)

        case "open_application":
            let name = extractAppName(from: clause) ?? "Finder"
            return (["open_application(name=\(quoted(name)))"], false)

        case "open_path":
            let target = extractPath(from: clause) ?? extractURL(from: clause) ?? clause
            return (["open_path(target=\(quoted(target)))"], false)

        case "run_shell_command":
            if lower == "run it" || lower == "run that" || lower.hasPrefix("run it") || lower.hasPrefix("run that") {
                let path = lastPath ?? "~/Desktop/note.txt"
                return ([shellCall(for: path)], false)
            }
            return (["run_shell_command(command=\(quoted(clause)))"], false)

        case "annotate_screen":
            let target = extractTarget(from: clause)
            return (["annotate_screen(target=\(quoted(target)))"], true)

        case "click":
            let target = extractTarget(from: clause)
            return (["click(target=\(quoted(target)))"], true)

        case "type_text":
            return (["type_text(text=\(quoted(extractTypedText(from: clause))))"], true)

        case "get_clipboard":
            return (["get_clipboard()"], false)

        case "set_clipboard":
            return (["set_clipboard(text=\(quoted(clause)))"], false)

        default:
            return ([], mentionsVision(lower))
        }
    }

    private static func classify(_ lower: String) -> String? {
        if contains(lower, ["clipboard"]) && contains(lower, ["copy", "set", "put"]) {
            return "set_clipboard"
        }
        if contains(lower, ["clipboard", "paste"]) && contains(lower, ["what", "read", "get", "show", "clipboard"]) {
            return "get_clipboard"
        }
        if contains(lower, ["send", "draft"]) && contains(lower, ["email", "e-mail", "mail"]) {
            return "send_mail"
        }
        if contains(lower, ["create", "add", "schedule", "book"]) && contains(lower, ["meeting", "event", "appointment"]) {
            return "create_calendar_event"
        }
        if contains(lower, ["calendar", "schedule", "agenda"]) || (lower.contains("meeting") && !contains(lower, ["email", "mail", "inbox"])) {
            return "list_calendar_events"
        }
        if contains(lower, ["email", "e-mail", "inbox"]) || (lower.contains("mail") && !lower.contains("calendar")) {
            return "check_mail"
        }
        if contains(lower, ["highlight", "circle", "where is", "where do", "where's", "point to", "show me where", "on this screen", "on my screen", "on the screen"]) {
            return "annotate_screen"
        }
        if contains(lower, ["click", "double-click", "double click"]) {
            return "click"
        }
        if contains(lower, ["type ", "type the", "keyboard"]) {
            return "type_text"
        }
        if lower == "run it" || lower == "run that" || lower.hasPrefix("run it") || lower.hasPrefix("run that") {
            return "run_shell_command"
        }
        if contains(lower, ["create", "write", "make", "save"]) && contains(lower, ["file", "script", "note", ".py", ".txt", ".md", ".js", ".swift", ".json"]) {
            return "write_file"
        }
        if contains(lower, ["terminal", "shell", "command line"]) || (contains(lower, ["run", "execute"]) && contains(lower, ["command", "script", "python", "node", "git", "swift"])) {
            return "run_shell_command"
        }
        if contains(lower, ["read", "open", "show"]) && contains(lower, [".py", ".txt", ".md", ".js", ".swift", ".json", "file"]) && !contains(lower, ["safari", "chrome", "notes", "finder", "terminal"]) {
            return "read_file"
        }
        if contains(lower, ["find", "search"]) && contains(lower, ["file", "files", "folder", ".py", ".txt", ".md"]) {
            return "find_files"
        }
        if contains(lower, ["list", "show"]) && contains(lower, ["folder", "directory", "desktop", "documents", "downloads"]) {
            return "list_directory"
        }
        if contains(lower, ["open", "launch"]) && extractAppName(from: lower) != nil {
            return "open_application"
        }
        if contains(lower, ["open"]) && (lower.contains("http") || extractPath(from: lower) != nil) {
            return "open_path"
        }
        return nil
    }

    private static func mentionsVision(_ lower: String) -> Bool {
        contains(lower, ["screen", "button", "window", "menu", "cursor", "scroll", "click"])
    }

    private static func contains(_ text: String, _ needles: [String]) -> Bool {
        needles.contains { text.contains($0) }
    }

    private static func extractPath(from text: String) -> String? {
        let patterns = [
            #"(?i)(?:called|named)\s+([A-Za-z0-9_\-./]+\.[A-Za-z0-9]+)"#,
            #"([A-Za-z0-9_\-./]+\.(?:py|txt|md|js|swift|json|csv|html|css))"#
        ]
        guard let file = firstMatch(in: text, patterns: patterns) else { return nil }
        let directory = extractDirectory(from: text.lowercased()) ?? "~/Desktop"
        if file.hasPrefix("/") || file.hasPrefix("~") { return file }
        return "\(directory)/\(file)"
    }

    private static func extractDirectory(from lower: String) -> String? {
        if lower.contains("desktop") { return "~/Desktop" }
        if lower.contains("documents") { return "~/Documents" }
        if lower.contains("downloads") { return "~/Downloads" }
        return nil
    }

    private static func extractFileToken(from text: String) -> String? {
        firstMatch(in: text, patterns: [#"(?i)(?:called|named)\s+([A-Za-z0-9_\-.]+)"#, #"([A-Za-z0-9_\-]+\.[A-Za-z0-9]+)"#])
    }

    private static func extractURL(from text: String) -> String? {
        firstMatch(in: text, patterns: [#"(https?://[^\s]+)"#])
    }

    private static func extractTitle(from text: String) -> String? {
        firstMatch(in: text, patterns: [#"(?i)(?:called|named|titled)\s+(.+)$"#])
    }

    private static func extractTarget(from text: String) -> String {
        if let target = firstMatch(in: text, patterns: [
            #"(?i)(?:where is|where do i find|where's|highlight|circle|point to|click(?: on)?(?: the)?)\s+(.+)$"#
        ]) {
            return target.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractTypedText(from text: String) -> String {
        firstMatch(in: text, patterns: [#"(?i)type\s+(.+)$"#]) ?? text
    }

    private static func extractAppName(from text: String) -> String? {
        let known: [(String, String)] = [
            ("safari", "Safari"),
            ("chrome", "Google Chrome"),
            ("google chrome", "Google Chrome"),
            ("notes", "Notes"),
            ("mail", "Mail"),
            ("finder", "Finder"),
            ("terminal", "Terminal"),
            ("xcode", "Xcode"),
            ("slack", "Slack"),
            ("spotify", "Spotify"),
            ("messages", "Messages"),
            ("calendar", "Calendar"),
            ("preview", "Preview"),
            ("vscode", "Visual Studio Code"),
            ("visual studio code", "Visual Studio Code"),
            ("cursor", "Cursor")
        ]
        let lower = text.lowercased()
        guard lower.contains("open") || lower.contains("launch") else { return nil }
        for (needle, name) in known.sorted(by: { $0.0.count > $1.0.count }) {
            if lower.contains(needle) {
                if needle == "mail" && (lower.contains("email") || lower.contains("inbox") || lower.contains("unread")) {
                    continue
                }
                if needle == "calendar" && (lower.contains("event") || lower.contains("schedule") || lower.contains("today") || lower.contains("meeting")) {
                    continue
                }
                if needle == "notes" && (lower.contains("note.txt") || lower.contains("file")) {
                    continue
                }
                return name
            }
        }
        return nil
    }

    private static func shellCall(for path: String) -> String {
        let command: String
        if path.hasSuffix(".py") {
            command = "python3 \(path)"
        } else if path.hasSuffix(".js") {
            command = "node \(path)"
        } else if path.hasSuffix(".swift") {
            command = "swift \(path)"
        } else {
            command = "open \(path)"
        }
        return "run_shell_command(command=\(quoted(command)))"
    }

    private static func firstNounish(_ text: String) -> String {
        let skip: Set<String> = ["the", "a", "an", "my", "your", "for", "to", "on", "in", "file", "files", "find", "search"]
        let words = text.split(separator: " ").map(String.init)
        return words.first { skip.contains($0.lowercased()) == false } ?? text
    }

    private static func firstMatch(in text: String, patterns: [String]) -> String? {
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(location: 0, length: text.utf16.count)
            guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1,
                  let hit = Range(match.range(at: 1), in: text) else { continue }
            let value = String(text[hit]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return nil
    }

    private static func quoted(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "'")
        return "\"\(escaped)\""
    }
}
