import Foundation

enum AppConfig {
    static let defaultRouterHost = "192.168.0.1"
    static let tendaUnlimitedKBps = 38_528
    static let defaultPollingInterval: TimeInterval = 2.5
    static let backgroundPollingInterval: TimeInterval = 5.0
    static let maxLiveChartPoints = 60
    static let maxPersistedSpeedSamples = 1_500
    static let maxPersistedEvents = 500
}

enum NetworkFormatting {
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

    static func formatSpeed(kbps: Double) -> String {
        let clamped = max(0, kbps)
        if clamped >= 1_048_576 {
            return String(format: "%.2f GB/s", clamped / 1_048_576.0)
        } else if clamped >= 1024 {
            return String(format: "%.2f MB/s", clamped / 1024.0)
        } else if clamped >= 100 {
            return String(format: "%.0f KB/s", clamped)
        } else {
            return String(format: "%.1f KB/s", clamped)
        }
    }

    static func formatCompactSpeed(kbps: Double) -> String {
        let clamped = max(0, kbps)
        if clamped >= 1024 {
            return String(format: "%.1fM", clamped / 1024.0)
        } else {
            return String(format: "%.0fK", clamped)
        }
    }

    static func formatLimit(kbps: Int) -> String {
        if kbps <= 0 || kbps >= AppConfig.tendaUnlimitedKBps {
            return "Unlimited"
        }
        if kbps >= 1024 {
            let mbps = Double(kbps) / 1024.0
            if mbps.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(mbps)) MB/s"
            }
            return String(format: "%.1f MB/s", mbps)
        }
        return "\(kbps) KB/s"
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
}
