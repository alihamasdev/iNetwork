import SwiftUI

struct NetworkWanView: View {
    @Environment(NetworkStore.self) private var store

    @State private var settings: LanWanSettings?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading && settings == nil {
                ProgressView("Loading WAN & LAN configuration…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let current = settings {
                Form {
                    Section("Internet (WAN) Configuration") {
                        LabeledContent("Connection Type", value: current.wanType)
                        LabeledContent("WAN IP Address", value: current.wanIP)
                        LabeledContent("Subnet Mask", value: current.wanMask)
                        LabeledContent("Default Gateway", value: current.wanGateway)
                        LabeledContent("Primary DNS", value: current.wanDNS1)
                        LabeledContent("Secondary DNS", value: current.wanDNS2.isEmpty ? "—" : current.wanDNS2)
                        LabeledContent("Active MTU", value: current.wanMTU)
                    }

                    Section("Local Network (LAN & DHCP)") {
                        LabeledContent("Router LAN IP", value: current.lanIP)
                        LabeledContent("Subnet Mask", value: current.lanMask)
                        LabeledContent("DHCP Server", value: current.dhcpEnabled ? "Enabled" : "Disabled")
                        LabeledContent("DHCP IP Pool", value: "\(current.dhcpStartIP) – \(current.dhcpEndIP)")
                        LabeledContent("LAN Primary DNS", value: current.lanDNS1)
                    }

                    Section {
                        Button("Refresh WAN/LAN Info") {
                            Task { await load() }
                        }
                        .disabled(isLoading)
                    }
                }
                .formStyle(.grouped)
            } else {
                ContentUnavailableView(
                    "Unable to Load Network Info",
                    systemImage: "network.slash",
                    description: Text(errorMessage ?? "Connect to your Tenda router to inspect WAN and LAN settings.")
                )
            }
        }
        .task {
            await load()
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            settings = try await store.activeAdapter.fetchLanWanSettings()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }
}
