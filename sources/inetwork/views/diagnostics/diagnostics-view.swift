import SwiftData
import SwiftUI

struct DiagnosticsView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    let onSelectDevice: (KnownDevice) -> Void

    @State private var pingResults: [PingResult] = []
    @State private var isPinging = false
    @State private var arpEntries: [ArpEntry] = []
    @State private var bonjourServices: [DiscoveredService] = []
    @State private var isScanningLocal = false

    private var untrustedOnlineDevices: [MergedDevice] {
        store.mergedDevices(from: knownDevices).filter { $0.isOnline && !$0.known.isTrusted }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Security Overview Card
                securityCard

                // Ping / Latency Diagnostics
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Latency & Connectivity Health")
                                .font(.headline)
                            Text("Measures round-trip latency to your Tenda gateway and public DNS servers.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            Task { await runPingSuite() }
                        } label: {
                            if isPinging {
                                ProgressView().controlSize(.small)
                            } else {
                                Label("Run Ping Test", systemImage: "waveform.path.ecg")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isPinging)
                    }

                    if pingResults.isEmpty {
                        Text("Click “Run Ping Test” to measure gateway and internet latency.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                            ForEach(pingResults) { result in
                                pingCard(result)
                            }
                        }
                    }
                }
                .padding(16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(.separator.opacity(0.5), lineWidth: 1)
                )

                // Local ARP + Bonjour Scanner (Fing-style)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Local Network Discovery (ARP & Bonjour)")
                                .font(.headline)
                            Text("Directly scans your Mac’s LAN ARP cache and local mDNS services — works even independently of router APIs.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            Task { await runLocalScan() }
                        } label: {
                            if isScanningLocal {
                                ProgressView().controlSize(.small)
                            } else {
                                Label("Scan Local Network", systemImage: "dot.radiowaves.left.and.right")
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isScanningLocal)
                    }

                    if !arpEntries.isEmpty {
                        Text("ARP Neighbors (\(arpEntries.count))")
                            .font(.subheadline.weight(.semibold))
                            .padding(.top, 4)

                        VStack(spacing: 6) {
                            ForEach(arpEntries) { entry in
                                HStack {
                                    Text(entry.ipAddress)
                                        .font(.callout.weight(.medium))
                                        .monospacedDigit()
                                        .frame(width: 130, alignment: .leading)
                                    Text(entry.macAddress)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 145, alignment: .leading)
                                    Text(entry.vendorName ?? (entry.isRandomizedMAC ? "Private Wi-Fi Address" : "Unknown Vendor"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(entry.interfaceName)
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.quaternary, in: Capsule())
                                }
                                .padding(.vertical, 4)
                                .padding(.horizontal, 8)
                                .background(.background.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }

                    if !bonjourServices.isEmpty {
                        Text("Discovered Bonjour Services (\(bonjourServices.count))")
                            .font(.subheadline.weight(.semibold))
                            .padding(.top, 8)

                        VStack(spacing: 6) {
                            ForEach(bonjourServices) { svc in
                                HStack {
                                    Image(systemName: "bonjour")
                                        .foregroundStyle(.tint)
                                    Text(svc.name)
                                        .font(.callout.weight(.medium))
                                    Spacer()
                                    Text(svc.serviceType)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                                .padding(.horizontal, 8)
                                .background(.background.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                }
                .padding(16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(.separator.opacity(0.5), lineWidth: 1)
                )
            }
            .padding(20)
        }
        .navigationTitle("Diagnostics & Scan")
        .task {
            if arpEntries.isEmpty {
                await runLocalScan()
            }
        }
    }

    private var securityCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Network Security Check", systemImage: untrustedOnlineDevices.isEmpty ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                    .font(.headline)
                    .foregroundStyle(untrustedOnlineDevices.isEmpty ? Color.green : Color.orange)
                Spacer()
                Text(untrustedOnlineDevices.isEmpty ? "All Online Devices Trusted" : "\(untrustedOnlineDevices.count) Unverified Online")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(untrustedOnlineDevices.isEmpty ? Color.green : Color.orange)
            }

            if untrustedOnlineDevices.isEmpty {
                Text("Every device currently connected to your Wi-Fi has been marked as trusted.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Review these connected devices and mark familiar ones as Trusted (or block unknown intruders):")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(untrustedOnlineDevices.prefix(5)) { device in
                    HStack {
                        Image(systemName: device.known.category.symbolName)
                            .foregroundStyle(.orange)
                        Text(device.displayName)
                            .font(.callout.weight(.medium))
                        Text("(\(device.ipAddress))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Review") {
                            onSelectDevice(device.known)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.separator.opacity(0.5), lineWidth: 1)
        )
    }

    private func pingCard(_ result: PingResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(result.targetName)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Circle()
                    .fill(latencyColor(result))
                    .frame(width: 9, height: 9)
            }
            Text(result.host)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            if let avg = result.avgLatencyMs {
                Text(String(format: "%.1f ms avg", avg))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                if let min = result.minLatencyMs, let max = result.maxLatencyMs {
                    Text(String(format: "Min %.1f ms • Max %.1f ms • %.0f%% loss", min, max, result.packetLossPercent))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Unreachable")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.red)
                Text("100% packet loss")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func latencyColor(_ result: PingResult) -> Color {
        guard result.isReachable, let avg = result.avgLatencyMs else { return .red }
        if result.packetLossPercent > 0 || avg > 90 { return .red }
        if avg > 30 { return .orange }
        return .green
    }

    private func runPingSuite() async {
        isPinging = true
        defer { isPinging = false }

        let gateway = store.routerHost
        async let p1 = NetworkDiagnosticsService.runPing(targetName: "Router Gateway", host: gateway)
        async let p2 = NetworkDiagnosticsService.runPing(targetName: "Cloudflare DNS", host: "1.1.1.1")
        async let p3 = NetworkDiagnosticsService.runPing(targetName: "Google DNS", host: "8.8.8.8")

        pingResults = await [p1, p2, p3]
    }

    private func runLocalScan() async {
        isScanningLocal = true
        defer { isScanningLocal = false }

        async let arp = NetworkDiagnosticsService.scanLocalArpTable()
        async let bonjour = NetworkDiagnosticsService.discoverBonjourServices(durationSeconds: 2.0)

        arpEntries = await arp
        bonjourServices = await bonjour
    }
}
