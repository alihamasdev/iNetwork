import Foundation

final class OuiVendorService: Sendable {
    static let shared = OuiVendorService()
    private let vendors: [String: String]

    private init() {
        var map: [String: String] = [:]
        if let url = Bundle.module.url(forResource: "oui-vendors", withExtension: "json"),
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

    func guessCategory(hostname: String, vendor: String?, isThisMac: Bool) -> DeviceCategory {
        if isThisMac { return .laptop }
        let h = hostname.lowercased()
        let v = (vendor ?? "").lowercased()

        if h.contains("iphone") || h.contains("galaxy") || h.contains("oppo") || h.contains("pixel") || h.contains("redmi") || h.contains("vivo") || h.contains("oneplus") || h.contains("android") {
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
