import Foundation
import AppKit
import EventKit

public enum SystemTools {
    private static let maxOutputChars = 10_000

    public static func expandPath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return NSHomeDirectory()
        }
        return (trimmed as NSString).expandingTildeInPath
    }

    // MARK: - Files & Spotlight

    public static func readFile(path: String, maxLines: Int = 200) -> String {
        let expanded = expandPath(path)
        guard FileManager.default.fileExists(atPath: expanded) else {
            return "Error: File does not exist at \(expanded)"
        }
        do {
            let text = try String(contentsOfFile: expanded, encoding: .utf8)
            let lines = text.components(separatedBy: .newlines)
            let limit = max(1, min(maxLines, 500))
            let sliced = lines.prefix(limit)
            var result = sliced.enumerated().map { "\($0.offset + 1): \($0.element)" }.joined(separator: "\n")
            if lines.count > limit {
                result += "\n... (truncated, total \(lines.count) lines)"
            }
            return truncate(result)
        } catch {
            return "Error reading file \(expanded): \(error.localizedDescription)"
        }
    }

    public static func writeFile(path: String, content: String, append: Bool) -> String {
        let expanded = expandPath(path)
        let url = URL(fileURLWithPath: expanded)
        let parent = url.deletingLastPathComponent()

        do {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            if append, FileManager.default.fileExists(atPath: expanded) {
                let handle = try FileHandle(forWritingTo: url)
                try handle.seekToEnd()
                if let data = content.data(using: .utf8) {
                    try handle.write(contentsOf: data)
                }
                try handle.close()
                return "Appended \(content.count) characters to \(expanded)."
            } else {
                try content.write(to: url, atomically: true, encoding: .utf8)
                return "Wrote \(content.count) characters to \(expanded)."
            }
        } catch {
            return "Error writing file \(expanded): \(error.localizedDescription)"
        }
    }

    public static func listDirectory(path: String) -> String {
        let expanded = expandPath(path)
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue else {
            return "Error: Directory not found at \(expanded)"
        }

        do {
            let items = try fm.contentsOfDirectory(atPath: expanded).sorted()
            if items.isEmpty {
                return "Directory \(expanded) is empty."
            }
            let formatted: [String] = items.prefix(120).map { name in
                let full = (expanded as NSString).appendingPathComponent(name)
                var childDir: ObjCBool = false
                fm.fileExists(atPath: full, isDirectory: &childDir)
                if childDir.boolValue {
                    return "[DIR]  \(name)/"
                } else {
                    let size = (try? fm.attributesOfItem(atPath: full)[.size] as? NSNumber)?.int64Value ?? 0
                    return "[FILE] \(name) (\(size) bytes)"
                }
            }
            var out = "Contents of \(expanded):\n" + formatted.joined(separator: "\n")
            if items.count > 120 {
                out += "\n... (\(items.count - 120) more entries)"
            }
            return out
        } catch {
            return "Error listing \(expanded): \(error.localizedDescription)"
        }
    }

    public static func findFiles(query: String, directory: String?) async -> String {
        let scope = expandPath(directory ?? "~")
        let cleanQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanQuery.isEmpty else { return "Error: Search query cannot be empty." }

        let result = await runProcess(
            executable: "/usr/bin/mdfind",
            arguments: ["-onlyin", scope, cleanQuery],
            workingDirectory: nil,
            timeoutSeconds: 10
        )

        let lines = result
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("Exit code:") }

        if lines.isEmpty {
            return "No files matched \"\(cleanQuery)\" in \(scope)."
        }
        return "Found \(min(lines.count, 30)) file(s):\n" + lines.prefix(30).joined(separator: "\n")
    }

    @MainActor
    public static func openPath(target: String) -> String {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            if let url = URL(string: trimmed), NSWorkspace.shared.open(url) {
                return "Opened URL \(trimmed)."
            }
            return "Failed to open URL \(trimmed)."
        }

        let expanded = expandPath(trimmed)
        let url = URL(fileURLWithPath: expanded)
        if FileManager.default.fileExists(atPath: expanded) {
            if NSWorkspace.shared.open(url) {
                return "Opened \(expanded)."
            }
            return "Failed to open \(expanded)."
        }
        return "Error: Path does not exist at \(expanded)"
    }

    // MARK: - Shell Execution

    public static func runShell(command: String, workingDirectory: String?) async -> String {
        let dir = workingDirectory.map { expandPath($0) } ?? NSHomeDirectory()
        return await runProcess(
            executable: "/bin/zsh",
            arguments: ["-lc", command],
            workingDirectory: dir,
            timeoutSeconds: 20
        )
    }

    private static func runProcess(
        executable: String,
        arguments: [String],
        workingDirectory: String?,
        timeoutSeconds: TimeInterval
    ) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                if let wd = workingDirectory, FileManager.default.fileExists(atPath: wd) {
                    process.currentDirectoryURL = URL(fileURLWithPath: wd)
                }

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: "Error launching process: \(error.localizedDescription)")
                    return
                }

                let deadline = Date().addingTimeInterval(timeoutSeconds)
                while process.isRunning && Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.05)
                }

                var timedOut = false
                if process.isRunning {
                    timedOut = true
                    process.terminate()
                }

                let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let outStr = String(data: outData, encoding: .utf8) ?? ""
                let errStr = String(data: errData, encoding: .utf8) ?? ""

                var parts: [String] = []
                if timedOut {
                    parts.append("Timed out after \(Int(timeoutSeconds))s.")
                } else {
                    parts.append("Exit code: \(process.terminationStatus)")
                }
                if !outStr.isEmpty {
                    parts.append("STDOUT:\n\(outStr)")
                }
                if !errStr.isEmpty {
                    parts.append("STDERR:\n\(errStr)")
                }
                continuation.resume(returning: truncate(parts.joined(separator: "\n")))
            }
        }
    }

    // MARK: - Apple Calendar (EventKit)

    public static func listCalendarEvents(daysAhead: Int) async -> String {
        let store = EKEventStore()
        let status = EKEventStore.authorizationStatus(for: .event)
        if status != .fullAccess {
            let granted = (try? await store.requestFullAccessToEvents()) ?? false
            if !granted {
                return "Calendar access denied. Grant Calendar permission in System Settings → Privacy & Security → Calendars."
            }
        }

        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let days = max(1, min(daysAhead, 60))
        guard let end = cal.date(byAdding: .day, value: days, to: start) else {
            return "Error computing calendar date range."
        }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }

        if events.isEmpty {
            return "No calendar events found in the next \(days) day(s)."
        }

        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short

        let lines = events.prefix(40).map { ev -> String in
            let timeRange = ev.isAllDay
                ? "\(df.string(from: ev.startDate)) (All Day)"
                : "\(df.string(from: ev.startDate)) → \(df.string(from: ev.endDate))"
            let loc = (ev.location?.isEmpty == false) ? " @ \(ev.location!)" : ""
            return "• \(ev.title ?? "Untitled") | \(timeRange) [\(ev.calendar.title)]\(loc)"
        }
        return "Calendar Events (next \(days)d):\n" + lines.joined(separator: "\n")
    }

    public static func createCalendarEvent(title: String, startISO: String, endISO: String, notes: String?) async -> String {
        let store = EKEventStore()
        let status = EKEventStore.authorizationStatus(for: .event)
        if status != .fullAccess {
            let granted = (try? await store.requestFullAccessToEvents()) ?? false
            if !granted {
                return "Calendar access denied. Grant Calendar permission in System Settings → Privacy & Security → Calendars."
            }
        }

        guard let startDate = parseFlexibleDate(startISO) else {
            return "Error: Could not parse startISO date \"\(startISO)\". Use ISO-8601 like 2026-12-15T15:00:00."
        }
        let endDate = parseFlexibleDate(endISO) ?? startDate.addingTimeInterval(3600)

        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = startDate
        event.endDate = endDate
        event.notes = notes
        event.calendar = store.defaultCalendarForNewEvents

        do {
            try store.save(event, span: .thisEvent)
            let df = DateFormatter()
            df.dateStyle = .medium
            df.timeStyle = .short
            return "Created calendar event \"\(title)\" on \(df.string(from: startDate))."
        } catch {
            return "Error creating calendar event: \(error.localizedDescription)"
        }
    }

    private static func parseFlexibleDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let isoWithFrac = ISO8601DateFormatter()
        isoWithFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoWithFrac.date(from: trimmed) { return d }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: trimmed) { return d }

        let localFmt = DateFormatter()
        localFmt.locale = Locale(identifier: "en_US_POSIX")
        for pattern in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            localFmt.dateFormat = pattern
            if let d = localFmt.date(from: trimmed) { return d }
        }
        return nil
    }

    // MARK: - Apple Mail & AppleScript

    public static func checkMail(limit: Int, unreadOnly: Bool) async -> String {
        let count = max(1, min(limit, 25))
        let filterClause = unreadOnly ? "whose read status is false" : ""
        let script = """
        tell application "Mail"
            if not (exists inbox) then return "Apple Mail inbox not found."
            set msgs to (messages of inbox \(filterClause))
            set totalCount to count of msgs
            if totalCount is 0 then
                return "No matching messages in Apple Mail inbox."
            end if
            set maxItems to \(count)
            if totalCount < maxItems then set maxItems to totalCount
            set output to ""
            repeat with i from 1 to maxItems
                set m to item i of msgs
                set subj to subject of m
                set sndr to sender of m
                set dt to (date received of m) as string
                set rd to read status of m
                set output to output & i & ". [" & (if rd then "Read" else "Unread") & "] " & subj & " — From: " & sndr & " (" & dt & ")" & linefeed
            end repeat
            return output
        end tell
        """
        return await runAppleScript(script: script)
    }

    public static func sendMail(to: String, subject: String, body: String, sendImmediately: Bool) async -> String {
        let escTo = escapeAppleScript(to)
        let escSubject = escapeAppleScript(subject)
        let escBody = escapeAppleScript(body)
        let sendLine = sendImmediately ? "send newMessage" : "activate"

        let script = """
        tell application "Mail"
            set newMessage to make new outgoing message with properties {subject:"\(escSubject)", content:"\(escBody)", visible:true}
            tell newMessage
                make new to recipient at end of to recipients with properties {address:"\(escTo)"}
            end tell
            \(sendLine)
        end tell
        """
        let output = await runAppleScript(script: script)
        if output.contains("Error") || output.contains("execution error") {
            return output
        }
        return sendImmediately ? "Sent email to \(to) via Apple Mail." : "Opened draft email to \(to) in Apple Mail."
    }

    public static func runAppleScript(script: String) async -> String {
        let result = await runProcess(
            executable: "/usr/bin/osascript",
            arguments: ["-e", script],
            workingDirectory: nil,
            timeoutSeconds: 20
        )
        return result
    }

    // MARK: - Clipboard

    @MainActor
    public static func getClipboard() -> String {
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        if text.isEmpty {
            return "Clipboard is empty (or contains non-text data)."
        }
        return truncate("Clipboard contents:\n\(text)")
    }

    @MainActor
    public static func setClipboard(text: String) -> String {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        return "Copied \(text.count) characters to clipboard."
    }

    private static func escapeAppleScript(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    private static func truncate(_ text: String) -> String {
        if text.count <= maxOutputChars { return text }
        let idx = text.index(text.startIndex, offsetBy: maxOutputChars)
        return String(text[..<idx]) + "\n... (output truncated)"
    }
}
