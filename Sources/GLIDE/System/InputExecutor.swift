import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

public enum InputExecutorError: LocalizedError {
    case accessibilityPermissionDenied
    case unsupportedKey(String)
    case applicationNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .accessibilityPermissionDenied:
            return "Accessibility permission is required to control mouse and keyboard. Enable GLIDE in System Settings → Privacy & Security → Accessibility."
        case let .unsupportedKey(key):
            return "Unsupported key name: \(key)"
        case let .applicationNotFound(name):
            return "Could not find macOS application named \"\(name)\"."
        }
    }
}

public final class InputExecutor: @unchecked Sendable {
    public static let syntheticEventTag: Int64 = 0x474C4944 // "GLID"

    private let source = CGEventSource(stateID: .hidSystemState)

    public init() {}

    public func execute(_ action: ComputerAction, displayBounds: CGRect) async throws {
        if action.usesPhysicalPointer {
            guard AXIsProcessTrusted() else {
                throw InputExecutorError.accessibilityPermissionDenied
            }
        }

        switch action {
        case let .click(x, y, button, count):
            let point = CoordinateMapper.toCGPoint(normX: x, normY: y, displayBounds: displayBounds)
            try performClick(at: point, button: button, clickCount: max(1, count))

        case let .move(x, y):
            let point = CoordinateMapper.toCGPoint(normX: x, normY: y, displayBounds: displayBounds)
            postMouse(type: .mouseMoved, point: point, button: .left)

        case let .drag(fromX, fromY, toX, toY):
            let start = CoordinateMapper.toCGPoint(normX: fromX, normY: fromY, displayBounds: displayBounds)
            let end = CoordinateMapper.toCGPoint(normX: toX, normY: toY, displayBounds: displayBounds)
            try await performDrag(from: start, to: end)

        case let .scroll(x, y, deltaX, deltaY):
            let point = CoordinateMapper.toCGPoint(normX: x, normY: y, displayBounds: displayBounds)
            postMouse(type: .mouseMoved, point: point, button: .left)
            usleep(20_000)
            if let event = CGEvent(
                scrollWheelEvent2Source: source,
                units: .pixel,
                wheelCount: 2,
                wheel1: Int32(deltaY),
                wheel2: Int32(deltaX),
                wheel3: 0
            ) {
                event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
                event.post(tap: .cghidEventTap)
            }

        case let .typeText(text):
            try await performTypeText(text)

        case let .pressKey(key, modifiers):
            try performKeyPress(key: key, modifiers: modifiers)

        case let .openApplication(name):
            try await openApp(named: name)

        case let .wait(seconds):
            let clamped = min(max(seconds, 0.05), 10.0)
            try await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))

