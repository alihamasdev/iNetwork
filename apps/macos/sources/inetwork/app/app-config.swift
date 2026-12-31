import Foundation

enum SpeedUnit: String, CaseIterable, Identifiable, Sendable {
    case mixed = "Mixed"
    case kBps = "KB/s"
    case mbps = "Mb/s"

    var id: String { rawValue }
}

nonisolated enum AppConfig {
    static let defaultRouterHost = "192.168.0.1"
    static let tendaUnlimitedKBps = 38_528
    static let speedLimitPresetsKBps = [64, 128, 256, 512, 1024]
    static let defaultPollingInterval: TimeInterval = 2.5
    static let backgroundPollingInterval: TimeInterval = 5.0
    static let maxLiveChartPoints = 60
    static let maxPersistedSpeedSamples = 1_500
    static let maxPersistedEvents = 500
}

nonisolated enum NetworkFormatting {
    static func normalizeMAC(_ raw: String) -> String {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: "-", with: ":")
        return cleaned
    }

    static func isRandomizedMAC(_ mac: String) -> Bool {
        let normalized = normalizeMAC(mac)
        let components = normalized.split(separator: ":")
        guard let firstHex = components.first,
              let firstByte = UInt8(firstHex, radix: 16) else {
            return false
        }
        // Bit 1 (0x02) indicates a Locally Administered Address (randomized MAC)
        // Bit 0 (0x01) is multicast; unicast randomized MACs have bit 1 set and bit 0 clear.
        return (firstByte & 0x02) != 0 && (firstByte & 0x01) == 0
    }

    static func formatSpeed(kbps: Double, unit: SpeedUnit = .mixed) -> String {
        let clamped = max(0, kbps)
        switch unit {
        case .mixed:
            if clamped >= 1_048_576 {
                return String(format: "%.2f GB/s", clamped / 1_048_576.0)
            } else if clamped >= 1024 {
                return String(format: "%.2f MB/s", clamped / 1024.0)
            } else if clamped >= 128 {
                return String(format: "%.1f Mb/s", clamped / 128.0)
            } else if clamped >= 100 {
                return String(format: "%.0f KB/s", clamped)
            } else {
                return String(format: "%.1f KB/s", clamped)
            }
        case .kBps:
            if clamped >= 1_048_576 {
                return String(format: "%.2f GB/s", clamped / 1_048_576.0)
            } else if clamped >= 1024 {
                return String(format: "%.2f MB/s", clamped / 1024.0)
            } else if clamped >= 100 {
                return String(format: "%.0f KB/s", clamped)
            } else {
                return String(format: "%.1f KB/s", clamped)
            }
        case .mbps:
            let mbps = clamped / 128.0
            if mbps >= 100 {
                return String(format: "%.0f Mb/s", mbps)
            } else {
                return String(format: "%.1f Mb/s", mbps)
            }
        }
    }

    static func formatCompactSpeed(kbps: Double, unit: SpeedUnit = .mixed) -> String {
        let clamped = max(0, kbps)
        switch unit {
        case .mixed:
            if clamped >= 1024 {
                return String(format: "%.1fM", clamped / 1024.0)
            } else if clamped >= 128 {
                return String(format: "%.1fMb", clamped / 128.0)
            } else {
                return String(format: "%.0fK", clamped)
            }
        case .kBps:
            if clamped >= 1024 {
                return String(format: "%.1fM", clamped / 1024.0)
            } else {
                return String(format: "%.0fK", clamped)
            }
        case .mbps:
            return String(format: "%.1fMb", clamped / 128.0)
        }
    }

    static func formatLimit(kbps: Int, unit: SpeedUnit = .mixed) -> String {
        if kbps <= 0 || kbps >= AppConfig.tendaUnlimitedKBps {
            return "Unlimited"
        }
        switch unit {
        case .mixed:
            if kbps >= 1024 {
                return "\(formatTrimmedDecimal(Double(kbps) / 1024.0)) MB/s"
            } else if kbps >= 128 {
                return "\(formatTrimmedDecimal(Double(kbps) / 128.0)) Mb/s"
            }
            return "\(kbps) KB/s"
        case .kBps:
            if kbps >= 1024 {
                return "\(formatTrimmedDecimal(Double(kbps) / 1024.0)) MB/s"
            }
            return "\(kbps) KB/s"
        case .mbps:
            return "\(formatTrimmedDecimal(Double(kbps) / 128.0)) Mb/s"
        }
    }

    private static func formatTrimmedDecimal(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(rounded))"
        }
        if (rounded * 10).truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.1f", rounded)
        }
        return String(format: "%.2f", rounded)
    }

    static func formatUptime(seconds: Int) -> String {
        let safe = max(0, seconds)
        let days = safe / 86_400
        let hours = (safe % 86_400) / 3_600
        let minutes = (safe % 3_600) / 60

        if days > 0 {
            return "\(days)d \(hours)h \(minutes)m"
        } else if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }

    static func formatBytes(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value >= 1_073_741_824 {
            return String(format: "%.2f GB", value / 1_073_741_824.0)
        } else if value >= 1_048_576 {
            return String(format: "%.1f MB", value / 1_048_576.0)
        } else if value >= 1024 {
            return String(format: "%.1f KB", value / 1024.0)
        } else {
            return "\(bytes) B"
        }
    }
}
