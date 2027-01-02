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

    private var internetTone: InternetConnectionStatus.Tone {
        guard routerReachable else { return .error }
        return store.overview.internetStatus.tone
    }

    private var internetToneColor: Color {
        switch internetTone {
        case .connected: .green
        case .connecting: .blue
        case .error: .red
        }
    }

    private var internetConnectorSymbol: String {
        switch internetTone {
        case .connected: "checkmark.circle.fill"
        case .connecting: "ellipsis.circle.fill"
        case .error: "xmark.circle.fill"
        }
    }

    var body: some View {
        Form {
            if let error = store.connectionError {
                Section {
                    errorRow(error)
                }
            }

            // Connection Topology + Tenda-colored Metrics
            Section {
                VStack(spacing: 16) {
                    HStack(spacing: 0) {
                        topologyNode(
                            symbol: "laptopcomputer.and.iphone",
                            title: "Devices",
                            color: .green
                        )

                        topologyConnector(
                            color: routerReachable ? .green : .red,
                            symbol: routerReachable ? "checkmark.circle.fill" : "xmark.circle.fill"
                        )

                        topologyNode(
                            symbol: "wifi.router",
                            title: "Router",
                            color: routerReachable ? .green : .red
                        )

                        topologyConnector(
                            color: internetToneColor,
                            symbol: internetConnectorSymbol
                        )

                        topologyNode(
                            symbol: "globe",
                            title: "Internet",
                            color: internetToneColor
                        )
                    }
                    .padding(.top, 2)

                    Text(connectionStatusText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(internetToneColor)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding(.vertical, 6)

                // Tenda-colored 3-column metrics: Attached Devices (Blue), Download (Green), Upload (Orange)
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
                        value: NetworkFormatting.formatSpeed(kbps: store.overview.totalDownloadKBps, unit: store.speedUnit),
                        label: "Download Speed",
                        symbol: "arrow.down.to.line",
                        color: .green
                    )

                    Divider()
                        .frame(height: 44)

                    metricColumn(
                        value: NetworkFormatting.formatSpeed(kbps: store.overview.totalUploadKBps, unit: store.speedUnit),
                        label: "Upload Speed",
                        symbol: "arrow.up.to.line",
                        color: .orange
                    )
                }
                .padding(.vertical, 6)
            }

            Section {
                SpeedChartView(points: store.liveSpeedHistory, speedUnit: store.speedUnit)
                    .padding(.vertical, 4)
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var connectionStatusText: String {
        if !routerReachable {
            return "Cannot reach your router at \(store.routerHost)"
        }
        return store.overview.internetStatus.message
    }

    private func topologyNode(symbol: String, title: String, color: Color) -> some View {
        VStack(spacing: 7) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.14))
                    .frame(width: 44, height: 44)
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(color)
            }
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
        }
        .frame(width: 110)
    }

    private func topologyConnector(color: Color, symbol: String) -> some View {
        HStack(spacing: 4) {
            Rectangle()
                .fill(color.opacity(0.5))
                .frame(height: 2)
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(color)
            Rectangle()
                .fill(color.opacity(0.5))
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

    private func errorRow(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.callout)
            Spacer()
            UI.Button("Retry", size: .small) {
                Task { await store.refreshNow() }
            }
        }
    }
}
