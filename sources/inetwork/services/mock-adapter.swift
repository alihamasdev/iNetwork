import Foundation

actor MockRouterAdapter: RouterAdapter {
    nonisolated let kind: RouterAdapterKind = .mock
    private(set) var host: String = "192.168.0.1 (Demo)"
    private var uptimeSeconds: Int = 84_320

    private struct SimulatedDevice {
        let mac: String
        let ip: String
        var hostname: String
        var remark: String
        var downLimitKBps: Int
        var upLimitKBps: Int
        var isBlocked: Bool
        let isThisMac: Bool
        let baseDownKBps: Double
        let baseUpKBps: Double
    }

    private var devices: [SimulatedDevice] = [
        SimulatedDevice(mac: "A4:83:E7:11:22:33", ip: "192.168.0.112", hostname: "MacBook-Pro", remark: "MacBook-Pro", downLimitKBps: 0, upLimitKBps: 0, isBlocked: false, isThisMac: true, baseDownKBps: 820, baseUpKBps: 190),
        SimulatedDevice(mac: "5A:6F:3B:E2:9B:25", ip: "192.168.0.101", hostname: "Galaxy-S10", remark: "Galaxy-S10", downLimitKBps: 0, upLimitKBps: 0, isBlocked: false, isThisMac: false, baseDownKBps: 450, baseUpKBps: 42),
        SimulatedDevice(mac: "8E:CD:FD:90:67:28", ip: "192.168.0.104", hostname: "Unknown", remark: "Uswa", downLimitKBps: 1024, upLimitKBps: 512, isBlocked: false, isThisMac: false, baseDownKBps: 310, baseUpKBps: 28),
        SimulatedDevice(mac: "5E:95:16:DC:04:CD", ip: "192.168.0.107", hostname: "OPPO-F11-Pro", remark: "Unknown", downLimitKBps: 0, upLimitKBps: 0, isBlocked: false, isThisMac: false, baseDownKBps: 140, baseUpKBps: 18),
        SimulatedDevice(mac: "00:19:C5:44:88:12", ip: "192.168.0.109", hostname: "LivingRoom-TV", remark: "LivingRoom-TV", downLimitKBps: 2048, upLimitKBps: 0, isBlocked: false, isThisMac: false, baseDownKBps: 1480, baseUpKBps: 35),
        SimulatedDevice(mac: "B8:27:EB:99:10:02", ip: "192.168.0.115", hostname: "raspberrypi", remark: "HomeLab", downLimitKBps: 0, upLimitKBps: 0, isBlocked: false, isThisMac: false, baseDownKBps: 65, baseUpKBps: 120)
    ]

    private var wifi = WifiSettings(
        isEnabled: true,
        ssid: "Demo-WiFi-Home",
        securityMode: "wpa2-psk",
        password: "demo-password",
        hideSSID: false,
        mode: "bgn",
        channel: "6",
        currentChannel: "6",
        bandwidth: "20",
        currentBandwidth: "20",
        powerLevel: "high"
    )

    func configure(host: String, password: String?) async {
        self.host = host.isEmpty ? "192.168.0.1 (Demo)" : host
    }

    func fetchSnapshot() async throws -> RouterSnapshot {
        uptimeSeconds += 2
        var online: [LiveDevice] = []
        var blocked: [LiveDevice] = []
        var totalDown = 0.0
        var totalUp = 0.0

        for item in devices {
            if item.isBlocked {
                blocked.append(LiveDevice(
                    macAddress: item.mac,
                    ipAddress: item.ip,
                    routerHostname: item.hostname,
                    routerRemark: item.remark,
                    connectType: "wifi",
                    downloadSpeedKBps: 0,
                    uploadSpeedKBps: 0,
                    downloadLimitKBps: 0,
                    uploadLimitKBps: 0,
                    isBlocked: true,
                    isThisMac: item.isThisMac
                ))
            } else {
                let jitterDown = Double.random(in: 0.45...1.45)
                let jitterUp = Double.random(in: 0.45...1.45)
                var down = item.baseDownKBps * jitterDown
                var up = item.baseUpKBps * jitterUp
                if item.downLimitKBps > 0 {
                    down = min(down, Double(item.downLimitKBps))
                }
                if item.upLimitKBps > 0 {
                    up = min(up, Double(item.upLimitKBps))
                }
                totalDown += down
                totalUp += up

                online.append(LiveDevice(
                    macAddress: item.mac,
                    ipAddress: item.ip,
                    routerHostname: item.hostname,
                    routerRemark: item.remark,
                    connectType: "wifi",
                    downloadSpeedKBps: down,
                    uploadSpeedKBps: up,
                    downloadLimitKBps: item.downLimitKBps,
                    uploadLimitKBps: item.upLimitKBps,
                    isBlocked: false,
                    isThisMac: item.isThisMac
                ))
            }
        }

        let overview = RouterOverview(
            routerName: wifi.ssid,
            firmwareVersion: "V12.01.01.42_demo",
            wanType: "PPPOE",
            wanIP: "10.108.0.254",
            wanGateway: "10.0.0.254",
            wanMask: "255.255.255.254",
            wanDNS1: "8.8.8.8",
            wanDNS2: "8.8.4.4",
            wanMAC: "50:0F:F5:35:53:20",
            lanIP: "192.168.0.1",
            uptimeSeconds: uptimeSeconds,
            onlineCount: online.count,
            blockedCount: blocked.count,
            totalDownloadKBps: totalDown,
            totalUploadKBps: totalUp,
            isConnected: true
        )

        return RouterSnapshot(
            overview: overview,
            onlineDevices: online,
            blockedDevices: blocked,
            localhostIP: "192.168.0.112",
            fetchedAt: .now
        )
    }

    func applyDevicePolicy(_ update: DevicePolicyUpdate) async throws {
        let mac = NetworkFormatting.normalizeMAC(update.macAddress)
        guard let idx = devices.firstIndex(where: { $0.mac == mac }) else { return }
        if let name = update.customName, !name.isEmpty {
            devices[idx].remark = name
        }
        devices[idx].downLimitKBps = update.downloadLimitKBps
        devices[idx].upLimitKBps = update.uploadLimitKBps
        devices[idx].isBlocked = update.isBlocked
    }

    func simulateRouterMemoryWipe() async {
        for idx in devices.indices {
            devices[idx].remark = "Unknown"
            devices[idx].downLimitKBps = 0
            devices[idx].upLimitKBps = 0
        }
        uptimeSeconds = 5
    }

    func fetchWifiSettings() async throws -> WifiSettings {
        wifi
    }

    func updateWifiSettings(_ settings: WifiSettings) async throws {
        wifi = settings
    }

    func fetchLanWanSettings() async throws -> LanWanSettings {
        LanWanSettings(
            lanIP: "192.168.0.1",
            lanMask: "255.255.255.0",
            dhcpEnabled: true,
            dhcpStartIP: "192.168.0.100",
            dhcpEndIP: "192.168.0.200",
            lanDNS1: "192.168.0.1",
            lanDNS2: "",
            wanType: "PPPOE",
            wanIP: "10.108.0.254",
            wanMask: "255.255.255.254",
            wanGateway: "10.0.0.254",
            wanDNS1: "8.8.8.8",
            wanDNS2: "8.8.4.4",
            wanMTU: "1480"
        )
    }

    func rebootRouter() async throws {
        await simulateRouterMemoryWipe()
    }
}
