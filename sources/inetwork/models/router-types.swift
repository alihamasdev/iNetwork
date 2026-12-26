import Foundation

enum DeviceCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case phone
    case laptop
    case desktop
    case tablet
    case tv
    case console
    case iot
    case router
    case unknown

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .phone: "Phone"
        case .laptop: "Laptop"
        case .desktop: "Desktop"
        case .tablet: "Tablet"
        case .tv: "Smart TV"
        case .console: "Gaming Console"
        case .iot: "Smart Home / IoT"
        case .router: "Network Device"
        case .unknown: "Other Device"
        }
    }

    var symbolName: String {
        switch self {
        case .phone: "iphone"
        case .laptop: "laptopcomputer"
        case .desktop: "desktopcomputer"
        case .tablet: "ipad"
        case .tv: "appletv"
        case .console: "gamecontroller"
        case .iot: "homekit"
        case .router: "wifi.router"
        case .unknown: "network"
        }
    }
}

struct LiveDevice: Identifiable, Sendable, Equatable {
    var id: String { macAddress }
    let macAddress: String
    let ipAddress: String
    let routerHostname: String
    let routerRemark: String
    let connectType: String
    let downloadSpeedKBps: Double
    let uploadSpeedKBps: Double
    let downloadLimitKBps: Int   // 0 means unlimited
    let uploadLimitKBps: Int     // 0 means unlimited
    let isBlocked: Bool
    let isThisMac: Bool

    var isUnlimitedDownload: Bool {
        downloadLimitKBps <= 0 || downloadLimitKBps >= AppConfig.tendaUnlimitedKBps
    }

    var isUnlimitedUpload: Bool {
        uploadLimitKBps <= 0 || uploadLimitKBps >= AppConfig.tendaUnlimitedKBps
    }

    var hasActiveLimit: Bool {
        !isBlocked && (!isUnlimitedDownload || !isUnlimitedUpload)
    }
}

struct RouterOverview: Sendable, Equatable {
    let routerName: String
    let firmwareVersion: String
    let wanType: String
    let wanIP: String
    let wanGateway: String
    let wanMask: String
    let wanDNS1: String
    let wanDNS2: String
    let wanMAC: String
    let lanIP: String
    let uptimeSeconds: Int
    let onlineCount: Int
    let blockedCount: Int
    let totalDownloadKBps: Double
    let totalUploadKBps: Double
    let isConnected: Bool

    static let empty = RouterOverview(
        routerName: "Tenda Router",
        firmwareVersion: "—",
        wanType: "—",
        wanIP: "—",
        wanGateway: "—",
        wanMask: "—",
        wanDNS1: "—",
        wanDNS2: "—",
        wanMAC: "—",
        lanIP: AppConfig.defaultRouterHost,
        uptimeSeconds: 0,
        onlineCount: 0,
        blockedCount: 0,
        totalDownloadKBps: 0,
        totalUploadKBps: 0,
        isConnected: false
    )
}

struct RouterSnapshot: Sendable, Equatable {
    let overview: RouterOverview
    let onlineDevices: [LiveDevice]
    let blockedDevices: [LiveDevice]
    let localhostIP: String
    let fetchedAt: Date
}

struct WifiSettings: Sendable, Equatable {
    var isEnabled: Bool
    var ssid: String
    var securityMode: String     // "none", "wpa-psk", "wpa2-psk", "wpawpa2-psk"
    var password: String
    var hideSSID: Bool
    var mode: String             // "bgn", "bg", "b", "g"
    var channel: String          // "0" (Auto) or "1".."11"
    var currentChannel: String
    var bandwidth: String        // "auto", "20", "40"
    var currentBandwidth: String
    var powerLevel: String       // "high", "middle", "low"
}

struct LanWanSettings: Sendable, Equatable {
    var lanIP: String
    var lanMask: String
    var dhcpEnabled: Bool
    var dhcpStartIP: String
    var dhcpEndIP: String
    var lanDNS1: String
    var lanDNS2: String
    var wanType: String
    var wanIP: String
    var wanMask: String
    var wanGateway: String
    var wanDNS1: String
    var wanDNS2: String
    var wanMTU: String
}

enum RouterError: LocalizedError, Sendable {
    case invalidHost(String)
    case unreachable(host: String, underlying: String)
    case authenticationRequired
    case authenticationFailed
    case invalidResponse(endpoint: String)
    case saveFailed(action: String, reason: String)

    var errorDescription: String? {
        switch self {
        case .invalidHost(let host):
            "“\(host)” is not a valid router address. Enter an IP like 192.168.0.1 and try again."
        case .unreachable(let host, _):
            "Couldn’t reach your router at \(host). Your saved device names are safe—check that this Mac is connected to your Tenda Wi-Fi and try again."
        case .authenticationRequired:
            "Your router requires an admin password. Enter it in Router Settings → Connection to resume live monitoring."
        case .authenticationFailed:
            "The router rejected the admin password. Double-check your password in Router Settings and try again."
        case .invalidResponse(let endpoint):
            "The router returned an unexpected response from \(endpoint). Check your Wi-Fi connection to \(AppConfig.defaultRouterHost) and try again."
        case .saveFailed(let action, let reason):
            "Couldn’t \(action) on the router (\(reason)). Your local settings were kept—try saving again."
        }
    }
}
