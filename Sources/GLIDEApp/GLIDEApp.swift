import SwiftUI
import AppKit
import GLIDECore

@main
struct GLIDEApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var controller = GlideController.shared
    @ObservedObject private var settings = AppSettings.shared

    var body: some Scene {
        MenuBarExtra("GLIDE", systemImage: controller.isLiveConnected ? "waveform.circle.fill" : "paperplane.fill") {
            Button(controller.isHUDVisible ? "Hide HUD (⌃Space)" : "Show HUD (⌃Space)") {
                controller.toggleHUD()
            }
            Button(controller.isLiveConnected ? "Stop Live Voice" : "Start Live Voice") {
                controller.toggleLiveSession()
            }
            Divider()
            Picker("Mode", selection: $settings.mode) {
                ForEach(AssistantMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            Divider()
            Button("Settings & API Keys…") {
                controller.openSettings()
            }
            Button("Emergency Stop (Esc ×2)") {
                controller.stopAll(reason: "Stopped from menu bar.")
            }
            Divider()
            Button("Quit GLIDE") {
                controller.stopAll()
                NSApplication.shared.terminate(nil)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        GlideController.shared.showHUD()
    }
}
