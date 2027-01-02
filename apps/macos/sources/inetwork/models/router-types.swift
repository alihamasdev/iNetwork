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

    func withLimits(downloadKBps: Int, uploadKBps: Int) -> LiveDevice {
        LiveDevice(
            macAddress: macAddress,
            ipAddress: ipAddress,
            routerHostname: routerHostname,
            routerRemark: routerRemark,
            connectType: connectType,
            downloadSpeedKBps: downloadSpeedKBps,
            uploadSpeedKBps: uploadSpeedKBps,
            downloadLimitKBps: downloadKBps,
            uploadLimitKBps: uploadKBps,
            isBlocked: isBlocked,
            isThisMac: isThisMac
        )
    }
}

struct RouterOverview: Sendable, Equatable {
    let onlineCount: Int
    let blockedCount: Int
    let totalDownloadKBps: Double
    let totalUploadKBps: Double
    let isConnected: Bool
    let hasInternet: Bool
    let wanConnectStatus: String

    var internetStatus: InternetConnectionStatus {
        InternetConnectionStatus(statusCode: wanConnectStatus)
    }

    static let empty = RouterOverview(
        onlineCount: 0,
        blockedCount: 0,
        totalDownloadKBps: 0,
        totalUploadKBps: 0,
        isConnected: false,
        hasInternet: false,
        wanConnectStatus: ""
    )
}

struct RouterStatusSnapshot: Sendable, Equatable {
    let overview: RouterOverview
    let fetchedAt: Date
}

struct RouterQosSnapshot: Sendable, Equatable {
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

struct StaticIPReservation: Identifiable, Sendable, Equatable {
    var id: String { macAddress }
    let ipAddress: String
    let macAddress: String
    let remark: String

    var lastOctet: Int? {
        guard let last = ipAddress.split(separator: ".").last else { return nil }
        return Int(last)
    }
}

nonisolated struct DhcpPoolConfig: Sendable, Equatable {
    let lanIP: String
    let prefix: String
    let startHost: Int
    let endHost: Int

    static let defaultTenda = DhcpPoolConfig(
        lanIP: "192.168.0.1",
        prefix: "192.168.0.",
        startHost: 100,
        endHost: 200
    )

    static func parse(lanIP: String, startIP: String, endIP: String) -> DhcpPoolConfig {
        let lanParts = lanIP.split(separator: ".")
        let startParts = startIP.split(separator: ".")
        let endParts = endIP.split(separator: ".")

        let prefix: String
        if lanParts.count == 4 {
            prefix = "\(lanParts[0]).\(lanParts[1]).\(lanParts[2])."
        } else if startParts.count == 4 {
            prefix = "\(startParts[0]).\(startParts[1]).\(startParts[2])."
        } else {
            prefix = "192.168.0."
        }

        let startHost = startParts.count == 4 ? (Int(startParts[3]) ?? 100) : 100
        let endHost = endParts.count == 4 ? (Int(endParts[3]) ?? 200) : 200
        let normalizedStart = min(max(startHost, 1), 254)
        let normalizedEnd = min(max(endHost, normalizedStart), 254)

        return DhcpPoolConfig(
            lanIP: lanIP.isEmpty ? "\(prefix)1" : lanIP,
            prefix: prefix,
            startHost: normalizedStart,
            endHost: normalizedEnd
        )
    }

    func fullIP(forHost hostOctet: Int) -> String {
        "\(prefix)\(hostOctet)"
    }
}

struct StaticIPSnapshot: Sendable, Equatable {
    let reservations: [StaticIPReservation]
    let dhcpPool: DhcpPoolConfig
}

enum PortForwardingProtocol: String, CaseIterable, Identifiable, Sendable {
    case both = "both"
    case tcp = "tcp"
    case udp = "udp"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .both: "TCP & UDP"
        case .tcp: "TCP"
        case .udp: "UDP"
        }
    }
}

struct PortForwardingRule: Identifiable, Sendable, Equatable {
    var id: String { "\(externalPort)-\(internalIP)-\(internalPort)-\(protocolType.rawValue)" }
    let internalIP: String
    let internalPort: Int
    let externalPort: Int
    let protocolType: PortForwardingProtocol
}

struct PortForwardingSnapshot: Sendable, Equatable {
    let rules: [PortForwardingRule]
    let dhcpPool: DhcpPoolConfig
}

