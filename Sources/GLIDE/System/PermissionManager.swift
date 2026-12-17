import Foundation
import AppKit
import AVFoundation
import ApplicationServices
import CoreGraphics
import EventKit
import ScreenCaptureKit
import Speech

@MainActor
public final class PermissionManager: ObservableObject {
    public static let shared = PermissionManager()

    @Published public private(set) var hasScreenRecording: Bool = false
    @Published public private(set) var hasAccessibility: Bool = false
    @Published public private(set) var hasMicrophone: Bool = false
    @Published public private(set) var hasSpeechRecognition: Bool = false
    @Published public private(set) var hasCamera: Bool = false
    @Published public private(set) var hasCalendar: Bool = false
    @Published public private(set) var hasFoldersAccess: Bool = false
    @Published public private(set) var hasAutomationAccess: Bool = false
    @Published public private(set) var statusMessage: String = ""

    private let eventStore = EKEventStore()

    private init() {
        refresh()
    }

    public func refresh() {
        let preflight = CGPreflightScreenCaptureAccess()
        hasScreenRecording = preflight
        hasAccessibility = AXIsProcessTrusted()
        hasMicrophone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        hasSpeechRecognition = SFSpeechRecognizer.authorizationStatus() == .authorized
        hasCamera = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        hasCalendar = EKEventStore.authorizationStatus(for: .event) == .fullAccess

        Task {
            await verifyScreenCaptureLive()
        }
    }

    /// Ground-truth check using ScreenCaptureKit because CGPreflightScreenCaptureAccess can lag on macOS.
    public func verifyScreenCaptureLive() async {
        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            hasScreenRecording = true
        } catch {
            hasScreenRecording = false
            statusMessage = "Screen Recording check failed: \(error.localizedDescription)"
        }
    }

    public func requestScreenRecording() {
        let granted = CGRequestScreenCaptureAccess()
        hasScreenRecording = granted
        Task {
            await verifyScreenCaptureLive()
            if !hasScreenRecording {
                openPrivacyPane("Privacy_ScreenCapture")
            }
        }
    }

    public func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refresh()
    }

    public func requestMicrophone() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        hasMicrophone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    public func requestSpeechRecognition() async -> Bool {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current == .authorized {
            hasSpeechRecognition = true
            return true
        }
        if current == .denied || current == .restricted {
            hasSpeechRecognition = false
            statusMessage = "Speech Recognition is off. Enable GLIDE under Privacy & Security → Speech Recognition."
            return false
        }
        let granted: Bool = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        hasSpeechRecognition = granted
        return granted
    }

    public func requestCamera() async {
        _ = await AVCaptureDevice.requestAccess(for: .video)
        hasCamera = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    }

    public func requestCalendar() async -> Bool {
        let granted = (try? await eventStore.requestFullAccessToEvents()) ?? false
        hasCalendar = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        return granted
    }

    public func requestFolderAccess() async {
        let folders = ["Desktop", "Documents", "Downloads"].map {
            (NSHomeDirectory() as NSString).appendingPathComponent($0)
        }
        let allAccessible: Bool = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var ok = true
                for path in folders {
                    if (try? FileManager.default.contentsOfDirectory(atPath: path)) == nil {
                        ok = false
                    }
                }
                continuation.resume(returning: ok)
            }
        }
        hasFoldersAccess = allAccessible
        statusMessage = allAccessible
            ? "Desktop, Documents, and Downloads folders are accessible."
            : "Enable GLIDE under Privacy & Security → Files and Folders (or Full Disk Access)."
    }

    public func requestAutomation() async {
        let scripts = [
            ("Finder", "tell application \"Finder\" to get name"),
            ("System Events", "tell application \"System Events\" to get name"),
            ("Notes", "tell application \"Notes\" to get name"),
            ("Mail", "tell application \"Mail\" to get name")
        ]

        let results: [String] = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var summary: [String] = []
                for (appName, source) in scripts {
                    var errDict: NSDictionary?
                    let script = NSAppleScript(source: source)
                    _ = script?.executeAndReturnError(&errDict)
                    if let err = errDict, let num = err[NSAppleScript.errorNumber] as? Int {
                        if num == -1743 {
                            summary.append("\(appName): denied")
                        } else {
                            summary.append("\(appName): ok")
                        }
                    } else {
                        summary.append("\(appName): ok")
                    }
                }
                continuation.resume(returning: summary)
            }
        }

        hasAutomationAccess = results.contains { $0.hasSuffix("ok") }
        statusMessage = "Automation: " + results.joined(separator: ", ")
    }

    public func requestAllPermissions() async {
        statusMessage = "Requesting permissions…"
        _ = CGRequestScreenCaptureAccess()
        requestAccessibility()
        await requestMicrophone()
        _ = await requestSpeechRecognition()
        await requestCamera()
        _ = await requestCalendar()
        await requestFolderAccess()
        await requestAutomation()
        await verifyScreenCaptureLive()
        refresh()
    }

    /// Clears stale macOS TCC entries (e.g. from older ad-hoc builds) and relaunches GLIDE cleanly.
    public func resetStalePermissionsAndRelaunch() {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.glide-oss.GLIDE"
        let bundleURL = Bundle.main.bundleURL

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        proc.arguments = ["reset", "All", bundleID]
        try? proc.run()
        proc.waitUntilExit()

        if bundleURL.pathExtension == "app" {
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "sleep 0.6 && open -n \"\(bundleURL.path)\""]
            try? relaunch.run()
            NSApplication.shared.terminate(nil)
        } else {
            statusMessage = "Reset TCC permissions for \(bundleID). Please relaunch GLIDE.app."
        }
    }

    public func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
