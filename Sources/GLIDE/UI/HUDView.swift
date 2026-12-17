import SwiftUI
import AppKit

public struct HUDView: View {
    @ObservedObject var controller: GlideController
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: PermissionManager

    public init(controller: GlideController) {
        self.controller = controller
        self.settings = controller.settings
        self.permissions = controller.permissions
    }

    private let quickPrompts: [(icon: String, title: String, prompt: String)] = [
        ("calendar", "Today's Calendar", "Check my Apple Calendar for today and upcoming events."),
        ("envelope.badge", "Unread Email", "Check unread emails in Apple Mail and summarize them."),
        ("terminal", "Write & Run Code", "Create a Python script on my Desktop and run it."),
        ("sparkles", "Highlight UI", "Look at my screen and highlight useful controls.")
    ]

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            if settings.activeAPIKey.isEmpty && settings.selectedProvider != .openAICompatible {
                apiKeyBanner
            }

            if let pending = controller.pendingConfirmation {
                confirmationCard(pending)
            }

            conversationFeed

            inputDock
        }
        .padding(20)
        .frame(minWidth: 620, minHeight: 420)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.glideBackground)
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.glaceSurfaceTop,
                                Color.glaceSurfaceBottom
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.glideBorder, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.35), radius: 24, x: 0, y: 12)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 14) {
            // GLIDE brand mark
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.glideAccent, Color.glaceSecondary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 36, height: 36)
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("GLIDE")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.glideText)
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 7, height: 7)
                    Text(statusLabel)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.glideTextMuted)
                }
            }

            Spacer(minLength: 12)

            // Mode picker
            Picker("Mode", selection: $settings.mode) {
                ForEach(AssistantMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 140)
            .help(settings.mode.subtitle)

            // Provider selector
            Menu {
                ForEach(ProviderKind.allCases) { provider in
                    Button {
                        settings.selectedProvider = provider
                    } label: {
                        HStack {
                            Text(provider.rawValue)
                            if settings.selectedProvider == provider {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                Divider()
                Button("Configure Keys & Models…") {
                    controller.openSettings()
                }
            } label: {
                HStack(spacing: 6) {
                    Text(shortProviderName)
                        .font(.system(size: 12, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10))
                }
                .foregroundStyle(Color.glideText)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.glideSurface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.glideBorder, lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Divider()
                .frame(height: 20)
                .background(Color.glideBorder)

            // Action buttons
            if controller.isLiveConnected || controller.isRunningTask {
                Button {
                    controller.stopAll(reason: "Stopped by user.")
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.red)
                .controlSize(.small)
                .help("Stop active task (Esc ×2)")
            } else if !controller.logs.isEmpty {
                Button {
                    controller.clearConversation()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.glideTextMuted)
                }
                .buttonStyle(.borderless)
                .help("Clear conversation")
            }

            Button {
                controller.openSettings()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.glideTextMuted)
            }
            .buttonStyle(.borderless)
            .help("Settings & API Keys")

            Button {
                controller.hideHUD()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.glideTextMuted)
            }
            .buttonStyle(.borderless)
            .help("Hide HUD (⌃Space)")
        }
        .padding(.bottom, 16)
    }

    // MARK: - Banners

    private var apiKeyBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill")
                .foregroundStyle(Color.glideAccent)
                .font(.system(size: 13))
            VStack(alignment: .leading, spacing: 2) {
                Text("Add your \(settings.selectedProvider.rawValue) API key")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.glideText)
                Text("Stored in your Keychain only — never uploaded.")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.glideTextMuted)
            }
            Spacer()
            Button("Add Key") {
                controller.openSettings()
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.glideAccent)
            .controlSize(.small)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.glideAccent.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.glideAccent.opacity(0.25), lineWidth: 1)
        )
    }

    private func confirmationCard(_ pending: PendingConfirmation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundStyle(Color.orange)
                    .font(.system(size: 13))
                Text(pending.title)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.glideText)
                Spacer()
            }
            Text(pending.detail)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Color.glideTextMuted)
                .lineLimit(4)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.black.opacity(0.25))
                )
            HStack {
                Spacer()
                Button("Deny") {
                    controller.resolveConfirmation(allowed: false)
                }
                .controlSize(.small)
                Button("Allow Action") {
                    controller.resolveConfirmation(allowed: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.orange)
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.orange.opacity(0.30), lineWidth: 1)
        )
    }

    // MARK: - Feed

    private var conversationFeed: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if controller.logs.isEmpty {
                        emptyWelcomeView
                    } else {
                        ForEach(controller.logs) { entry in
                            LogCardView(entry: entry)
                                .id(entry.id)
                        }
                    }
                }
                .padding(10)
            }
            .onChange(of: controller.logs.count) { _, _ in
                if let last = controller.logs.last {
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.glideSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.glideBorder, lineWidth: 1)
        )
    }

    private var emptyWelcomeView: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("What would you like GLIDE to do?")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.glideText)
                Text("Create files, write & run code, check Calendar or Mail, open apps, or control your Mac with voice or text.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.glideTextMuted)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(quickPrompts, id: \.title) { item in
                    Button {
                        controller.runQuickPrompt(item.prompt)
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 14))
                                    .foregroundStyle(Color.glideAccent)
                                Spacer()
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.glideText)
                                Text(item.prompt)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Color.glideTextMuted)
                                    .lineLimit(2)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.white.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.glideBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 10) {
                Label("⌃Space to talk", systemImage: "mic")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.glideTextMuted)
                Label("Esc ×2 emergency stop", systemImage: "escape")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.glideTextMuted)
                if !permissions.hasScreenRecording {
                    Button("Enable Screen Vision") {
                        controller.openSettings()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.glideAccent)
                }
            }
            .padding(.top, 4)
        }
        .padding(8)
    }

    // MARK: - Input Dock

    private var inputDock: some View {
        HStack(spacing: 10) {
            // Voice button
            Button {
                controller.toggleLiveSession()
            } label: {
                ZStack {
                    Circle()
                        .fill(controller.isLiveConnected
                            ? Color.red.opacity(0.15)
                            : Color.glideAccent.opacity(0.15))
                        .frame(width: 40, height: 40)
                        .scaleEffect(controller.isLiveConnected
                            ? CGFloat(1.0 + controller.micLevel * 0.35)
                            : 1.0)
                    Image(systemName: controller.isLiveConnected ? "waveform.circle.fill" : "mic.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(controller.isLiveConnected ? Color.red : Color.glideAccent)
                }
            }
            .buttonStyle(.borderless)
            .help(controller.isLiveConnected ? "Stop and send this phrase" : "Listen locally, then send one command")

            // Text input
            TextField(
                settings.mode == .guide
                    ? "Ask GLIDE about your screen, calendar, files, or mail…"
                    : "Tell GLIDE to create files, write code, check calendar/mail, or control apps…",
                text: $controller.promptText
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.glideSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.glideBorder, lineWidth: 1)
            )
            .onSubmit {
                controller.submitPrompt()
            }

            // Send button
            Button {
                controller.submitPrompt()
            } label: {
                if controller.isRunningTask {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 32, height: 32)
                } else {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(
                            controller.promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Color.glideTextMuted
                                : Color.glideAccent
                        )
                }
            }
            .buttonStyle(.borderless)
            .disabled(controller.promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || controller.isRunningTask)
        }
        .padding(.top, 16)
    }

    // MARK: - Helpers

    private var statusDotColor: Color {
        if controller.isLiveConnected { return .red }
        if controller.isRunningTask { return Color.orange }
        return Color.green
    }

    private var statusLabel: String {
        if controller.isLiveConnected { return "Live Voice Active" }
        if controller.isRunningTask { return "Running Task…" }
        return "\(settings.mode.rawValue) • \(settings.activeTextModel)"
    }

    private var shortProviderName: String {
        switch settings.selectedProvider {
        case .gemini: return "Gemini"
        case .openAI: return "OpenAI"
        case .claude: return "Claude"
        case .openAICompatible: return "Custom"
        }
    }
}

