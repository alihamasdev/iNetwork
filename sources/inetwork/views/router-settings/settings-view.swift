import SwiftUI

struct SettingsView: View {
    @Environment(NetworkStore.self) private var store

    var body: some View {
        Form {
            Section {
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
                    .frame(width: 220)
                }

                SettingsRow("New Device Alerts", detail: "Notify when an unverified device joins while iNetwork is open.") {
                    Toggle("New Device Alerts", isOn: Binding(
                        get: { store.notifyOnUnknownDevice },
                        set: {
                            store.notifyOnUnknownDevice = $0
                            UserDefaults.standard.set($0, forKey: "notifyOnUnknownDevice")
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .font(.system(size: 13))
    }
}
