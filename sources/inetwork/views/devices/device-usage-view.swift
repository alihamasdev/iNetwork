import AppKit
import SwiftUI

private enum CurrentUsageSortColumn: String {
    case name
    case share
    case download
    case upload
}

struct DeviceUsageView: View {
    @Environment(NetworkStore.self) private var store
    @Binding var searchText: String

    @AppStorage("deviceUsageSortColumn") private var sortColumnRaw: String = CurrentUsageSortColumn.download.rawValue
    @AppStorage("deviceUsageSortDirection") private var sortDirectionRaw: String = SortDirection.descending.rawValue

    private var monitor: DeviceUsageMonitor {
        store.deviceUsageMonitor
    }

    private var sortColumn: CurrentUsageSortColumn {
        CurrentUsageSortColumn(rawValue: sortColumnRaw) ?? .download
    }

    private var sortDirection: SortDirection {
        SortDirection(rawValue: sortDirectionRaw) ?? .descending
    }

    private var totalLiveSpeedKBps: Double {
        monitor.totalDownloadKBps + monitor.totalUploadKBps
    }

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredEntries: [DeviceUsageEntry] {
        let base = monitor.entries
        let filtered: [DeviceUsageEntry]
        if trimmedSearch.isEmpty {
            filtered = base
        } else {
            filtered = base.filter { entry in
                entry.name.lowercased().contains(trimmedSearch)
                    || entry.searchableAliases.contains { $0.lowercased().contains(trimmedSearch) }
            }
        }
        return sortEntries(filtered)
    }

    var body: some View {
        PageScrollContainer {
            if let error = monitor.errorMessage {
                GroupedCard {
                    CardRow {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(error)
                                .font(.system(size: 13))
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }

            GroupedCard {
                if monitor.isWarmingUp && filteredEntries.isEmpty {
                    warmingRow
                } else if filteredEntries.isEmpty {
                    emptyRow(
                        symbol: "app.dashed",
                        text: trimmedSearch.isEmpty
                            ? "Waiting for network activity"
                            : "No apps match “\(searchText)”"
                    )
                } else {
                    CardRow(verticalPadding: 7) {
                        usageTableHeader
                    }
                    CardDivider()

                    ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 {
                            CardDivider()
                        }
                        CardRow(verticalPadding: 8) {
                            CurrentUsageRowView(
                                entry: entry,
                                shareRatio: shareRatio(for: entry.totalSpeedKBps),
                                speedUnit: store.speedUnit
                            )
                        }
                    }
                }
            }
        }
    }

    private var usageTableHeader: some View {
        HStack(spacing: 10) {
            SortableColumnHeader(
                title: "Application",
                column: CurrentUsageSortColumn.name,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .leading,
                onSelect: applySort
            )
            .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)

            SortableColumnHeader(
                title: "Share",
                column: CurrentUsageSortColumn.share,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .leading,
                onSelect: applySort
            )
            .frame(width: 130, alignment: .leading)

            SortableColumnHeader(
                title: "Download",
                column: CurrentUsageSortColumn.download,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 92, alignment: .center)

            SortableColumnHeader(
                title: "Upload",
                column: CurrentUsageSortColumn.upload,
                activeColumn: sortColumn,
                direction: sortDirection,
                alignment: .center,
                onSelect: applySort
            )
            .frame(width: 92, alignment: .center)
        }
    }

    private func shareRatio(for speedKBps: Double) -> Double {
        guard totalLiveSpeedKBps >= 0.05, speedKBps >= 0.01 else { return 0 }
        return min(1.0, max(0.0, speedKBps / totalLiveSpeedKBps))
    }

    private func applySort(_ column: CurrentUsageSortColumn, _ direction: SortDirection) {
        sortColumnRaw = column.rawValue
        sortDirectionRaw = direction.rawValue
    }

    private func sortEntries(_ list: [DeviceUsageEntry]) -> [DeviceUsageEntry] {
        let asc = (sortDirection == .ascending)
        return list.sorted { lhs, rhs in
            let order: ComparisonResult
            switch sortColumn {
            case .name:
                order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            case .share:
                order = compareDouble(lhs.totalSpeedKBps, rhs.totalSpeedKBps)
            case .download:
                order = compareDouble(lhs.downloadKBps, rhs.downloadKBps)
            case .upload:
                order = compareDouble(lhs.uploadKBps, rhs.uploadKBps)
            }

            if order != .orderedSame {
                return asc ? (order == .orderedAscending) : (order == .orderedDescending)
            }
            if lhs.lastActiveAt != rhs.lastActiveAt {
                return lhs.lastActiveAt > rhs.lastActiveAt
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func compareDouble(_ lhs: Double, _ rhs: Double) -> ComparisonResult {
        if abs(lhs - rhs) < 0.001 {
            return .orderedSame
        }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }

    private var warmingRow: some View {
        VStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text("Measuring live bandwidth…")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    private func emptyRow(symbol: String, text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }
}

private struct CurrentUsageRowView: View {
    let entry: DeviceUsageEntry
    let shareRatio: Double
    let speedUnit: SpeedUnit

    var body: some View {
        HStack(spacing: 10) {
            // Column 1: App Icon + Name
            HStack(spacing: 10) {
                if let appPath = entry.appPath {
                    Image(nsImage: AppIconCache.shared.icon(forAppPath: appPath))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 28, height: 28)
                } else {
                    Image(systemName: "terminal")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(entry.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if entry.processCount > 1 {
                        Text("\(entry.processCount) processes")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)

            // Column 2: Share Bar + %
            ShareBarCell(ratio: shareRatio)
                .frame(width: 130, alignment: .leading)

            // Column 3: Download Speed
            Text(NetworkFormatting.formatSpeed(kbps: entry.downloadKBps, unit: speedUnit))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(entry.downloadKBps >= 0.05 ? Color.green : Color.secondary)
                .lineLimit(1)
                .frame(width: 92, alignment: .center)

            // Column 4: Upload Speed
            Text(NetworkFormatting.formatSpeed(kbps: entry.uploadKBps, unit: speedUnit))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(entry.uploadKBps >= 0.05 ? Color.orange : Color.secondary)
                .lineLimit(1)
                .frame(width: 92, alignment: .center)
        }
        .padding(.vertical, 1)
    }
}

private struct ShareBarCell: View {
    let ratio: Double

    private var percentLabel: String {
        guard ratio > 0 else { return "—" }
        let pct = ratio * 100.0
        if pct < 1.0 {
            return "<1%"
        }
        return "\(Int(pct.rounded()))%"
    }

    var body: some View {
        HStack(spacing: 7) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                    if ratio > 0 {
                        Capsule()
                            .fill(Color.blue.opacity(0.85))
                            .frame(width: max(3, geo.size.width * ratio))
                    }
                }
            }
            .frame(width: 78, height: 5)

            Text(percentLabel)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(ratio > 0 ? .primary : .tertiary)
                .frame(width: 36, alignment: .trailing)
        }
    }
}