// MARK: - Log cards

private struct LogCardView: View {
    let entry: LogEntry
    @ObservedObject private var expandState = ExpandState()

    private final class ExpandState: ObservableObject {
        @Published var isExpanded = false
    }

    var body: some View {
        switch entry.role {
        case .user:
            HStack {
                Spacer(minLength: 56)
                Text(entry.text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        LinearGradient(
                            colors: [Color.glideAccent, Color.glaceSecondary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .textSelection(.enabled)
            }

        case .assistant:
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: entry.iconName ?? "sparkles")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.glideAccent)
                    Text("GLIDE")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.glideAccent)
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(entry.text, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.glideTextMuted)
                    }
                    .buttonStyle(.borderless)
                    .help("Copy response")
                }
                Text(entry.text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.glideText)
                    .textSelection(.enabled)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.glideBorder, lineWidth: 1)
            )

        case .action:
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: entry.iconName ?? "bolt.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.orange)
                        .frame(width: 16)
                    Text(entry.text)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.glideText)
                        .lineLimit(2)
                    Spacer()
                    if let detail = entry.detail, !detail.isEmpty {
                        Button(expandState.isExpanded ? "Hide" : "Output") {
                            expandState.isExpanded.toggle()
                        }
                        .font(.system(size: 9.5))
                        .buttonStyle(.borderless)
                        .foregroundStyle(Color.glideAccent)
                    }
                }
                if expandState.isExpanded, let detail = entry.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Color.glideTextMuted)
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.black.opacity(0.25))
                        )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.orange.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.orange.opacity(0.15), lineWidth: 1)
            )

        case .system:
            HStack(spacing: 6) {
                Image(systemName: entry.iconName ?? "info.circle")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.glideTextMuted)
                Text(entry.text)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.glideTextMuted)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 4)

        case .error:
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.red)
                Text(entry.text)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.red)
                    .textSelection(.enabled)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.red.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.red.opacity(0.20), lineWidth: 1)
            )
        }
    }
}