        default:
            break
        }
    }

    private func performClick(at point: CGPoint, button: MouseButtonType, clickCount: Int) throws {
        let (downType, upType, cgButton): (CGEventType, CGEventType, CGMouseButton) = {
            switch button {
            case .left: return (.leftMouseDown, .leftMouseUp, .left)
            case .right: return (.rightMouseDown, .rightMouseUp, .right)
            case .center: return (.otherMouseDown, .otherMouseUp, .center)
            }
        }()

        postMouse(type: .mouseMoved, point: point, button: cgButton)
        usleep(30_000)

        for i in 1...clickCount {
            postMouse(type: downType, point: point, button: cgButton, clickState: Int64(i))
            usleep(25_000)
            postMouse(type: upType, point: point, button: cgButton, clickState: Int64(i))
            if i < clickCount {
                usleep(45_000)
            }
        }
    }

    private func performDrag(from start: CGPoint, to end: CGPoint) async throws {
        postMouse(type: .mouseMoved, point: start, button: .left)
        usleep(30_000)
        postMouse(type: .leftMouseDown, point: start, button: .left, clickState: 1)

        let steps = 16
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let p = CGPoint(
                x: start.x + (end.x - start.x) * t,
                y: start.y + (end.y - start.y) * t
            )
            postMouse(type: .leftMouseDragged, point: p, button: .left)
            try await Task.sleep(nanoseconds: 12_000_000)
        }
        postMouse(type: .leftMouseUp, point: end, button: .left, clickState: 1)
    }

    private func postMouse(type: CGEventType, point: CGPoint, button: CGMouseButton, clickState: Int64 = 1) {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button) else {
            return
        }
        event.setIntegerValueField(.mouseEventClickState, value: clickState)
        event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        event.post(tap: .cghidEventTap)
    }

    private func performTypeText(_ text: String) async throws {
        for scalar in text.utf16 {
            if scalar == 10 || scalar == 13 {
                try performKeyPress(key: "return", modifiers: [])
                continue
            }
            var char = scalar
            if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
                down.keyboardSetUnicodeString(stringLength: 1, unicodeString: &char)
                up.keyboardSetUnicodeString(stringLength: 1, unicodeString: &char)
                down.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
                up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
            try await Task.sleep(nanoseconds: 6_000_000)
        }
    }

    private func performKeyPress(key: String, modifiers: [String]) throws {
        let lowerKey = key.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard let keyCode = Self.keyCodeMap[lowerKey] else {
            throw InputExecutorError.unsupportedKey(key)
        }

        var flags: CGEventFlags = []
        for mod in modifiers {
            switch mod.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
            case "cmd", "command", "meta", "super":
                flags.insert(.maskCommand)
            case "shift":
                flags.insert(.maskShift)
            case "alt", "opt", "option":
                flags.insert(.maskAlternate)
            case "ctrl", "control":
                flags.insert(.maskControl)
            case "fn":
                flags.insert(.maskSecondaryFn)
            default:
                break
            }
        }

        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        down.post(tap: .cghidEventTap)
        usleep(20_000)
        up.post(tap: .cghidEventTap)
    }

    private func openApp(named name: String) async throws {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidatePaths = [
            "/Applications/\(clean).app",
            "/System/Applications/\(clean).app",
            "/System/Applications/Utilities/\(clean).app",
            "\(NSHomeDirectory())/Applications/\(clean).app"
        ]

        let appURL: URL?
        if let foundPath = candidatePaths.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            appURL = URL(fileURLWithPath: foundPath)
        } else if let byBundle = NSWorkspace.shared.urlForApplication(withBundleIdentifier: clean) {
            appURL = byBundle
        } else {
            // Fallback search in /Applications case-insensitively
            let appsDir = URL(fileURLWithPath: "/Applications")
            let contents = (try? FileManager.default.contentsOfDirectory(at: appsDir, includingPropertiesForKeys: nil)) ?? []
            appURL = contents.first {
                $0.pathExtension == "app" &&
                $0.deletingPathExtension().lastPathComponent.localizedCaseInsensitiveContains(clean)
            }
        }

        guard let url = appURL else {
            throw InputExecutorError.applicationNotFound(name)
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    private static let keyCodeMap: [String: CGKeyCode] = [
        "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07,
        "c": 0x08, "v": 0x09, "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10,
        "t": 0x11, "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "=": 0x18,
        "9": 0x19, "7": 0x1A, "-": 0x1B, "8": 0x1C, "0": 0x1D, "]": 0x1E, "o": 0x1F, "u": 0x20,
        "[": 0x21, "i": 0x22, "p": 0x23, "l": 0x25, "j": 0x26, "'": 0x27, "k": 0x28, ";": 0x29,
        "\\": 0x2A, ",": 0x2B, "/": 0x2C, "n": 0x2D, "m": 0x2E, ".": 0x2F, "`": 0x32,
        "return": 0x24, "enter": 0x24, "tab": 0x30, "space": 0x31, "delete": 0x33, "backspace": 0x33,
        "escape": 0x35, "esc": 0x35, "forwarddelete": 0x75,
        "left": 0x7B, "right": 0x7C, "down": 0x7D, "up": 0x7E,
        "home": 0x73, "end": 0x77, "pageup": 0x74, "pagedown": 0x79,
        "f1": 0x7A, "f2": 0x78, "f3": 0x63, "f4": 0x76, "f5": 0x60, "f6": 0x61,
        "f7": 0x62, "f8": 0x64, "f9": 0x65, "f10": 0x6D, "f11": 0x67, "f12": 0x6F
    ]
}
