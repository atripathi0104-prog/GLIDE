import Foundation

public enum ToolSchema {
    public static func systemInstruction(mode: AssistantMode) -> String {
        let base = """
        You are GLIDE, a capable, fast macOS desktop AI assistant.
        You can see the user's live macOS screen (normalized coordinates 0..1000: x=0 left, x=1000 right, y=0 top, y=1000 bottom) and use native macOS tools.
        Always choose the fastest, most reliable tool for the job:
        - To read/write files or code, use `read_file`, `write_file`, `list_directory`, `find_files`, and `open_path`.
        - To run scripts, builds, git, python, or system tasks, use `run_shell_command`.
        - To check or schedule events, use `list_calendar_events` and `create_calendar_event`.
        - To check or compose emails, use `check_mail` and `send_mail`.
        - To automate macOS apps cleanly, use `open_application`, `run_applescript`, or GUI actions (`click`, `type_text`, `press_key`).
        - To point things out visually on screen, use `annotate_screen`.
        Keep responses clear, accurate, and concise. Never fabricate file contents, calendar events, or email data — always inspect them with tools first.
        """

        switch mode {
        case .guide:
            return base + """

            CURRENT MODE: GUIDE MODE (Read-only & visual overlays).
            You may answer questions, inspect files/calendar/mail (read-only tools), and call `annotate_screen` to highlight UI elements on screen.
            Do NOT modify files, run shell commands, or control the mouse/keyboard.
            """
        case .pilot:
            return base + """

            CURRENT MODE: PILOT MODE (Full Mac control).
            You have full access to files, code/shell, Apple Calendar, Apple Mail, AppleScript, clipboard, screen annotations, and GUI mouse/keyboard control.
            Complete multi-step workflows autonomously, verify results, and call `task_complete` with a concise summary when finished.
            """
        }
    }

    public static func parseAction(name: String, args: [String: Any]) -> ComputerAction? {
        switch name {
        case "annotate_screen":
            let kindRaw = (args["kind"] as? String) ?? "circle"
            let kind = AnnotationKind(rawValue: kindRaw) ?? .circle
            let x = doubleVal(args["x"]) ?? 500
            let y = doubleVal(args["y"]) ?? 500
            let w = doubleVal(args["width"]) ?? 90
            let h = doubleVal(args["height"]) ?? 55
            let tx = doubleVal(args["targetX"])
            let ty = doubleVal(args["targetY"])
            let label = args["label"] as? String
            let color = (args["colorHex"] as? String) ?? "#38BDF8"
            let duration = doubleVal(args["duration"]) ?? 8.0
            return .annotate(OverlayAnnotation(
                kind: kind, x: x, y: y, width: w, height: h,
                targetX: tx, targetY: ty, label: label, colorHex: color, duration: duration
            ))

        case "clear_annotations":
            return .clearAnnotations

        case "click":
            guard let x = doubleVal(args["x"]), let y = doubleVal(args["y"]) else { return nil }
            let btn = MouseButtonType(rawValue: (args["button"] as? String) ?? "left") ?? .left
            let count = intVal(args["count"]) ?? 1
            return .click(x: x, y: y, button: btn, count: count)

        case "move_cursor":
            guard let x = doubleVal(args["x"]), let y = doubleVal(args["y"]) else { return nil }
            return .move(x: x, y: y)

        case "drag":
            guard let fx = doubleVal(args["fromX"]),
                  let fy = doubleVal(args["fromY"]),
                  let tx = doubleVal(args["toX"]),
                  let ty = doubleVal(args["toY"]) else { return nil }
            return .drag(fromX: fx, fromY: fy, toX: tx, toY: ty)

        case "scroll":
            let x = doubleVal(args["x"]) ?? 500
            let y = doubleVal(args["y"]) ?? 500
            let dx = intVal(args["deltaX"]) ?? 0
            let dy = intVal(args["deltaY"]) ?? -240
            return .scroll(x: x, y: y, deltaX: dx, deltaY: dy)

        case "type_text":
            guard let text = args["text"] as? String else { return nil }
            return .typeText(text: text)

        case "press_key":
            guard let key = args["key"] as? String else { return nil }
            let mods = (args["modifiers"] as? [String]) ?? []
            return .pressKey(key: key, modifiers: mods)

        case "open_application":
            guard let appName = args["name"] as? String else { return nil }
            return .openApplication(name: appName)

        case "wait":
            let sec = doubleVal(args["seconds"]) ?? 1.0
            return .wait(seconds: sec)

        case "read_file":
            guard let path = args["path"] as? String else { return nil }
            let maxLines = intVal(args["maxLines"]) ?? 200
            return .readFile(path: path, maxLines: maxLines)

        case "write_file":
            guard let path = args["path"] as? String,
                  let content = args["content"] as? String else { return nil }
            let append = boolVal(args["append"]) ?? false
            return .writeFile(path: path, content: content, append: append)

        case "list_directory":
            let path = (args["path"] as? String) ?? "~"
            return .listDirectory(path: path)

        case "find_files":
            guard let query = args["query"] as? String else { return nil }
            let directory = args["directory"] as? String
            return .findFiles(query: query, directory: directory)

        case "open_path":
            guard let target = args["target"] as? String else { return nil }
            return .openPath(target: target)

        case "run_shell_command":
            guard let cmd = args["command"] as? String else { return nil }
            let wd = args["workingDirectory"] as? String
            return .runShell(command: cmd, workingDirectory: wd)

        case "list_calendar_events":
            let days = intVal(args["daysAhead"]) ?? 3
            return .listCalendarEvents(daysAhead: days)

        case "create_calendar_event":
            guard let title = args["title"] as? String,
                  let startISO = args["startISO"] as? String else { return nil }
            let endISO = (args["endISO"] as? String) ?? ""
            let notes = args["notes"] as? String
            return .createCalendarEvent(title: title, startISO: startISO, endISO: endISO, notes: notes)

        case "check_mail":
            let limit = intVal(args["limit"]) ?? 10
            let unreadOnly = boolVal(args["unreadOnly"]) ?? false
            return .checkMail(limit: limit, unreadOnly: unreadOnly)

        case "send_mail":
            guard let to = args["to"] as? String,
                  let subject = args["subject"] as? String,
                  let body = args["body"] as? String else { return nil }
            let sendNow = boolVal(args["sendImmediately"]) ?? false
            return .sendMail(to: to, subject: subject, body: body, sendImmediately: sendNow)

        case "run_applescript":
            guard let script = args["script"] as? String else { return nil }
            return .runAppleScript(script: script)

        case "get_clipboard":
            return .getClipboard

        case "set_clipboard":
            guard let text = args["text"] as? String else { return nil }
            return .setClipboard(text: text)

        case "task_complete":
            let summary = (args["summary"] as? String) ?? "Task finished."
            return .complete(summary: summary)

        default:
            return nil
        }
    }