nonisolated enum WifiRelayMode: String, Sendable, Equatable {
    case disabled
    case wisp
    case universalRepeater = "client+ap"
    case ap

    init(rawRelayType: String) {
        switch rawRelayType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "wisp":
            self = .wisp
        case "client+ap":
            self = .universalRepeater
        case "ap":
            self = .ap
        default:
            self = .disabled
        }
    }

    var displayName: String {
        switch self {
        case .disabled: "Router Mode"
        case .wisp: "WISP Mode"
        case .universalRepeater: "Universal Repeater Mode"
        case .ap: "AP Mode"
        }
    }

    var locksWirelessChannel: Bool {
        self == .wisp || self == .universalRepeater
    }

    func unsupportedMessage(for featureName: String) -> String {
        switch self {
        case .wisp:
            return "This router is connected wirelessly using WISP mode instead of a WAN Ethernet cable, so wired Internet (WAN) settings are not used."
        case .universalRepeater:
            return "\(featureName) is disabled while this router is in Universal Repeater mode because DHCP, NAT, and QoS are handled by the parent router. Switch the repeater to WISP mode if you want to manage repeater clients independently."
        case .ap:
            return "\(featureName) is disabled while this router is in AP mode because routing, DHCP, and QoS are handled by the parent router. Switch to WISP mode if you want to manage clients independently."
        case .disabled:
            return ""
        }
    }
}

struct RouterManagementInfo: Sendable, Equatable {
    var firmwareVersion: String
    var autoMaintenanceEnabled: Bool
    var isRepeaterMode: Bool
    var wifiRelayType: String = "disabled"
}

nonisolated enum InternetConnectionType: String, CaseIterable, Identifiable, Sendable {
    case pppoe = "pppoe"
    case pppoe2 = "pppoe2"
    case staticIP = "static"
    case dhcp = "dhcp"
    case pptp = "pptp"
    case l2tp = "l2tp"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pppoe: "PPPoE"
        case .pppoe2: "PPPoE Russia"
        case .staticIP: "Static IP"
        case .dhcp: "Dynamic IP"
        case .pptp: "PPTP/PPTP Russia"
        case .l2tp: "L2TP/L2TP Russia"
        }
    }

    var mtuRange: ClosedRange<Int> {
        switch self {
        case .pppoe, .pppoe2: 576...1492
        case .staticIP, .dhcp: 576...1500
        case .pptp, .l2tp: 576...1452
        }
    }

    var supportsAddressType: Bool {
        switch self {
        case .pppoe2, .pptp, .l2tp: true
        case .pppoe, .staticIP, .dhcp: false
        }
    }

    var defaultMTU: String {
        switch self {
        case .pppoe, .pppoe2: "1480"
        case .staticIP, .dhcp: "1500"
        case .pptp, .l2tp: "1452"
        }
    }
}

enum InternetAddressType: String, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case manual = "manual"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: "Dynamic IP Address"
        case .manual: "Static IP Address"
        }
    }
}

struct InternetManualIPSettings: Sendable, Equatable {
    var ipAddress: String = ""
    var subnetMask: String = ""
    var defaultGateway: String = ""
    var preferredDNS: String = ""
    var alternateDNS: String = ""
}

struct InternetProfileConfig: Sendable, Equatable {
    var serverAddr: String = ""
    var userName: String = ""
    var password: String = ""
    var mtu: String = ""
    var serverName: String = ""
    var serviceName: String = ""
    var ipType: InternetAddressType = .auto
    var staticIP: InternetManualIPSettings = .init()
}

