import SwiftData
import SwiftUI

struct DashboardView: View {
    @Environment(NetworkStore.self) private var store
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    let onSelectDevice: (KnownDevice) -> Void
    let onNavigateToDevices: () -> Void

    private var merged: [MergedDevice] {
        store.mergedDevices(from: knownDevices)
    }

    private var topConsumers: [MergedDevice] {
        merged
            .filter(\.isOnline)
            .sorted { ($0.downloadSpeedKBps + $0.uploadSpeedKBps) > ($1.downloadSpeedKBps + $1.uploadSpeedKBps) }
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerBar

                if let error = store.connectionError {
                    errorBanner(error)
                }

                if let banner = store.statusBanner {
                    infoBanner(banner)
                }

                // KPI Cards
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                    kpiCard(
                        title: "Download Speed",
                        value: NetworkFormatting.formatSpeed(kbps: store.overview.totalDownloadKBps),
                        subtitle: "Live WAN downstream",
                        symbol: "arrow.down.circle.fill",
                        tint: .blue
                    )
                    kpiCard(
                        title: "Upload Speed",
                        value: NetworkFormatting.formatSpeed(kbps: store.overview.totalUploadKBps),
                        subtitle: "Live WAN upstream",
                        symbol: "arrow.up.circle.fill",
                        tint: .green
                    )
                    kpiCard(
                        title: "Online Devices",
                        value: "\(store.overview.onlineCount)",
                        subtitle: "\(knownDevices.count) remembered total",
                        symbol: "laptopcomputer.and.iphone",
                        tint: .indigo
                    )
                    kpiCard(
                        title: "Router Uptime",
                        value: NetworkFormatting.formatUptime(seconds: store.overview.uptimeSeconds),
                        subtitle: "\(store.overview.wanType) • \(store.overview.wanIP)",
                        symbol: "wifi.router.fill",
                        tint: .orange
                    )
                }

                SpeedChartView(points: store.liveSpeedHistory)

                // Top Active Devices
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Top Active Devices")
                            .font(.headline)
                        Spacer()
                        Button("View All Devices", action: onNavigateToDevices)
                            .buttonStyle(.link)
                    }

                    if topConsumers.isEmpty {
                        Text("No online devices detected yet.")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 12)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(topConsumers) { device in
                                topDeviceRow(device)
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

                // Router Quick Info Footer
                routerSummaryCard
            }
            .padding(20)
        }
        .navigationTitle("Overview")
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(store.overview.isConnected && store.connectionError == nil ? Color.green : Color.red)
                        .frame(width: 9, height: 9)
                    Text(store.overview.routerName)
                        .font(.title2.weight(.semibold))
                    if store.adapterKind == .mock {
                        Text("DEMO MODE")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.orange.opacity(0.18), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                }
                Text("Gateway \(store.overview.lanIP) • Firmware \(store.overview.firmwareVersion)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if store.adapterKind == .mock {
                Button {
                    Task { await store.simulateRouterWipeInDemo() }
                } label: {
                    Label("Simulate Router Reset", systemImage: "arrow.counterclockwise")
                }
                .help("Wipes router-side aliases & limits in Demo Mode so you can watch iNetwork auto-restore them.")
            }

            Button {
                Task { await store.refreshNow() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(store.isRefreshing)
        }
    }

    private func kpiCard(title: String, value: String, subtitle: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: symbol)
                    .foregroundStyle(tint)
            }
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.separator.opacity(0.5), lineWidth: 1)
        )
    }

    private func topDeviceRow(_ device: MergedDevice) -> some View {
        HStack(spacing: 12) {
            Image(systemName: device.known.category.symbolName)
                .font(.title3)
                .foregroundStyle(device.isThisMac ? Color.blue : Color.secondary)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(device.displayName)
                        .font(.body.weight(.medium))
                    if device.isThisMac {
                        Text("This Mac")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.blue.opacity(0.15), in: Capsule())
                            .foregroundStyle(.blue)
                    }
                    if device.activeDownloadLimitKBps > 0 {
                        Text("Cap \(NetworkFormatting.formatLimit(kbps: device.activeDownloadLimitKBps))")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.orange.opacity(0.16), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                }
                Text("\(device.ipAddress) • \(device.macAddress)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer()

            HStack(spacing: 14) {
                Label(NetworkFormatting.formatSpeed(kbps: device.downloadSpeedKBps), systemImage: "arrow.down")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.blue)
                    .frame(width: 96, alignment: .trailing)

                Label(NetworkFormatting.formatSpeed(kbps: device.uploadSpeedKBps), systemImage: "arrow.up")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.green)
                    .frame(width: 96, alignment: .trailing)
            }

            Button("Manage") {
                onSelectDevice(device.known)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(.background.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var routerSummaryCard: some View {
        HStack(spacing: 20) {
            summaryItem("WAN IP", store.overview.wanIP)
            Divider().frame(height: 28)
            summaryItem("Gateway", store.overview.wanGateway)
            Divider().frame(height: 28)
            summaryItem("Primary DNS", store.overview.wanDNS1)
            Divider().frame(height: 28)
            summaryItem("Router MAC", store.overview.wanMAC)
            Spacer()
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.separator.opacity(0.5), lineWidth: 1)
        )
    }

    private func summaryItem(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .textSelection(.enabled)
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.callout)
            Spacer()
            Button("Demo Mode") {
                store.updateConnectionSettings(host: store.routerHost, password: nil, kind: .mock)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func infoBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text(message)
                .font(.callout)
            Spacer()
        }
        .padding(12)
        .background(.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
