import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(NetworkStore.self) private var store
    @AppStorage("useLiquidGlassControls") private var useLiquidGlassControls = true
    @State private var launchAtLogin = LaunchAtLoginService.isEnabled
    @State private var launchAtLoginError: String?
    @State private var showBackgroundApprovalBanner = false

    private let backgroundIntervalOptions: [(title: String, value: Int)] = [
        ("30 seconds", 30),
        ("60 seconds", 60),
        ("90 seconds", 90),
        ("120 seconds", 120),
        ("150 seconds", 150),
        ("180 seconds", 180)
    ]

    private let liveIntervalOptions: [(title: String, value: Double)] = [
        ("1 second", 1.0),
        ("2 seconds", 2.0),
        ("3 seconds", 3.0),
        ("4 seconds", 4.0),
        ("5 seconds", 5.0)
    ]

    var body: some View {
        Form {
            Section {
                SettingsRow("Open at Login", detail: "Automatically open iNetwork when you start or restart your Mac.") {
                    Toggle("Open at Login", isOn: Binding(
                        get: { launchAtLogin },
                        set: { newValue in
                            launchAtLoginError = nil
                            do {
                                try LaunchAtLoginService.setEnabled(newValue)
                                launchAtLogin = LaunchAtLoginService.isEnabled
                            } catch {
                                launchAtLogin = LaunchAtLoginService.isEnabled
                                launchAtLoginError = "Couldn’t update Login Items. You can manage iNetwork in System Settings → General → Login Items."
                            }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                if let launchAtLoginError {
                    Label(launchAtLoginError, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                }

                SettingsRow("Show Static IP Pin", detail: "Display a pin icon next to reserved IP addresses in Devices and Saved Devices.") {
                    Toggle("Show Static IP Pin", isOn: Binding(
                        get: { store.showStaticIPPin },
                        set: { store.showStaticIPPin = $0 }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                if #available(macOS 26.0, *) {
                    SettingsRow("Liquid Glass Controls", detail: "Use Liquid Glass styling for buttons, inputs, and selects.") {
                        Toggle("Liquid Glass Controls", isOn: $useLiquidGlassControls)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }

                SettingsRow("Theme", detail: "Match your Mac or choose Light or Dark.") {
                    GlassTrack(
                        options: [
                            ("System", AppAppearance.system),
                            ("Light", AppAppearance.light),
                            ("Dark", AppAppearance.dark)
                        ],
                        selection: Binding(
                            get: { store.appearance },
                            set: { store.appearance = $0 }
                        )
                    )
                }

                SettingsRow(
                    "Speed Unit",
                    detail: "128 KB/s = 1 Mb/s  ·  1024 KB/s = 1 MB/s"
                ) {
                    GlassTrack(
                        options: [
                            ("Mixed", SpeedUnit.mixed),
                            ("KB/s", SpeedUnit.kBps),
                            ("Mb/s", SpeedUnit.mbps)
                        ],
                        selection: Binding(
                            get: { store.speedUnit },
                            set: { store.speedUnit = $0 }
                        )
                    )
                }
            }

            Section("Monitoring") {
                SettingsRow("New Device Alerts", detail: "Notify when an unverified device joins your Wi-Fi, even in the background.") {
                    Toggle("New Device Alerts", isOn: Binding(
                        get: { !store.isBackgroundDisabledInSystemSettings && store.notifyOnUnknownDevice },
                        set: { newValue in
                            if newValue {
                                store.notifyOnUnknownDevice = true
                                if store.isBackgroundDisabledInSystemSettings {
                                    store.notifyOnUnknownDevice = false
                                    showBackgroundApprovalBanner = true
                                } else {
                                    showBackgroundApprovalBanner = false
                                }
                            } else {
                                showBackgroundApprovalBanner = false
                                store.notifyOnUnknownDevice = false
                            }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                if showBackgroundApprovalBanner && store.isBackgroundDisabledInSystemSettings {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.orange)
                        Text("Background activity is turned off in macOS System Settings.\nEnable it there to receive New Device Alerts.")
                            .font(.callout)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 12)
                        AppButton("Open Login Items") {
                            BackgroundMonitorService.openSystemSettings()
                        }
                    }
                }

                SettingsRow("Live Refresh Interval", detail: "How often speeds and devices update while iNetwork is open.") {
                    AppSelect(
                        "Live Refresh Interval",
                        options: liveIntervalOptions,
                        selection: Binding(
                            get: { store.pollingInterval },
                            set: { store.pollingInterval = $0 }
                        )
                    )
                }

                SettingsRow("Background Check Interval", detail: "How often iNetwork checks for new devices in the background.") {
                    AppSelect(
                        "Background Check Interval",
                        options: backgroundIntervalOptions,
                        selection: Binding(
                            get: { store.backgroundPollingInterval },
                            set: { store.backgroundPollingInterval = $0 }
                        )
                    )
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            syncSystemStates()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            syncSystemStates()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            syncSystemStates()
        }
    }

    private func syncSystemStates() {
        launchAtLogin = LaunchAtLoginService.isEnabled
        store.syncBackgroundApprovalStatus()
        if !store.isBackgroundDisabledInSystemSettings {
            showBackgroundApprovalBanner = false
        }
    }
}
