import SwiftUI
import AppKit
import Combine
import GLIDECore

@main
struct GLIDEApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var controller = GlideController.shared
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var appState = AppState.shared

    var body: some Scene {
        MenuBarExtra("GLIDE", systemImage: controller.isLiveConnected ? "waveform.circle.fill" : "paperplane.fill") {
            MenuBarContent(controller: controller, settings: settings, appState: appState)
        }
    }
}

struct MenuBarContent: View {
    @ObservedObject var controller: GlideController
    @ObservedObject var settings: AppSettings
    @ObservedObject var appState: AppState

    var body: some View {
        if !settings.hasCompletedOnboarding {
            Button("Complete Setup…") {
                appState.showOnboarding = true
                NSApp.activate(ignoringOtherApps: true)
            }
            Divider()
            Button("Quit GLIDE") {
                NSApplication.shared.terminate(nil)
            }
        } else {
            Button(controller.isLiveConnected ? "Stop Voice (⌃Space)" : "Start Voice (⌃Space)") {
                controller.toggleLiveSession()
            }
            Button(controller.isHUDVisible ? "Hide Command Deck" : "Show Command Deck") {
                controller.toggleHUD()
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
    private var onboardingWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        AppState.shared.$showOnboarding
            .sink { [weak self] show in
                if show {
                    self?.showOnboardingWindow()
                } else {
                    self?.onboardingWindow?.close()
                    self?.onboardingWindow = nil
                }
            }
            .store(in: &cancellables)
    }

    private func showOnboardingWindow() {
        onboardingWindow?.close()
        onboardingWindow = nil

        let hosting = NSHostingController(rootView: OnboardingView())
        let window = NSWindow(contentViewController: hosting)
        window.title = "GLIDE Setup"
        window.styleMask = [.titled, .closable, .resizable]
        window.isReleasedWhenClosed = false
        window.center()
        window.setContentSize(NSSize(width: 720, height: 560))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow = window
    }
}