    public static func geminiFunctionDeclarations(mode: AssistantMode, allowShell: Bool = true) -> [[String: Any]] {
        // Read-only & overlay tools available in both Guide & Pilot modes
        var decls: [[String: Any]] = [
            [
                "name": "annotate_screen",
                "description": "Draws a visual highlight, circle, arrow, or callout on the user's screen using 0..1000 normalized center coordinates.",
                "parameters": [
                    "type": "OBJECT",
                    "properties": [
                        "kind": ["type": "STRING", "description": "One of: circle, highlightBox, arrow, cursorPulse, callout"],
                        "x": ["type": "NUMBER", "description": "Normalized X center (0..1000)"],
                        "y": ["type": "NUMBER", "description": "Normalized Y center (0..1000)"],
                        "width": ["type": "NUMBER", "description": "Normalized box width (default 90)"],
                        "height": ["type": "NUMBER", "description": "Normalized box height (default 55)"],
                        "targetX": ["type": "NUMBER", "description": "Arrow end X (0..1000)"],
                        "targetY": ["type": "NUMBER", "description": "Arrow end Y (0..1000)"],
                        "label": ["type": "STRING", "description": "Short callout text"],
                        "colorHex": ["type": "STRING", "description": "Hex color e.g. #38BDF8"]
                    ],
                    "required": ["kind", "x", "y"]
                ]
            ],
            [
                "name": "clear_annotations",
                "description": "Clears all visible screen overlay annotations.",
                "parameters": ["type": "OBJECT", "properties": [:] as [String: Any]]
            ],
            [
                "name": "read_file",
                "description": "Reads a local text or code file (supports ~ expansion).",
                "parameters": [
                    "type": "OBJECT",
                    "properties": [
                        "path": ["type": "STRING", "description": "File path e.g. ~/Desktop/notes.txt"],
                        "maxLines": ["type": "INTEGER", "description": "Maximum lines to read (default 200)"]
                    ],
                    "required": ["path"]
                ]
            ],
            [
                "name": "list_directory",
                "description": "Lists files and folders inside a directory (supports ~ expansion).",
                "parameters": [
                    "type": "OBJECT",
                    "properties": [
                        "path": ["type": "STRING", "description": "Directory path e.g. ~/Desktop or ~/Downloads"]
                    ],
                    "required": ["path"]
                ]
            ],
            [
                "name": "find_files",
                "description": "Searches for files on the Mac using Spotlight (mdfind).",
                "parameters": [
                    "type": "OBJECT",
                    "properties": [
                        "query": ["type": "STRING", "description": "Filename or Spotlight query"],
                        "directory": ["type": "STRING", "description": "Optional scope folder (defaults to ~)"]
                    ],
                    "required": ["query"]
                ]
            ],
            [
                "name": "list_calendar_events",
                "description": "Lists upcoming events from Apple Calendar.",
                "parameters": [
                    "type": "OBJECT",
                    "properties": [
                        "daysAhead": ["type": "INTEGER", "description": "Number of days ahead from today (default 3)"]
                    ]
                ]
            ],
            [
                "name": "check_mail",
                "description": "Checks recent or unread messages in Apple Mail inbox.",
                "parameters": [
                    "type": "OBJECT",
                    "properties": [
                        "limit": ["type": "INTEGER", "description": "Max emails to return (default 10)"],
                        "unreadOnly": ["type": "BOOLEAN", "description": "If true, only unread emails"]
                    ]
                ]
            ],
            [
                "name": "get_clipboard",
                "description": "Reads the current text from the macOS clipboard.",
                "parameters": ["type": "OBJECT", "properties": [:] as [String: Any]]
            ],
            [
                "name": "task_complete",
                "description": "Marks the current task complete with a concise final summary.",
                "parameters": [
                    "type": "OBJECT",
                    "properties": [
                        "summary": ["type": "STRING", "description": "Concise summary for the user"]
                    ],
                    "required": ["summary"]
                ]
            ]
        ]

        if mode == .pilot {
            decls.append(contentsOf: [
                [
                    "name": "write_file",
                    "description": "Creates or writes a file (code, text, markdown, script) on disk, creating parent directories automatically.",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": [
                            "path": ["type": "STRING", "description": "Destination file path e.g. ~/Desktop/hello.py"],
                            "content": ["type": "STRING", "description": "Full content to write"],
                            "append": ["type": "BOOLEAN", "description": "If true, appends instead of overwriting"]
                        ],
                        "required": ["path", "content"]
                    ]
                ],
                [
                    "name": "open_path",
                    "description": "Opens a local file, folder, or https URL in its default macOS app.",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": [
                            "target": ["type": "STRING", "description": "File path or URL"]
                        ],
                        "required": ["target"]
                    ]
                ],
                [
                    "name": "create_calendar_event",
                    "description": "Creates a new event in Apple Calendar.",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": [
                            "title": ["type": "STRING"],
                            "startISO": ["type": "STRING", "description": "ISO date-time e.g. 2026-12-15T15:00:00"],
                            "endISO": ["type": "STRING", "description": "Optional ISO end date-time (defaults to +1h)"],
                            "notes": ["type": "STRING"]
                        ],
                        "required": ["title", "startISO"]
                    ]
                ],
                [
                    "name": "send_mail",
                    "description": "Drafts or sends an email via Apple Mail.",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": [
                            "to": ["type": "STRING", "description": "Recipient email address"],
                            "subject": ["type": "STRING"],
                            "body": ["type": "STRING"],
                            "sendImmediately": ["type": "BOOLEAN", "description": "If false (recommended default), opens a visible draft; if true, sends immediately"]
                        ],
                        "required": ["to", "subject", "body"]
                    ]
                ],
                [
                    "name": "run_applescript",
                    "description": "Executes AppleScript to automate macOS apps (Finder, Notes, Reminders, Safari, Music, etc.).",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": [
                            "script": ["type": "STRING"]
                        ],
                        "required": ["script"]
                    ]
                ],
                [
                    "name": "set_clipboard",
                    "description": "Copies text into the macOS clipboard.",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": [
                            "text": ["type": "STRING"]
                        ],
                        "required": ["text"]
                    ]
                ],
                [
                    "name": "click",
                    "description": "Clicks the mouse at normalized coordinates (0..1000).",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": [
                            "x": ["type": "NUMBER"],
                            "y": ["type": "NUMBER"],
                            "button": ["type": "STRING", "description": "left, right, or center"],
                            "count": ["type": "INTEGER", "description": "1 for single click, 2 for double click"]
                        ],
                        "required": ["x", "y"]
                    ]
                ],
                [
                    "name": "move_cursor",
                    "description": "Moves the mouse cursor to normalized coordinates (0..1000).",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": ["x": ["type": "NUMBER"], "y": ["type": "NUMBER"]],
                        "required": ["x", "y"]
                    ]
                ],
                [
                    "name": "drag",
                    "description": "Drags from (fromX, fromY) to (toX, toY) in 0..1000 coordinates.",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": [
                            "fromX": ["type": "NUMBER"], "fromY": ["type": "NUMBER"],
                            "toX": ["type": "NUMBER"], "toY": ["type": "NUMBER"]
                        ],
                        "required": ["fromX", "fromY", "toX", "toY"]
                    ]
                ],
                [
                    "name": "scroll",
                    "description": "Scrolls at (x, y). Negative deltaY scrolls down, positive scrolls up.",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": [
                            "x": ["type": "NUMBER"], "y": ["type": "NUMBER"],
                            "deltaX": ["type": "INTEGER"], "deltaY": ["type": "INTEGER"]
                        ],
                        "required": ["deltaY"]
                    ]
                ],
                [
                    "name": "type_text",
                    "description": "Types literal text at the current focused cursor.",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": ["text": ["type": "STRING"]],
                        "required": ["text"]
                    ]
                ],
                [
                    "name": "press_key",
                    "description": "Presses a key or shortcut (e.g. key='c', modifiers=['cmd']).",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": [
                            "key": ["type": "STRING"],
                            "modifiers": ["type": "ARRAY", "items": ["type": "STRING"]]
                        ],
                        "required": ["key"]
                    ]
                ],
                [
                    "name": "open_application",
                    "description": "Launches or activates a macOS application by name (e.g. Safari, Notes, Terminal, Xcode, Visual Studio Code).",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": ["name": ["type": "STRING"]],
                        "required": ["name"]
                    ]
                ],
                [
                    "name": "wait",
                    "description": "Waits for UI animations or loading to settle.",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": ["seconds": ["type": "NUMBER"]],
                        "required": ["seconds"]
                    ]
                ]
            ])

            if allowShell {
                decls.append([
                    "name": "run_shell_command",
                    "description": "Runs a zsh shell command on the user's Mac (for running code, git, python, file management, builds, etc.).",
                    "parameters": [
                        "type": "OBJECT",
                        "properties": [
                            "command": ["type": "STRING"],
                            "workingDirectory": ["type": "STRING", "description": "Optional directory path (defaults to ~)"]
                        ],
                        "required": ["command"]
                    ]
                ])
            }
        }

        return decls
    }

    public static func openAITools(mode: AssistantMode, allowShell: Bool = true) -> [[String: Any]] {
        geminiFunctionDeclarations(mode: mode, allowShell: allowShell).map { decl in
            let name = decl["name"] as? String ?? ""
            let desc = decl["description"] as? String ?? ""
            let params = lowercasedSchema(decl["parameters"] as? [String: Any] ?? [:])
            return [
                "type": "function",
                "function": [
                    "name": name,
                    "description": desc,
                    "parameters": params
                ]
            ]
        }
    }

    public static func claudeTools(mode: AssistantMode, allowShell: Bool = true) -> [[String: Any]] {
        geminiFunctionDeclarations(mode: mode, allowShell: allowShell).map { decl in
            let name = decl["name"] as? String ?? ""
            let desc = decl["description"] as? String ?? ""
            let params = lowercasedSchema(decl["parameters"] as? [String: Any] ?? [:])
            return [
                "name": name,
                "description": desc,
                "input_schema": params
            ]
        }
    }

    private static func lowercasedSchema(_ dict: [String: Any]) -> [String: Any] {
        var copy: [String: Any] = [:]
        for (k, v) in dict {
            if k == "type", let s = v as? String {
                copy[k] = s.lowercased()
            } else if let sub = v as? [String: Any] {
                copy[k] = lowercasedSchema(sub)
            } else {
                copy[k] = v
            }
        }
        return copy
    }

    private static func doubleVal(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s) }
        return nil
    }

    private static func intVal(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let d = raw as? Double { return Int(d.rounded()) }
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    private static func boolVal(_ raw: Any?) -> Bool? {
        if let b = raw as? Bool { return b }
        if let n = raw as? NSNumber { return n.boolValue }
        if let s = raw as? String {
            return ["true", "1", "yes"].contains(s.lowercased())
        }
        return nil
    }
}
