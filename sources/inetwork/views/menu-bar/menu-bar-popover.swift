import AppKit
import Charts
import SwiftData
import SwiftUI

struct MenuBarPopoverView: View {
    @Environment(NetworkStore.self) private var store
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow
    @Query(sort: \KnownDevice.lastSeenAt, order: .reverse) private var knownDevices: [KnownDevice]

    private var topActiveDevices: [MergedDevice] {
        store.mergedDevices(from: knownDevices)
            .filter(\.isOnline)
            .sorted { ($0.downloadSpeedKBps + $0.uploadSpeedKBps) > ($1.downloadSpeedKBps + $1.uploadSpeedKBps) }
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.overview.isConnected && store.connectionError == nil ? Color.green : Color.red)
                        .frame(width: 8, height: 8)
                    Text(store.overview.routerName)
                        .font(.headline)
                }
                Spacer()
                Text("\(store.overview.onlineCount) online")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            // Live Speed Summary
            HStack(spacing: 10) {
                speedPill(
                    title: "Download",
                    speed: NetworkFormatting.formatSpeed(kbps: store.overview.totalDownloadKBps),
                    symbol: "arrow.down.circle.fill",
                    color: .blue
                )
                speedPill(
                    title: "Upload",
                    speed: NetworkFormatting.formatSpeed(kbps: store.overview.totalUploadKBps),
                    symbol: "arrow.up.circle.fill",
                    color: .green
                )
            }

            // Mini Sparkline
            if !store.liveSpeedHistory.isEmpty {
                Chart(store.liveSpeedHistory.suffix(24)) { point in
                    AreaMark(
                        x: .value("Time", point.timestamp),
                        y: .value("Down", point.downloadKBps)
                    )
                    .foregroundStyle(.blue.opacity(0.18))
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("Time", point.timestamp),
                        y: .value("Down", point.downloadKBps)
                    )
                    .foregroundStyle(.blue)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .interpolationMethod(.catmullRom)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 44)
            }

            Divider()

            // Top Devices with 1-click throttle
            VStack(alignment: .leading, spacing: 6) {
                Text("Top Active Devices")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if topActiveDevices.isEmpty {
                    Text("No active devices detected.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(topActiveDevices) { device in
                        HStack(spacing: 8) {
                            Image(systemName: device.known.category.symbolName)
                                .foregroundStyle(.secondary)
                                .frame(width: 18)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(device.displayName)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(1)
                                Text("↓ \(NetworkFormatting.formatCompactSpeed(kbps: device.downloadSpeedKBps))  ↑ \(NetworkFormatting.formatCompactSpeed(kbps: device.uploadSpeedKBps))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Menu {
                                Button("Unlimited") {
                                    Task { await store.quickSetLimit(device: device.known, downloadKBps: 0, uploadKBps: 0) }
                                }
                                Button("Limit 512 KB/s") {
                                    Task { await store.quickSetLimit(device: device.known, downloadKBps: 512, uploadKBps: 256) }
                                }
                                Button("Limit 1 MB/s") {
                                    Task { await store.quickSetLimit(device: device.known, downloadKBps: 1024, uploadKBps: 512) }
                                }
                                Button("Limit 2 MB/s") {
                                    Task { await store.quickSetLimit(device: device.known, downloadKBps: 2048, uploadKBps: 1024) }
                                }
                                Divider()
                                Button(device.isBlocked ? "Unblock" : "Block", role: device.isBlocked ? nil : .destructive) {
                                    Task { await store.quickToggleBlock(device: device.known) }
                                }
                            } label: {
                                Text(device.activeDownloadLimitKBps > 0 ? NetworkFormatting.formatLimit(kbps: device.activeDownloadLimitKBps) : "Limit")
                                    .font(.caption2.weight(.medium))
                            }
                            .menuStyle(.borderedButton)
                            .controlSize(.mini)
                            .fixedSize()
                        }
                    }
                }
            }

            Divider()

            // Footer Actions
            HStack {
                Button {
                    openWindow(id: "main-window")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Label("Open iNetwork", systemImage: "macwindow")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Spacer()

                Button {
                    store.isPollingEnabled.toggle()
                } label: {
                    Image(systemName: store.isPollingEnabled ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(store.isPollingEnabled ? "Pause live polling" : "Resume live polling")

                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 340)
        .onAppear {
            store.attachModelContext(modelContext)
        }
    }

    private func speedPill(title: String, speed: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(speed)
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}
