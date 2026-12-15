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
        ("envelope.badge", "Unread Email", "Check my unread emails in Apple Mail and summarize them."),
        ("terminal", "Write & Run Code", "Create a Python script on my Desktop called hello_glide.py that prints system info and run it."),
        ("sparkles", "Highlight UI", "Look at my screen and highlight the most useful controls with visual annotations.")
    ]

    public var body: some View {
        VStack(spacing: 12) {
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
        .padding(16)
        .frame(minWidth: 540, minHeight: 360)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.06, green: 0.08, blue: 0.13).opacity(0.72),
                                Color(red: 0.04, green: 0.05, blue: 0.09).opacity(0.84)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.cyan.opacity(0.35), Color.white.opacity(0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [.cyan, .blue],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 26, height: 26)
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("GLIDE")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    HStack(spacing: 4) {
                        Circle()
                            .fill(statusDotColor)
                            .frame(width: 6, height: 6)
                        Text(statusLabel)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            Picker("Mode", selection: $settings.mode) {
                ForEach(AssistantMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 136)
            .help(settings.mode.subtitle)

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
                HStack(spacing: 4) {
                    Text(shortProviderName)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9))
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.08), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            if controller.isLiveConnected || controller.isRunningTask {
                Button {
                    controller.stopAll(reason: "Stopped by user.")
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.small)
                .help("Stop active task (or press Esc twice)")
            } else if !controller.logs.isEmpty {
                Button {
                    controller.clearConversation()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Clear conversation")
            }

            Button {
                controller.openSettings()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Settings & API Keys")

            Button {
                controller.hideHUD()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Hide HUD (⌃Space)")
        }
    }

    // MARK: - Banners

    private var apiKeyBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill")
                .foregroundStyle(.cyan)
            VStack(alignment: .leading, spacing: 2) {
                Text("Add your \(settings.selectedProvider.rawValue) API key to start")
                    .font(.caption.weight(.semibold))
                Text("Keys stay in your macOS Keychain — never uploaded anywhere else.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Add Key") {
                controller.openSettings()
            }
            .buttonStyle(.borderedProminent)
            .tint(.cyan)
            .controlSize(.small)
        }
        .padding(10)
        .background(Color.cyan.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.cyan.opacity(0.35), lineWidth: 1))
    }

    private func confirmationCard(_ pending: PendingConfirmation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundStyle(.orange)
                Text(pending.title)
                    .font(.caption.weight(.bold))
                Spacer()
            }
            Text(pending.detail)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.primary)
                .lineLimit(4)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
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
                .tint(.orange)
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.5), lineWidth: 1))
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
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var emptyWelcomeView: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("What would you like GLIDE to do?")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                Text("Create files, write & run code, check Apple Calendar or Mail, open apps, or control your Mac with voice or text.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(quickPrompts, id: \.title) { item in
                    Button {
                        controller.runQuickPrompt(item.prompt)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.icon)
                                .font(.system(size: 13))
                                .foregroundStyle(.cyan)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(item.prompt)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(9)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 12) {
                Label("⌃Space to toggle", systemImage: "command")
                Label("Esc ×2 emergency stop", systemImage: "escape")
                if !permissions.hasScreenRecording {
                    Button("Enable Screen Vision →") {
                        controller.openSettings()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.cyan)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
        }
        .padding(6)
    }

    // MARK: - Input Dock

    private var inputDock: some View {
        HStack(spacing: 10) {
            Button {
                controller.toggleLiveSession()
            } label: {
                ZStack {
                    Circle()
                        .fill(controller.isLiveConnected ? Color.red.opacity(0.25) : Color.cyan.opacity(0.18))
                        .frame(width: 36, height: 36)
                        .scaleEffect(controller.isLiveConnected ? CGFloat(1.0 + controller.micLevel * 0.38) : 1.0)
                    Image(systemName: controller.isLiveConnected ? "waveform.circle.fill" : "mic.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(controller.isLiveConnected ? .red : .cyan)
                }
            }
            .buttonStyle(.borderless)
            .help(controller.isLiveConnected ? "Stop Live Voice" : "Start Gemini Live Voice + Screen")

            TextField(
                settings.mode == .guide
                    ? "Ask GLIDE about your screen, calendar, files, or mail…"
                    : "Tell GLIDE to create files, write code, check calendar/mail, or control apps…",
                text: $controller.promptText
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .onSubmit {
                controller.submitPrompt()
            }

            Button {
                controller.submitPrompt()
            } label: {
                if controller.isRunningTask {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 30, height: 30)
                } else {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(
                            controller.promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Color.secondary.opacity(0.5)
                                : Color.cyan
                        )
                }
            }
            .buttonStyle(.borderless)
            .disabled(controller.promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || controller.isRunningTask)
        }
    }

    private var statusDotColor: Color {
        if controller.isLiveConnected { return .red }
        if controller.isRunningTask { return .orange }
        return .green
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
                Spacer(minLength: 48)
                Text(entry.text)
                    .font(.callout)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        LinearGradient(
                            colors: [Color.cyan.opacity(0.75), Color.blue.opacity(0.75)],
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
                        .font(.caption2)
                        .foregroundStyle(.cyan)
                    Text("GLIDE")
                        .font(.caption2.bold())
                        .foregroundStyle(.cyan)
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(entry.text, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Copy response")
                }
                Text(entry.text)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
            }
            .padding(10)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))

        case .action:
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: entry.iconName ?? "bolt.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .frame(width: 16)
                    Text(entry.text)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer()
                    if let detail = entry.detail, !detail.isEmpty {
                        Button(expandState.isExpanded ? "Hide" : "Output") {
                            expandState.isExpanded.toggle()
                        }
                        .font(.caption2)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.cyan)
                    }
                }
                if expandState.isExpanded, let detail = entry.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.22), lineWidth: 1))

        case .system:
            HStack(spacing: 6) {
                Image(systemName: entry.iconName ?? "info.circle")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(entry.text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 4)

        case .error:
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                Text(entry.text)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }
    }
}
