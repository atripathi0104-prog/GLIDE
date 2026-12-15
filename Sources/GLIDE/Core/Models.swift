import Foundation
import CoreGraphics

public enum AssistantMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case guide = "Guide"
    case pilot = "Pilot"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .guide:
            return "Read-only assistant & visual screen overlays"
        case .pilot:
            return "Full Mac control: files, code, calendar, email & GUI"
        }
    }
}

public enum ProviderKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case gemini = "Google Gemini"
    case openAI = "OpenAI"
    case claude = "Anthropic Claude"
    case openAICompatible = "Custom / Local (OpenAI API)"

    public var id: String { rawValue }

    public var defaultTextModel: String {
        switch self {
        case .gemini: return "gemini-2.5-flash"
        case .openAI: return "gpt-4.1"
        case .claude: return "claude-sonnet-4-20250514"
        case .openAICompatible: return "qwen2.5-vl"
        }
    }

    public var defaultLiveModel: String {
        switch self {
        case .gemini: return "gemini-2.5-flash-native-audio-preview-12-2025"
        case .openAI: return "gpt-realtime"
        case .claude, .openAICompatible: return ""
        }
    }

    public var supportsLiveAudio: Bool {
        self == .gemini || self == .openAI
    }
}

public enum MouseButtonType: String, Codable, Sendable {
    case left
    case right
    case center
}

public enum AnnotationKind: String, Codable, Sendable {
    case highlightBox
    case circle
    case arrow
    case cursorPulse
    case callout
}

public struct OverlayAnnotation: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: AnnotationKind
    /// Normalized coordinates on a 0...1000 grid from top-left of the captured display.
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
    public let targetX: Double?
    public let targetY: Double?
    public let label: String?
    public let colorHex: String
    public let createdAt: Date
    public let duration: TimeInterval

    public init(
        id: UUID = UUID(),
        kind: AnnotationKind,
        x: Double,
        y: Double,
        width: Double = 80,
        height: Double = 50,
        targetX: Double? = nil,
        targetY: Double? = nil,
        label: String? = nil,
        colorHex: String = "#38BDF8",
        createdAt: Date = Date(),
        duration: TimeInterval = 8.0
    ) {
        self.id = id
        self.kind = kind
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.targetX = targetX
        self.targetY = targetY
        self.label = label
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.duration = duration
    }
}

public enum ComputerAction: Equatable, Sendable {
    // GUI / Mouse / Keyboard
    case click(x: Double, y: Double, button: MouseButtonType, count: Int)
    case move(x: Double, y: Double)
    case drag(fromX: Double, fromY: Double, toX: Double, toY: Double)
    case scroll(x: Double, y: Double, deltaX: Int, deltaY: Int)
    case typeText(text: String)
    case pressKey(key: String, modifiers: [String])
    case openApplication(name: String)
    case wait(seconds: Double)

    // Visual Overlays
    case annotate(OverlayAnnotation)
    case clearAnnotations

    // Files, Code & Terminal
    case readFile(path: String, maxLines: Int)
    case writeFile(path: String, content: String, append: Bool)
    case listDirectory(path: String)
    case findFiles(query: String, directory: String?)
    case openPath(target: String)
    case runShell(command: String, workingDirectory: String?)

    // macOS Productivity (Calendar, Mail, AppleScript, Clipboard)
    case listCalendarEvents(daysAhead: Int)
    case createCalendarEvent(title: String, startISO: String, endISO: String, notes: String?)
    case checkMail(limit: Int, unreadOnly: Bool)
    case sendMail(to: String, subject: String, body: String, sendImmediately: Bool)
    case runAppleScript(script: String)
    case getClipboard
    case setClipboard(text: String)

    // Lifecycle
    case complete(summary: String)

    /// True if this action modifies UI, writes files, runs commands, or creates/sends data.
    public var isMutatingInput: Bool {
        switch self {
        case .click, .move, .drag, .scroll, .typeText, .pressKey, .openApplication,
             .writeFile, .openPath, .runShell, .createCalendarEvent, .sendMail,
             .runAppleScript, .setClipboard:
            return true
        case .wait, .annotate, .clearAnnotations, .readFile, .listDirectory, .findFiles,
             .listCalendarEvents, .checkMail, .getClipboard, .complete:
            return false
        }
    }

    /// True if this action moves the physical mouse/keyboard cursor via CGEvent.
    public var usesPhysicalPointer: Bool {
        switch self {
        case .click, .move, .drag, .scroll, .typeText, .pressKey:
            return true
        default:
            return false
        }
    }

    /// Actions that prompt for confirmation when `confirmSensitiveActions` is enabled.
    public var requiresConfirmation: Bool {
        switch self {
        case .runShell, .runAppleScript:
            return true
        case let .sendMail(_, _, _, sendImmediately):
            return sendImmediately
        default:
            return false
        }
    }

    public var iconName: String {
        switch self {
        case .click, .move, .drag, .scroll: return "cursorarrow.click"
        case .typeText, .pressKey: return "keyboard"
        case .openApplication, .openPath: return "arrow.up.forward.app"
        case .wait: return "clock"
        case .annotate, .clearAnnotations: return "sparkles"
        case .readFile, .listDirectory, .findFiles: return "doc.text.magnifyingglass"
        case .writeFile: return "square.and.pencil"
        case .runShell: return "terminal"
        case .listCalendarEvents, .createCalendarEvent: return "calendar"
        case .checkMail, .sendMail: return "envelope"
        case .runAppleScript: return "applescript"
        case .getClipboard, .setClipboard: return "doc.on.clipboard"
        case .complete: return "checkmark.seal.fill"
        }
    }

