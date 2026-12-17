import SwiftUI

@MainActor
private final class SettingsViewModel: ObservableObject {
    @Published var draftKey: String = ""
    @Published var fetchedModels: [String] = []
    @Published var modelStatus: String = ""
    @Published var isFetchingModels = false
}

public struct SettingsView: View {
    @ObservedObject var controller: GlideController
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: PermissionManager
    @ObservedObject private var vm = SettingsViewModel()

    public init(controller: GlideController) {
        self.controller = controller
        self.settings = controller.settings
        self.permissions = controller.permissions
    }

    public var body: some View {
        TabView {
            providersTab
                .tabItem {
                    Label("AI Providers", systemImage: "cpu")
                }

            capabilitiesTab
                .tabItem {
                    Label("Capabilities & Safety", systemImage: "shield.checkerboard")
                }

            permissionsTab
                .tabItem {
                    Label("Permissions", systemImage: "lock.shield")
                }
        }
        .padding(16)
        .frame(width: 600, height: 540)
        .background(Color.glideBackground)
        .onAppear {
            vm.draftKey = settings.apiKey(for: settings.selectedProvider)
            permissions.refresh()
        }
    }

    private var providersTab: some View {
        Form {
            Section("Bring Your Own Key (BYOK)") {
                Picker("Active Provider", selection: $settings.selectedProvider) {
                    ForEach(ProviderKind.allCases) { provider in
                        Text(provider.rawValue).tag(provider)
                    }
                }
                .onChange(of: settings.selectedProvider) { _, newProvider in
                    vm.draftKey = settings.apiKey(for: newProvider)
                    vm.modelStatus = ""
                }

                HStack {
                    SecureField("Paste \(settings.selectedProvider.rawValue) API key", text: $vm.draftKey)
                    Button("Save Key") {
                        settings.updateAPIKey(vm.draftKey, for: settings.selectedProvider)
                        vm.modelStatus = vm.draftKey.isEmpty
                            ? "Key removed from Keychain."
                            : "Saved securely in macOS Keychain."
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                }

                if settings.selectedProvider == .gemini {
                    Text("Get a free Google Gemini API key from aistudio.google.com/apikey.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Text / Tool Model", text: $settings.geminiTextModel)
                    TextField("Live Voice WebSocket Model", text: $settings.geminiLiveModel)

                    HStack {
                        Button(vm.isFetchingModels ? "Loading…" : "Fetch Available Models") {
                            fetchModels()
                        }
                        .disabled(vm.isFetchingModels)
                        if !vm.modelStatus.isEmpty {
                            Text(vm.modelStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !vm.fetchedModels.isEmpty {
                        Picker("Quick Pick Gemini Model", selection: $settings.geminiTextModel) {
                            ForEach(vm.fetchedModels, id: \.self) { m in
                                Text(m).tag(m)
                            }
                        }
                    }
                } else if settings.selectedProvider == .openAI {
                    TextField("Model", text: $settings.openAIModel)
                } else if settings.selectedProvider == .claude {
                    TextField("Model", text: $settings.claudeModel)
                } else {
                    TextField("Base URL (e.g. http://localhost:11434/v1)", text: $settings.customBaseURL)
                    TextField("Model", text: $settings.customModel)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var capabilitiesTab: some View {
        Form {
            Section("Execution Mode & Tools") {
                Picker("Default Mode", selection: $settings.mode) {
                    ForEach(AssistantMode.allCases) { mode in
                        Text("\(mode.rawValue) — \(mode.subtitle)").tag(mode)
                    }
                }
                Toggle("Allow Shell / Terminal execution (run code, git, python, scripts)", isOn: $settings.allowShellExecution)
                Toggle("Include macOS Accessibility UI tree context", isOn: $settings.showAccessibilityContext)
            }

            Section("Safety Guardrails") {
                Toggle("Ask confirmation before running Shell, AppleScript, or sending Email", isOn: $settings.confirmSensitiveActions)
                Toggle("Hands-free mode: skip all confirmation dialogs (shell, scripts, email)", isOn: $settings.skipConfirmations)
                    .foregroundStyle(settings.skipConfirmations ? .red : .secondary)
                    .help("When enabled, GLIDE will run shell commands, AppleScript, and send emails without asking. Use with caution.")
                Toggle("Speak responses aloud (free built-in voice)", isOn: $settings.ttsEnabled)
                    .help("GLIDE will read assistant responses out loud using your Mac's built-in voice. No API key needed.")
                Toggle("Pause Pilot mouse/keyboard control if I move my physical mouse", isOn: $settings.pauseOnPhysicalMouseMove)
                HStack {
                    Text("Live Screen Stream FPS")
                    Slider(value: $settings.streamFPS, in: 0.5...2.5, step: 0.5)
                    Text(String(format: "%.1f fps", settings.streamFPS))
                        .monospacedDigit()
                        .frame(width: 55, alignment: .trailing)
                }
                Text("Shortcuts: Control + Space toggles GLIDE. Escape ×2 aborts any active task.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var permissionsTab: some View {
        Form {
            Section("Quick Permission Setup") {
                HStack(spacing: 10) {
                    Button("Request All Permissions") {
                        Task { await permissions.requestAllPermissions() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)

                    Button("Fix Already-Checked Permissions (Reset & Relaunch)") {
                        permissions.resetStalePermissionsAndRelaunch()
                    }
                }
                Text("If macOS shows GLIDE as already checked in System Settings after an app update, click \"Fix Already-Checked Permissions\" to clear the old signature cache and relaunch.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !permissions.statusMessage.isEmpty {
                    Text(permissions.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.cyan)
                }
            }

            Section("macOS Privacy & System Permissions") {
                permissionRow(
                    title: "Screen & System Audio Recording",
                    granted: permissions.hasScreenRecording,
                    actionTitle: "Request",
                    action: { permissions.requestScreenRecording() },
                    settingsPane: "Privacy_ScreenCapture"
                )
                permissionRow(
                    title: "Accessibility (Mouse, Keyboard & App Control)",
                    granted: permissions.hasAccessibility,
                    actionTitle: "Request",
                    action: { permissions.requestAccessibility() },
                    settingsPane: "Privacy_Accessibility"
                )
                permissionRow(
                    title: "Microphone (Voice Commands)",
                    granted: permissions.hasMicrophone,
                    actionTitle: "Request",
                    action: { Task { await permissions.requestMicrophone() } },
                    settingsPane: "Privacy_Microphone"
                )
                permissionRow(
                    title: "Speech Recognition (On-device, no API tokens)",
                    granted: permissions.hasSpeechRecognition,
                    actionTitle: "Request",
                    action: { Task { _ = await permissions.requestSpeechRecognition() } },
                    settingsPane: "Privacy_SpeechRecognition"
                )
                permissionRow(
                    title: "Camera (Video Input)",
                    granted: permissions.hasCamera,
                    actionTitle: "Request",
                    action: { Task { await permissions.requestCamera() } },
                    settingsPane: "Privacy_Camera"
                )
                permissionRow(
                    title: "Apple Calendar (Schedule & Events)",
                    granted: permissions.hasCalendar,
                    actionTitle: "Request",
                    action: { Task { _ = await permissions.requestCalendar() } },
                    settingsPane: "Privacy_Calendars"
                )
                permissionRow(
                    title: "Files & Folders (Desktop, Documents, Downloads)",
                    granted: permissions.hasFoldersAccess,
                    actionTitle: "Request",
                    action: { Task { await permissions.requestFolderAccess() } },
                    settingsPane: "Privacy_FilesAndFolders"
                )
                permissionRow(
                    title: "App Automation (Finder, Mail, Notes, System Events)",
                    granted: permissions.hasAutomationAccess,
                    actionTitle: "Request",
                    action: { Task { await permissions.requestAutomation() } },
                    settingsPane: "Privacy_Automation"
                )
                HStack {
                    Button("Refresh Permission Status") {
                        permissions.refresh()
                    }
                    Spacer()
                    Button("Open Full Disk Access") {
                        permissions.openPrivacyPane("Privacy_AllFiles")
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func permissionRow(
        title: String,
        granted: Bool,
        actionTitle: String,
        action: @escaping () -> Void,
        settingsPane: String
    ) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? .green : .orange)
            Text(title)
            Spacer()
            if !granted {
                Button(actionTitle, action: action)
                Button("System Settings") {
                    permissions.openPrivacyPane(settingsPane)
                }
            } else {
                Text("Granted")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func fetchModels() {
        let key = vm.draftKey.isEmpty ? settings.activeAPIKey : vm.draftKey
        vm.isFetchingModels = true
        vm.modelStatus = ""
        Task {
            do {
                let models = try await VisionStepClient.fetchGeminiModels(apiKey: key)
                    .filter { $0.contains("gemini") }
                    .sorted()
                vm.fetchedModels = models
                vm.modelStatus = "Found \(models.count) Gemini models."
            } catch {
                vm.modelStatus = error.localizedDescription
            }
            vm.isFetchingModels = false
        }
    }
}
