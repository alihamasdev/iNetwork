import SwiftData
import SwiftUI

struct DashboardView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    let onSelectDevice: (KnownDevice) -> Void
    let onNavigateToDevices: () -> Void

    private var routerReachable: Bool {
        store.overview.isConnected && store.connectionError == nil
    }

    private var internetReachable: Bool {
        routerReachable && store.overview.wanIP != "—" && !store.overview.wanIP.isEmpty && store.overview.wanIP != "0.0.0.0"
    }

    var body: some View {
        PageScrollContainer {
            if let error = store.connectionError {
                GroupedCard {
                    CardRow {
                        errorRow(error)
                    }
                }
            }

            // Connection Topology + Tenda-colored Metrics
            GroupedCard {
                CardRow(verticalPadding: 14) {
                    VStack(spacing: 16) {
                        HStack(spacing: 0) {
                            topologyNode(
                                symbol: "laptopcomputer.and.iphone",
                                title: "Devices",
                                isHealthy: true
                            )

                            topologyConnector(isHealthy: routerReachable)

                            topologyNode(
                                symbol: "wifi.router",
                                title: "Router",
                                isHealthy: routerReachable
                            )

                            topologyConnector(isHealthy: internetReachable)

                            topologyNode(
                                symbol: "globe",
                                title: "Internet",
                                isHealthy: internetReachable
                            )
                        }
                        .padding(.top, 2)

                        Text(connectionStatusText)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(internetReachable ? Color.green : Color.red)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }

                CardDivider()

                // Tenda-colored 3-column metrics: Attached Devices (Blue), Download (Green), Upload (Orange)
                CardRow(verticalPadding: 14) {
                    HStack(spacing: 0) {
                        Button(action: onNavigateToDevices) {
                            metricColumn(
                                value: "\(store.overview.onlineCount)",
                                label: "Attached Devices",
                                symbol: "person.2.fill",
                                color: .blue
                            )
                        }
                        .buttonStyle(.plain)

                        Divider()
                            .frame(height: 44)

                        metricColumn(
                            value: NetworkFormatting.formatSpeed(kbps: store.overview.totalDownloadKBps),
                            label: "Download Speed",
                            symbol: "arrow.down.to.line",
                            color: .green
                        )

                        Divider()
                            .frame(height: 44)

                        metricColumn(
                            value: NetworkFormatting.formatSpeed(kbps: store.overview.totalUploadKBps),
                            label: "Upload Speed",
                            symbol: "arrow.up.to.line",
                            color: .orange
                        )
                    }
                }
            }

            GroupedCard {
                CardRow(verticalPadding: 12) {
                    SpeedChartView(points: store.liveSpeedHistory)
                }
            }

            GroupedCard {
                infoRow("Connection Type", store.overview.wanType)
                CardDivider()
                infoRow("Connection Duration", NetworkFormatting.formatUptime(seconds: store.overview.uptimeSeconds))
                CardDivider()
                infoRow("WAN IP", store.overview.wanIP)
                CardDivider()
                infoRow("LAN IP", store.overview.lanIP)
                CardDivider()
                infoRow("Default Gateway", store.overview.wanGateway)
                CardDivider()
                infoRow("Subnet Mask", store.overview.wanMask)
                CardDivider()
                infoRow("Primary DNS", store.overview.wanDNS1)
                CardDivider()
                infoRow("Secondary DNS", store.overview.wanDNS2)
                CardDivider()
                infoRow("WAN MAC Address", store.overview.wanMAC)
                CardDivider()
                infoRow("Firmware Version", store.overview.firmwareVersion)
            }
        }
    }

    private var connectionStatusText: String {
        if !routerReachable {
            return "Cannot reach your router at \(store.routerHost)"
        }
        if !internetReachable {
            return "Router is reachable, but internet connection is down"
        }
        return "You can access the internet"
    }

    private func topologyNode(symbol: String, title: String, isHealthy: Bool) -> some View {
        VStack(spacing: 7) {
            ZStack {
                Circle()
                    .fill((isHealthy ? Color.green : Color.red).opacity(0.14))
                    .frame(width: 44, height: 44)
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isHealthy ? Color.green : Color.red)
            }
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
        }
        .frame(width: 110)
    }

    private func topologyConnector(isHealthy: Bool) -> some View {
        HStack(spacing: 4) {
            Rectangle()
                .fill((isHealthy ? Color.green : Color.red).opacity(0.5))
                .frame(height: 2)
            Image(systemName: isHealthy ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(isHealthy ? Color.green : Color.red)
            Rectangle()
                .fill((isHealthy ? Color.green : Color.red).opacity(0.5))
                .frame(height: 2)
        }
        .padding(.bottom, 22)
    }

    private func metricColumn(value: String, label: String, symbol: String, color: Color) -> some View {
        VStack(spacing: 5) {
            Text(value)
                .font(.system(size: 22, weight: .semibold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Label(label, systemImage: symbol)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        CardRow {
            SettingsRow(label) {
                Text(value)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private func errorRow(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.callout)
            Spacer()
            Button("Retry") {
                Task { await store.refreshNow() }
            }
            .buttonStyle(.appButton(.secondary, size: .small))
        }
    }
}