    public var humanSummary: String {
        switch self {
        case let .click(x, y, button, count):
            let prefix = count > 1 ? "Double-click" : (button == .right ? "Right-click" : "Click")
            return "\(prefix) at (\(Int(x)), \(Int(y)))"
        case let .move(x, y):
            return "Move cursor to (\(Int(x)), \(Int(y)))"
        case let .drag(fx, fy, tx, ty):
            return "Drag (\(Int(fx)), \(Int(fy))) → (\(Int(tx)), \(Int(ty)))"
        case let .scroll(x, y, dx, dy):
            return "Scroll (\(dx), \(dy)) at (\(Int(x)), \(Int(y)))"
        case let .typeText(text):
            let preview = text.count > 32 ? String(text.prefix(32)) + "…" : text
            return "Type \"\(preview)\""
        case let .pressKey(key, modifiers):
            let combo = (modifiers + [key]).joined(separator: "+")
            return "Press \(combo)"
        case let .openApplication(name):
            return "Open \(name)"
        case let .wait(seconds):
            return String(format: "Wait %.1fs", seconds)
        case let .annotate(annotation):
            return "Highlight: \(annotation.label ?? annotation.kind.rawValue)"
        case .clearAnnotations:
            return "Clear screen overlays"
        case let .readFile(path, _):
            return "Read file \((path as NSString).lastPathComponent)"
        case let .writeFile(path, _, append):
            return "\(append ? "Append to" : "Write") \((path as NSString).lastPathComponent)"
        case let .listDirectory(path):
            return "List folder \((path as NSString).lastPathComponent)"
        case let .findFiles(query, _):
            return "Find files matching \"\(query)\""
        case let .openPath(target):
            return "Open \((target as NSString).lastPathComponent)"
        case let .runShell(command, _):
            let preview = command.count > 44 ? String(command.prefix(44)) + "…" : command
            return "Run shell: \(preview)"
        case let .listCalendarEvents(daysAhead):
            return "Check calendar (next \(daysAhead)d)"
        case let .createCalendarEvent(title, _, _, _):
            return "Create event: \(title)"
        case let .checkMail(_, unreadOnly):
            return unreadOnly ? "Check unread Mail" : "Check recent Mail"
        case let .sendMail(to, subject, _, sendImmediately):
            return sendImmediately ? "Send email to \(to): \(subject)" : "Draft email to \(to): \(subject)"
        case .runAppleScript:
            return "Run AppleScript automation"
        case .getClipboard:
            return "Read clipboard"
        case .setClipboard:
            return "Copy text to clipboard"
        case let .complete(summary):
            return summary
        }
    }
}

public struct LogEntry: Identifiable, Equatable, Sendable {
    public enum Role: String, Sendable {
        case user
        case assistant
        case action
        case system
        case error
    }

    public let id: UUID
    public let role: Role
    public let text: String
    public let detail: String?
    public let iconName: String?
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        detail: String? = nil,
        iconName: String? = nil,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.detail = detail
        self.iconName = iconName
        self.timestamp = timestamp
    }
}

/// Converts normalized 0...1000 coordinates (top-left origin) to macOS Quartz/CGEvent coordinates
/// (top-left global display origin) and SwiftUI/AppKit overlay coordinates (top-left of overlay view).
public struct CoordinateMapper: Sendable {
    public static let gridMax: Double = 1000.0

    public static func clampNormalized(_ value: Double) -> Double {
        min(max(value, 0.0), gridMax)
    }

    /// Maps normalized (0...1000) coordinates to global CGEvent display points (top-left origin).
    public static func toCGPoint(normX: Double, normY: Double, displayBounds: CGRect) -> CGPoint {
        let nx = clampNormalized(normX) / gridMax
        let ny = clampNormalized(normY) / gridMax
        return CGPoint(
            x: displayBounds.origin.x + nx * displayBounds.width,
            y: displayBounds.origin.y + ny * displayBounds.height
        )
    }

    /// Maps normalized (0...1000) coordinates to local top-left view coordinates for SwiftUI Canvas.
    public static func toViewPoint(normX: Double, normY: Double, canvasSize: CGSize) -> CGPoint {
        let nx = clampNormalized(normX) / gridMax
        let ny = clampNormalized(normY) / gridMax
        return CGPoint(
            x: nx * canvasSize.width,
            y: ny * canvasSize.height
        )
    }

    public static func toViewRect(
        normX: Double,
        normY: Double,
        normWidth: Double,
        normHeight: Double,
        canvasSize: CGSize
    ) -> CGRect {
        let nx = clampNormalized(normX) / gridMax
        let ny = clampNormalized(normY) / gridMax
        let nw = min(max(normWidth, 4.0), gridMax) / gridMax
        let nh = min(max(normHeight, 4.0), gridMax) / gridMax
        return CGRect(
            x: nx * canvasSize.width,
            y: ny * canvasSize.height,
            width: nw * canvasSize.width,
            height: nh * canvasSize.height
        )
    }
}
