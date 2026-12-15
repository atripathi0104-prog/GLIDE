import Foundation
import AppKit
import ApplicationServices

public struct UIElementSummary: Sendable {
    public let role: String
    public let label: String
    public let normX: Int
    public let normY: Int
    public let normW: Int
    public let normH: Int

    public var formattedLine: String {
        "- [\(role)] \"\(label)\" @ (\(normX), \(normY), \(normW)x\(normH))"
    }
}

public enum AccessibilityInspector {
    /// Collects a compact summary of the frontmost app and its interactive UI elements mapped to 0...1000.
    public static func snapshot(displayBounds: CGRect, maxElements: Int = 45) -> String {
        guard AXIsProcessTrusted() else {
            return "Accessibility permission not granted; relying on vision only."
        }

        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return "No frontmost application detected."
        }

        let appName = frontApp.localizedName ?? "Unknown"
        let bundleID = frontApp.bundleIdentifier ?? ""
        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)

        var lines: [String] = ["Frontmost App: \(appName) (\(bundleID))"]

        var focusedWindow: AnyObject?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedWindow) == .success,
           let windowEl = focusedWindow {
            let axWindow = windowEl as! AXUIElement
            if let title = stringAttribute(axWindow, kAXTitleAttribute as CFString) {
                lines.append("Focused Window: \"\(title)\"")
            }

            var collected: [UIElementSummary] = []
            traverse(element: axWindow, displayBounds: displayBounds, depth: 0, maxDepth: 6, limit: maxElements, into: &collected)
            if !collected.isEmpty {
                lines.append("Interactive Elements (0..1000 normalized center/size):")
                lines.append(contentsOf: collected.map(\.formattedLine))
            }
        }

        return lines.joined(separator: "\n")
    }

    private static let interestingRoles: Set<String> = [
        "AXButton", "AXTextField", "AXTextArea", "AXSearchField", "AXCheckBox",
        "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXLink", "AXTab",
        "AXMenuItem", "AXComboBox", "AXSlider", "AXStaticText"
    ]

    private static func traverse(
        element: AXUIElement,
        displayBounds: CGRect,
        depth: Int,
        maxDepth: Int,
        limit: Int,
        into results: inout [UIElementSummary]
    ) {
        guard depth <= maxDepth, results.count < limit else { return }

        let role = stringAttribute(element, kAXRoleAttribute as CFString) ?? ""
        if interestingRoles.contains(role),
           let frame = frameAttribute(element),
           frame.width > 2, frame.height > 2,
           displayBounds.intersects(frame) {
            let label = bestLabel(for: element)
            if !label.isEmpty || role != "AXStaticText" {
                let centerX = ((frame.midX - displayBounds.origin.x) / max(1, displayBounds.width)) * 1000.0
                let centerY = ((frame.midY - displayBounds.origin.y) / max(1, displayBounds.height)) * 1000.0
                let normW = (frame.width / max(1, displayBounds.width)) * 1000.0
                let normH = (frame.height / max(1, displayBounds.height)) * 1000.0

                let clippedLabel = label.count > 48 ? String(label.prefix(48)) + "…" : label
                results.append(UIElementSummary(
                    role: role.replacingOccurrences(of: "AX", with: ""),
                    label: clippedLabel.isEmpty ? "(unlabeled)" : clippedLabel,
                    normX: Int(CoordinateMapper.clampNormalized(centerX).rounded()),
                    normY: Int(CoordinateMapper.clampNormalized(centerY).rounded()),
                    normW: max(1, Int(normW.rounded())),
                    normH: max(1, Int(normH.rounded()))
                ))
            }
        }

        var childrenValue: AnyObject?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue) == .success,
           let children = childrenValue as? [AXUIElement] {
            for child in children.prefix(60) {
                if results.count >= limit { break }
                traverse(element: child, displayBounds: displayBounds, depth: depth + 1, maxDepth: maxDepth, limit: limit, into: &results)
            }
        }
    }

    private static func bestLabel(for element: AXUIElement) -> String {
        for attr in [
            kAXTitleAttribute as CFString,
            kAXDescriptionAttribute as CFString,
            kAXPlaceholderValueAttribute as CFString,
            kAXValueAttribute as CFString
        ] {
            if let value = stringAttribute(element, attr)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value.replacingOccurrences(of: "\n", with: " ")
            }
        }
        return ""
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    private static func frameAttribute(_ element: AXUIElement) -> CGRect? {
        var posValue: AnyObject?
        var sizeValue: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success else {
            return nil
        }

        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posValue as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: point, size: size)
    }
}