nonisolated struct InternetConnectionStatus: Sendable, Equatable {
    let statusCode: String
    let lanWanIPConflict: Bool
    let newLanIP: String

    init(statusCode: String, lanWanIPConflict: Bool = false, newLanIP: String = "") {
        self.statusCode = statusCode
        self.lanWanIPConflict = lanWanIPConflict
        self.newLanIP = newLanIP
    }

    enum Tone: Sendable, Equatable {
        case connected
        case connecting
        case error
    }

    var tone: Tone {
        guard statusCode.count >= 2 else { return .error }
        let idx = statusCode.index(statusCode.startIndex, offsetBy: 1)
        switch statusCode[idx] {
        case "3": return .connected
        case "2": return .connecting
        default: return .error
        }
    }

    var messageCode: String {
        guard statusCode.count >= 7 else { return "" }
        let start = statusCode.index(statusCode.startIndex, offsetBy: 3)
        let end = statusCode.index(statusCode.startIndex, offsetBy: 7)
        return String(statusCode[start..<end])
    }

    var isCloneMacSuggested: Bool {
        messageCode == "0205"
    }

    var message: String {
        switch messageCode {
        case "0101", "0201", "0301", "0501", "0601", "0801":
            "WAN port disconnected! Please connect an Ethernet cable with Internet connectivity to the port."
        case "0102", "0202", "0302", "0502", "0602", "0802":
            "Disconnected"
        case "0103", "0203":
            "Connecting... Detecting the Internet..."
        case "0104", "0204":
            "Connected... Accessing the Internet..."
        case "0105":
            "Internet is inaccessible. Please contact your ISP."
        case "0106", "0206", "0306", "0506", "0606", "0806", "1306":
            "You can access the Internet."
        case "0205":
            "The router has obtained a valid IP address but cannot access the Internet. Try cloning your MAC address, reconfiguring on another computer, or contacting your ISP."
        case "0207", "1207":
            "IP conflict! Please change the LAN IP address."
        case "0208", "0308", "0508", "0608", "0808", "1208", "1308":
            "Error: No response from the remote server. Please contact your ISP."
        case "0303", "0503", "0603", "0803", "1303":
            "Checking the user name and password... Please wait 1-5 minutes."
        case "0304", "0504", "0604", "0804", "1304":
            "Dial-up connection succeeded. Accessing the Internet..."
        case "0305", "0505", "0605", "0805", "1305":
            "Dial-up connection succeeded but the internet is inaccessible. Please contact your ISP."
        case "0307", "0507", "0607", "0807", "1307":
            "Failed! Please confirm your user name and password and try again."
        case "1102", "1202", "1302":
            "No bridge in WISP mode."
        case "1103", "1203":
            "Bridging in WISP mode..."
        case "1104", "1204":
            "Bridged successfully in WISP mode. Accessing the internet..."
        case "1105":
            "Internet is inaccessible. Please contact your ISP."
        case "1106", "1206":
            "Connected! You can access the Internet."
        case "1107", "1209", "1309", "2107", "2209", "2309":
            "The WiFi password of the upstream device is incorrect."
        case "1205":
            "An IP address is obtained but the internet is inaccessible. Please contact your ISP."
        case "2102", "2202", "2302":
            "No bridge in Universal Repeater mode."
        case "2103", "2203", "2303":
            "Bridging in Universal Repeater mode..."
        case "2104", "2204", "2304":
            "Bridged successfully in Universal Repeater mode."
        default:
            statusCode.isEmpty ? "Unknown" : "Status code: \(statusCode)"
        }
    }
}

struct InternetSettingsSnapshot: Sendable, Equatable {
    var activeWanType: InternetConnectionType
    var profiles: [InternetConnectionType: InternetProfileConfig]
    var lanIP: String
    var lanMask: String
    var hostMAC: String
    var connectionStatus: InternetConnectionStatus

    func profile(for type: InternetConnectionType) -> InternetProfileConfig {
        profiles[type] ?? InternetProfileConfig(mtu: type.defaultMTU)
    }
}

enum RouterError: LocalizedError, Sendable {
    case invalidHost(String)
    case unreachable(host: String, underlying: String)
    case quickSetupRequired(setupURL: URL)
    case authenticationRequired
    case authenticationFailed
    case maxAdminsReached(host: String)
    case invalidResponse(endpoint: String)
    case saveFailed(action: String, reason: String)

    var errorDescription: String? {
        switch self {
        case .invalidHost(let host):
            "“\(host)” is not a valid router address. Enter an IP like 192.168.0.1 and try again."
        case .unreachable(let host, _):
            "Couldn’t reach your router at \(host). Your saved device names are safe—check that this Mac is connected to your Tenda Wi-Fi and try again."
        case .quickSetupRequired:
            "Your router hasn’t completed initial setup yet. Finish the Quick Setup page in your browser to continue."
        case .authenticationRequired:
            "Your router requires an admin password. Enter it in Router Settings → Connection to resume live monitoring."
        case .authenticationFailed:
            "The router rejected the admin password. Double-check your password in Router Settings and try again."
        case .maxAdminsReached(let host):
            "4 administrators are currently logged in to \(host). Close another Tenda Web tab or wait a few minutes."
        case .invalidResponse(let endpoint):
            "The router returned an unexpected response from \(endpoint). Check your Wi-Fi connection to \(AppConfig.defaultRouterHost) and try again."
        case .saveFailed(let action, let reason):
            "Couldn’t \(action) on the router (\(reason)). Your local settings were kept—try saving again."
        }
    }
}
