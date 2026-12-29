import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum GlassActionVariant {
    case primary
    case secondary
    case destructive
}

private enum RouterManagementBusyAction: Equatable {
    case reboot
    case reset
    case backup
    case restore
    case exportLog
    case upgrade
}

private struct PendingUploadFile: Equatable {
    let url: URL
    let data: Data
    var filename: String { url.lastPathComponent }
}

struct RouterManagementView: View {
    @Environment(NetworkStore.self) private var store

    @State private var info: RouterManagementInfo?
    @State private var isLoading = false
    @State private var busyAction: RouterManagementBusyAction?
    @State private var showRebootConfirm = false
    @State private var showResetConfirm = false
    @State private var pendingRestoreFile: PendingUploadFile?
    @State private var pendingFirmwareFile: PendingUploadFile?
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var successDismissTask: Task<Void, Never>?

    private var maintenanceDetail: String {
        if info?.isRepeaterMode == true {
            return "The router will reboot at 3:00 a.m. every day."
        }
        return "The router will reboot between 3:00–5:00 a.m. every day when no one is using the router."
    }

    var body: some View {
        Group {
            if isLoading && info == nil {
                ProgressView("Loading administration…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let current = info {
                Form {
                    Section {
                        SettingsRow(
                            "Reboot Router",
                            detail: "Restart your router. Connected devices will briefly disconnect."
                        ) {
                            GlassActionButton(
                                "Reboot",
                                variant: .destructive,
                                isBusy: busyAction == .reboot,
                                isDisabled: busyAction != nil
                            ) {
                                showRebootConfirm = true
                            }
                        }

                        SettingsRow(
                            "Restore Factory Settings",
                            detail: "Erase all router settings and reset to factory defaults."
                        ) {
                            GlassActionButton(
                                "Reset",
                                variant: .destructive,
                                isBusy: busyAction == .reset,
                                isDisabled: busyAction != nil
                            ) {
                                showResetConfirm = true
                            }
                        }

                        SettingsRow(
                            "Back Up Configuration",
                            detail: "Download a copy of your current router configuration."
                        ) {
                            GlassActionButton(
                                "Backup",
                                variant: .primary,
                                isBusy: busyAction == .backup,
                                isDisabled: busyAction != nil
                            ) {
                                Task { await backupConfiguration() }
                            }
                        }

                        SettingsRow(
                            "Restore Configuration",
                            detail: "Upload a previously saved configuration file to your router."
                        ) {
                            GlassActionButton(
                                "Restore",
                                variant: .primary,
                                isBusy: busyAction == .restore,
                                isDisabled: busyAction != nil
                            ) {
                                pickFileForRestore()
                            }
                        }

                        SettingsRow(
                            "Export System Log",
                            detail: "Save the router's system log file to your Mac."
                        ) {
                            GlassActionButton(
                                "Export",
                                variant: .primary,
                                isBusy: busyAction == .exportLog,
                                isDisabled: busyAction != nil
                            ) {
                                Task { await exportSystemLog() }
                            }
                        }

                        SettingsRow(
                            "Firmware Upgrade",
                            detail: "Current Firmware Version: \(current.firmwareVersion)"
                        ) {
                            GlassActionButton(
                                "Browse…",
                                variant: .secondary,
                                isBusy: busyAction == .upgrade,
                                isDisabled: busyAction != nil
                            ) {
                                pickFileForFirmwareUpgrade()
                            }
                        }

                        SettingsRow(
                            "Automatic Maintenance",
                            detail: maintenanceDetail
                        ) {
                            Toggle(
                                "Automatic Maintenance",
                                isOn: Binding(
                                    get: { info?.autoMaintenanceEnabled ?? false },
                                    set: { newValue in
                                        Task { await toggleAutoMaintenance(newValue) }
                                    }
                                )
                            )
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                    }

                    if let errorMessage {
                        Section {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                        }
                    }

                    if let successMessage {
                        Section {
                            Label(successMessage, systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }
                .formStyle(.grouped)
                .animation(.easeInOut(duration: 0.2), value: successMessage)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    "Unable to Load Administration",
                    systemImage: "wrench.and.screwdriver",
                    description: Text(errorMessage ?? "Connect to your Tenda router to manage device settings.")
                )
            }
        }
        .task {
            await load()
        }
        .onDisappear {
            clearSuccess()
        }
        .alert("Reboot Tenda Router?", isPresented: $showRebootConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reboot Now", role: .destructive) {
                Task { await performReboot() }
            }
        } message: {
            Text("All connected devices will temporarily lose Wi-Fi while the router restarts.")
        }
        .alert("Restore Factory Settings?", isPresented: $showResetConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reset Router", role: .destructive) {
                Task { await performFactoryReset() }
            }
        } message: {
            Text("This will erase all custom Wi-Fi, static IP, port forwarding, and router settings and reboot the router to factory defaults.")
        }
        .alert(
            "Restore Configuration?",
            isPresented: Binding(
                get: { pendingRestoreFile != nil },
                set: { if !$0 { pendingRestoreFile = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) {
                pendingRestoreFile = nil
            }
            Button("Restore Now", role: .destructive) {
                if let file = pendingRestoreFile {
                    pendingRestoreFile = nil
                    Task { await performConfigurationRestore(file) }
                }
            }
        } message: {
            Text("Uploading \"\(pendingRestoreFile?.filename ?? "configuration file")\" will overwrite your router's current settings and reboot the router.")
        }
        .alert(
            "Upgrade Router Firmware?",
            isPresented: Binding(
                get: { pendingFirmwareFile != nil },
                set: { if !$0 { pendingFirmwareFile = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) {
                pendingFirmwareFile = nil
            }
            Button("Upgrade Now", role: .destructive) {
                if let file = pendingFirmwareFile {
                    pendingFirmwareFile = nil
                    Task { await performFirmwareUpgrade(file) }
                }
            }
        } message: {
            Text("Do not power off your router while \"\(pendingFirmwareFile?.filename ?? "firmware")\" is being installed. The router will reboot automatically.")
        }
    }

    // MARK: - Actions

    private func load() async {
        isLoading = true
        errorMessage = nil
        clearSuccess()
        do {
            info = try await store.activeAdapter.fetchRouterManagementInfo()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    private func performReboot() async {
        busyAction = .reboot
        errorMessage = nil
        clearSuccess()
        defer { busyAction = nil }
        do {
            try await store.rebootRouter()
            showSuccess("Reboot command sent. Your router is restarting.")
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func performFactoryReset() async {
        busyAction = .reset
        errorMessage = nil
        clearSuccess()
        defer { busyAction = nil }
        do {
            try await store.activeAdapter.factoryResetRouter()
            showSuccess("Factory reset started. Your router will reboot to default settings.")
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func backupConfiguration() async {
        busyAction = .backup
        errorMessage = nil
        clearSuccess()
        defer { busyAction = nil }
        do {
            let data = try await store.activeAdapter.downloadConfigurationBackup()
            guard let destination = presentSavePanel(defaultFilename: "RouterCfm.cfg") else { return }
            try data.write(to: destination, options: .atomic)
            showSuccess("Configuration backup saved to \(destination.lastPathComponent).")
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func exportSystemLog() async {
        busyAction = .exportLog
        errorMessage = nil
        clearSuccess()
        defer { busyAction = nil }
        do {
            let data = try await store.activeAdapter.downloadSystemLog()
            guard let destination = presentSavePanel(defaultFilename: "RouterSystem.log") else { return }
            try data.write(to: destination, options: .atomic)
            showSuccess("System log exported to \(destination.lastPathComponent).")
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func pickFileForRestore() {
        let panel = NSOpenPanel()
        panel.title = "Choose Configuration File"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let cfgType = UTType(filenameExtension: "cfg") {
            panel.allowedContentTypes = [cfgType, .data]
        }

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            guard !data.isEmpty else {
                errorMessage = "The selected configuration file is empty."
                return
            }
            errorMessage = nil
            pendingRestoreFile = PendingUploadFile(url: url, data: data)
        } catch {
            errorMessage = "Unable to read \"\(url.lastPathComponent)\": \(error.localizedDescription)"
        }
    }

    private func performConfigurationRestore(_ file: PendingUploadFile) async {
        busyAction = .restore
        errorMessage = nil
        clearSuccess()
        defer { busyAction = nil }
        do {
            try await store.activeAdapter.uploadConfigurationRestore(fileData: file.data, filename: file.filename)
            showSuccess("Configuration uploaded. Your router is applying settings and rebooting.")
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func pickFileForFirmwareUpgrade() {
        let panel = NSOpenPanel()
        panel.title = "Choose Firmware File"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let binType = UTType(filenameExtension: "bin") {
            panel.allowedContentTypes = [binType, .data]
        }

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            guard !data.isEmpty else {
                errorMessage = "The selected firmware file is empty."
                return
            }
            errorMessage = nil
            pendingFirmwareFile = PendingUploadFile(url: url, data: data)
        } catch {
            errorMessage = "Unable to read \"\(url.lastPathComponent)\": \(error.localizedDescription)"
        }
    }

    private func performFirmwareUpgrade(_ file: PendingUploadFile) async {
        busyAction = .upgrade
        errorMessage = nil
        clearSuccess()
        defer { busyAction = nil }
        do {
            try await store.activeAdapter.uploadFirmwareUpgrade(fileData: file.data, filename: file.filename)
            showSuccess("Firmware uploaded. Your router is upgrading and will reboot shortly.")
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func toggleAutoMaintenance(_ newValue: Bool) async {
        guard let previous = info else { return }
        var updated = previous
        updated.autoMaintenanceEnabled = newValue
        info = updated
        errorMessage = nil

        do {
            try await store.activeAdapter.updateAutoMaintenance(isEnabled: newValue)
        } catch {
            if info == updated {
                info = previous
            }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func presentSavePanel(defaultFilename: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultFilename
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func showSuccess(_ message: String) {
        successDismissTask?.cancel()
        successMessage = message
        successDismissTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            successMessage = nil
        }
    }

    private func clearSuccess() {
        successDismissTask?.cancel()
        successDismissTask = nil
        successMessage = nil
    }
}

private struct GlassActionButton: View {
    let title: String
    let variant: GlassActionVariant
    var isBusy: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    init(
        _ title: String,
        variant: GlassActionVariant,
        isBusy: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.variant = variant
        self.isBusy = isBusy
        self.isDisabled = isDisabled
        self.action = action
    }

    @ViewBuilder
    private var buttonLabel: some View {
        ZStack {
            Text(title)
                .opacity(isBusy ? 0 : 1)
            if isBusy {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .frame(minWidth: 74)
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            switch variant {
            case .primary:
                Button(action: action) {
                    buttonLabel
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(isDisabled)
            case .secondary:
                Button(action: action) {
                    buttonLabel
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(isDisabled)
            case .destructive:
                Button(action: action) {
                    buttonLabel
                        .foregroundStyle(AppButtonStyle.dangerTint)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(isDisabled)
            }
        } else {
            switch variant {
            case .primary:
                Button(action: action) {
                    buttonLabel
                }
                .buttonStyle(.appButton(.primary))
                .disabled(isDisabled)
            case .secondary:
                Button(action: action) {
                    buttonLabel
                }
                .buttonStyle(.appButton(.secondary))
                .disabled(isDisabled)
            case .destructive:
                Button(action: action) {
                    buttonLabel
                }
                .buttonStyle(.appButton(.secondary, tint: AppButtonStyle.dangerTint))
                .disabled(isDisabled)
            }
        }
    }
}
