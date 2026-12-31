import Foundation

nonisolated final class OuiVendorService: Sendable {
    static let shared = OuiVendorService()
    private let vendors: [String: String]

    private init() {
        var map: [String: String] = [:]
        let candidateURLs: [URL?] = [
            Bundle.main.url(forResource: "oui-vendors", withExtension: "json"),
            URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent() // services
                .deletingLastPathComponent() // inetwork
                .deletingLastPathComponent() // sources
                .deletingLastPathComponent() // macos
                .deletingLastPathComponent() // apps
                .deletingLastPathComponent() // repo root
                .appendingPathComponent("shared/oui-vendors.json")
        ]

        if let url = candidateURLs.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0.path) }),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            for (k, v) in decoded {
                map[k.uppercased()] = v
            }
        }
        self.vendors = map
    }

    func lookupVendor(mac: String) -> String? {
        let normalized = NetworkFormatting.normalizeMAC(mac)
        let parts = normalized.split(separator: ":")
        guard parts.count >= 3 else { return nil }
        let prefix = "\(parts[0]):\(parts[1]):\(parts[2])"
        return vendors[prefix]
    }

    func inferModel(hostname: String, vendor: String?, isThisMac: Bool) -> String {
        if isThisMac {
            return "Mac"
        }
        let trimmed = hostname.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        // Ignore generic/non-model hostnames
        let ignored: Set<String> = ["unknown", "wlan0", "localhost", "android", "dhcp", "host", ""]
        if ignored.contains(lower) || lower.hasPrefix("android-") {
            return vendor ?? ""
        }

        // Convert hyphen/underscore hostnames like "Galaxy-S10" or "OPPO-F11-Pro" -> "Galaxy S10", "OPPO F11 Pro"
        let cleaned = trimmed
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { token -> String in
                let s = String(token)
                let l = s.lowercased()
                if l == "iphone" { return "iPhone" }
                if l == "ipad" { return "iPad" }
                if l == "macbook" { return "MacBook" }
                if l == "imac" { return "iMac" }
                if l == "oppo" { return "OPPO" }
                if l == "vivo" { return "Vivo" }
                if l == "redmi" { return "Redmi" }
                if l == "galaxy" { return "Galaxy" }
                if l == "pro" { return "Pro" }
                if l == "max" { return "Max" }
                if l == "ultra" { return "Ultra" }
                if l == "plus" { return "Plus" }
                if l == "air" { return "Air" }
                if l == "mini" { return "Mini" }
                if l == "tv" { return "TV" }
                // Keep all-caps model codes (e.g. "S10", "F11", "F19", "A54") uppercase
                if s.rangeOfCharacter(from: .decimalDigits) != nil {
                    return s.uppercased()
                }
                return s
            }
            .joined(separator: " ")

        return cleaned
    }

    func guessCategory(hostname: String, vendor: String?, isThisMac: Bool) -> DeviceCategory {
        if isThisMac { return .laptop }
        let h = hostname.lowercased()
        let v = (vendor ?? "").lowercased()

        if h.contains("iphone") || h.contains("galaxy") || h.contains("oppo") || h.contains("pixel") || h.contains("redmi") || h.contains("vivo") || h.contains("oneplus") || h.contains("android") || h.contains("realme") || h.contains("xiaomi") || h.contains("tecno") || h.contains("infinix") {
            return .phone
        }
        if h.contains("ipad") || h.contains("tab") {
            return .tablet
        }
        if h.contains("macbook") || h.contains("laptop") || h.contains("thinkpad") || h.contains("xps") {
            return .laptop
        }
        if h.contains("imac") || h.contains("desktop") || h.contains("pc") {
            return .desktop
        }
        if h.contains("tv") || h.contains("roku") || h.contains("chromecast") || h.contains("firetv") {
            return .tv
        }
        if h.contains("playstation") || h.contains("ps5") || h.contains("ps4") || h.contains("xbox") || h.contains("nintendo") || v.contains("nintendo") {
            return .console
        }
        if v.contains("espressif") || v.contains("philips hue") || v.contains("sonos") || h.contains("esp") || h.contains("cam") {
            return .iot
        }
        if v.contains("tenda") || v.contains("tp-link") || v.contains("ubiquiti") {
            return .router
        }
        return .unknown
    }
}
