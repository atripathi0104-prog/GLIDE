import Foundation
import AppKit
import CoreGraphics

/// Monitors global Escape double-tap and physical user mouse movement to yield control safely.
public final class SafetyMonitor: @unchecked Sendable {
    public var onEmergencyStop: (@Sendable () -> Void)?
    public var onPhysicalMouseOverride: (@Sendable () -> Void)?

    public var isPilotActive: Bool = false
    public var pauseOnMouseMove: Bool = true

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var globalKeyMonitor: Any?
    private var lastEscapeTime: Date = .distantPast
    private var lastMouseLocation: CGPoint?

    public init() {}

    deinit {
        stop()
    }

    public func start() {
        stop()

        // Fallback global NSEvent monitor for Escape double-press (works in AppKit even without CGEvent tap)
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.handleEscapePress()
            }
        }

        // CGEvent tap lets us distinguish synthetic GLIDE mouse events from physical user mouse movement
        let mask: CGEventMask = (1 << CGEventType.mouseMoved.rawValue) | (1 << CGEventType.keyDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        if let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<SafetyMonitor>.fromOpaque(userInfo).takeUnretainedValue()
                monitor.handleCGEvent(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) {
            eventTap = tap
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    public func stop() {
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            self.runLoopSource = nil
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            self.eventTap = nil
        }
        lastMouseLocation = nil
    }

    private func handleCGEvent(type: CGEventType, event: CGEvent) {
        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            if keyCode == 53 {
                handleEscapePress()
            }
            return
        }

        if type == .mouseMoved, isPilotActive, pauseOnMouseMove {
            let tag = event.getIntegerValueField(.eventSourceUserData)
            if tag == InputExecutor.syntheticEventTag {
                lastMouseLocation = event.location
                return
            }

            let loc = event.location
            if let prev = lastMouseLocation {
                let dist = hypot(loc.x - prev.x, loc.y - prev.y)
                if dist > 16 {
                    lastMouseLocation = loc
                    onPhysicalMouseOverride?()
                }
            } else {
                lastMouseLocation = loc
            }
        }
    }

    private func handleEscapePress() {
        let now = Date()
        if now.timeIntervalSince(lastEscapeTime) <= 0.65 {
            lastEscapeTime = .distantPast
            onEmergencyStop?()
        } else {
            lastEscapeTime = now
        }
    }
}
