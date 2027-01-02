import Foundation

actor TendaRouterAdapter: RouterAdapter {
    nonisolated let kind: RouterAdapterKind = .tendaF3
    private(set) var host: String
    private var password: String?
    private let session: URLSession
    private let decoder = JSONDecoder()

    init(host: String = AppConfig.defaultRouterHost, password: String? = nil) {
        self.host = host
        self.password = password

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 10
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        self.session = URLSession(configuration: config)
    }

    func configure(host: String, password: String?) async {
        self.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        self.password = password
    }

    func fetchStatus() async throws -> RouterStatusSnapshot {
        let rawStatus = try await performGET(
            path: "/goform/getStatus",
            modules: "internetStatus,deviceStatistics"
        )

        guard let statusPayload = try? decoder.decode(TendaStatusResponse.self, from: rawStatus) else {
            throw RouterError.invalidResponse(endpoint: "getStatus")
        }

        let stats = statusPayload.deviceStastics
        let wanStatus = statusPayload.internetStatus?.wanConnectStatus ?? ""
        let internetStatus = InternetConnectionStatus(statusCode: wanStatus)

        let overview = RouterOverview(
            onlineCount: Int(stats?.statusOnlineNumber ?? "") ?? 0,
            blockedCount: Int(stats?.statusBlackNum ?? "") ?? 0,
            totalDownloadKBps: Double(stats?.statusDownSpeed ?? "0") ?? 0,
            totalUploadKBps: Double(stats?.statusUpSpeed ?? "0") ?? 0,
            isConnected: true,
            hasInternet: internetStatus.tone == .connected,
            wanConnectStatus: wanStatus
        )

        return RouterStatusSnapshot(
            overview: overview,
            fetchedAt: .now
        )
    }

    func fetchQos() async throws -> RouterQosSnapshot {
        let rawQos = try await performGET(
            path: "/goform/getQos",
            modules: "localhost,onlineList,blackList"
        )

        guard let qosPayload = try? decoder.decode(TendaQosResponse.self, from: rawQos) else {
            throw RouterError.invalidResponse(endpoint: "getQos")
        }

        let localhostIP = qosPayload.localhost?.localhost ?? ""

        let onlineDevices: [LiveDevice] = (qosPayload.onlineList ?? []).map { item in
            let mac = NetworkFormatting.normalizeMAC(item.qosListMac ?? "")
            let rawDownLimit = Int(Double(item.qosListDownLimit ?? "0") ?? 0)
            let rawUpLimit = Int(Double(item.qosListUpLimit ?? "0") ?? 0)
            let normalizedDownLimit = rawDownLimit >= AppConfig.tendaUnlimitedKBps ? 0 : max(0, rawDownLimit)
            let normalizedUpLimit = rawUpLimit >= AppConfig.tendaUnlimitedKBps ? 0 : max(0, rawUpLimit)
            let ip = item.qosListIP ?? ""

            return LiveDevice(
                macAddress: mac,
                ipAddress: ip,
                routerHostname: item.qosListHostname ?? "Unknown",
                routerRemark: item.qosListRemark ?? "",
                connectType: item.qosListConnectType ?? "wifi",
                downloadSpeedKBps: Double(item.qosListDownSpeed ?? "0") ?? 0,
                uploadSpeedKBps: Double(item.qosListUpSpeed ?? "0") ?? 0,
                downloadLimitKBps: normalizedDownLimit,
                uploadLimitKBps: normalizedUpLimit,
                isBlocked: (item.qosListAccess ?? "true").lowercased() == "false",
                isThisMac: !localhostIP.isEmpty && ip == localhostIP
            )
        }

        let blockedDevices: [LiveDevice] = (qosPayload.blackList ?? []).map { item in
            let mac = NetworkFormatting.normalizeMAC(item.qosListMac ?? "")
            return LiveDevice(
                macAddress: mac,
                ipAddress: item.qosListIP ?? "",
                routerHostname: item.qosListHostname ?? "Unknown",
                routerRemark: item.qosListRemark ?? "",
                connectType: item.qosListConnectType ?? "wifi",
                downloadSpeedKBps: 0,
                uploadSpeedKBps: 0,
                downloadLimitKBps: 0,
                uploadLimitKBps: 0,
                isBlocked: true,
                isThisMac: false
            )
        }

        return RouterQosSnapshot(
            onlineDevices: onlineDevices,
            blockedDevices: blockedDevices,
            localhostIP: localhostIP,
            fetchedAt: .now
        )
    }

    func applyDevicePolicy(_ update: DevicePolicyUpdate) async throws {
        // Always fetch the latest onlineList + blackList so we never wipe other devices' policies.
        let rawQos = try await performGET(
            path: "/goform/getQos",
            modules: "localhost,onlineList,blackList"
        )
        guard let qosPayload = try? decoder.decode(TendaQosResponse.self, from: rawQos) else {
            throw RouterError.invalidResponse(endpoint: "getQos")
        }

        let targetMAC = NetworkFormatting.normalizeMAC(update.macAddress)
        var allItems: [TendaQosDeviceItem] = []
        if let online = qosPayload.onlineList {
            allItems.append(contentsOf: online)
        }
        if let blocked = qosPayload.blackList {
            allItems.append(contentsOf: blocked)
        }

        var rows: [String] = []
        var foundTarget = false

        for item in allItems {
            let mac = NetworkFormatting.normalizeMAC(item.qosListMac ?? "")
            let hostname = sanitizeField(item.qosListHostname ?? "Unknown")

            if mac == targetMAC {
                foundTarget = true
                let remark = sanitizeRemark(update.customName, hostname: hostname)
                let access = update.isBlocked ? "false" : "true"
                let upVal = encodeLimit(kbps: update.uploadLimitKBps, isBlocked: update.isBlocked)
                let downVal = encodeLimit(kbps: update.downloadLimitKBps, isBlocked: update.isBlocked)
                rows.append("\(hostname)\t\(remark)\t\(mac.lowercased())\t\(upVal)\t\(downVal)\t\(access)")
            } else {
                let rawRemark = item.qosListRemark ?? ""
                let remark = sanitizeRemark(rawRemark, hostname: hostname)
                let isBlocked = (item.qosListAccess ?? "true").lowercased() == "false"
                let upInt = Int(Double(item.qosListUpLimit ?? "0") ?? 0)
                let downInt = Int(Double(item.qosListDownLimit ?? "0") ?? 0)
                let upVal = encodeLimit(kbps: upInt >= AppConfig.tendaUnlimitedKBps ? 0 : upInt, isBlocked: isBlocked)
                let downVal = encodeLimit(kbps: downInt >= AppConfig.tendaUnlimitedKBps ? 0 : downInt, isBlocked: isBlocked)
                let access = isBlocked ? "false" : "true"
                rows.append("\(hostname)\t\(remark)\t\(mac.lowercased())\t\(upVal)\t\(downVal)\t\(access)")
            }
        }

        if !foundTarget {
            let hostname = "Unknown"
            let remark = sanitizeRemark(update.customName, hostname: hostname)
            let access = update.isBlocked ? "false" : "true"
            let upVal = encodeLimit(kbps: update.uploadLimitKBps, isBlocked: update.isBlocked)
            let downVal = encodeLimit(kbps: update.downloadLimitKBps, isBlocked: update.isBlocked)
            rows.append("\(hostname)\t\(remark)\t\(targetMAC.lowercased())\t\(upVal)\t\(downVal)\t\(access)")
        }

        let qosListString = rows.joined(separator: "\n")
        let responseData = try await performPOST(
            path: "/goform/setQos",
            fields: [
                ("module1", "qosList"),
                ("qosList", qosListString)
            ]
        )

        if let text = String(data: responseData, encoding: .utf8),
           text.contains("errCode") && !text.contains("\"errCode\":\"0\"") && !text.contains("\"errCode\":0") && !text.contains("100") {
            throw RouterError.saveFailed(action: "update device policy", reason: "router returned \(text.prefix(80))")
        }
    }

    func fetchWifiSettings() async throws -> WifiSettings {
        let data = try await performGET(
            path: "/goform/getWifi",
            modules: "wifiEn,wifiBasicCfg,wifiAdvCfg,wifiPower"
        )
        guard let payload = try? decoder.decode(TendaWifiResponse.self, from: data) else {
            throw RouterError.invalidResponse(endpoint: "getWifi")
        }

        let rawSec = (payload.wifiBasicCfg?.wifiSecurityMode ?? "wpa&wpa2")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let normalizedSec = rawSec == "wpawpa2-psk" ? "wpa&wpa2" : rawSec

        return WifiSettings(
            isEnabled: (payload.wifiEn?.wifiEn ?? "true").lowercased() == "true",
            ssid: payload.wifiBasicCfg?.wifiSSID ?? "",
            securityMode: normalizedSec,
            password: payload.wifiBasicCfg?.wifiPwd ?? "",
            hideSSID: (payload.wifiBasicCfg?.wifiHideSSID ?? "false").lowercased() == "true",
            mode: payload.wifiAdvCfg?.wifiMode ?? "bgn",
            channel: payload.wifiAdvCfg?.wifiChannel ?? "0",
            currentChannel: payload.wifiAdvCfg?.wifiChannelCurrent ?? "—",
            bandwidth: payload.wifiAdvCfg?.wifiBandwidth ?? "auto",
            currentBandwidth: payload.wifiAdvCfg?.wifiBandwidthCurrent ?? "—",
            powerLevel: payload.wifiPower?.wifiPower ?? "high"
        )
    }

    func updateWifiSettings(_ settings: WifiSettings) async throws {
        var fields: [(String, String)] = [
            ("module1", "wifiEn"),
            ("wifiEn", settings.isEnabled ? "true" : "false"),
            ("module2", "wifiBasicCfg"),
            ("wifiSSID", settings.ssid),
            ("wifiSecurityMode", settings.securityMode),
            ("wifiPwd", settings.securityMode == "none" ? "" : settings.password),
            ("wifiHideSSID", settings.hideSSID ? "true" : "false"),
            ("module3", "wifiAdvCfg"),
            ("wifiMode", settings.mode),
            ("wifiChannel", settings.channel),
            ("wifiBandwidth", settings.bandwidth)
        ]
        if !settings.powerLevel.isEmpty {
            fields.append(("module4", "wifiPower"))
            fields.append(("wifiPower", settings.powerLevel))
        }
        _ = try await performPOST(path: "/goform/setWifi", fields: fields)
    }

    func fetchLanWanSettings() async throws -> LanWanSettings {
        let data = try await performGET(
            path: "/goform/getWAN",
            modules: "lanCfg,wanBasicCfg,wanAdvCfg,internetStatus"
        )
        guard let payload = try? decoder.decode(TendaWanResponse.self, from: data) else {
            throw RouterError.invalidResponse(endpoint: "getWAN")
        }

        return LanWanSettings(
            lanIP: payload.lanCfg?.lanIP ?? host,
            lanMask: payload.lanCfg?.lanMask ?? "255.255.255.0",
            dhcpEnabled: (payload.lanCfg?.dhcpEn ?? "true").lowercased() == "true",
            dhcpStartIP: payload.lanCfg?.lanDhcpStartIP ?? "192.168.0.100",
            dhcpEndIP: payload.lanCfg?.lanDhcpEndIP ?? "192.168.0.200",
            lanDNS1: payload.lanCfg?.lanDns1 ?? host,
            lanDNS2: payload.lanCfg?.lanDns2 ?? "",
            wanType: (payload.wanBasicCfg?.wanType ?? "—").uppercased(),
            wanIP: payload.wanBasicCfg?.wanIP ?? "—",
            wanMask: payload.wanBasicCfg?.wanMask ?? "—",
            wanGateway: payload.wanBasicCfg?.wanGateway ?? "—",
            wanDNS1: payload.wanBasicCfg?.wanDns1 ?? "—",
            wanDNS2: payload.wanBasicCfg?.wanDns2 ?? "—",
            wanMTU: payload.wanAdvCfg?.wanMTUCurrent ?? payload.wanAdvCfg?.wanMTU ?? "1480"
        )
    }

    func fetchInternetSettings() async throws -> InternetSettingsSnapshot {
        let data = try await performGET(
            path: "/goform/getWAN",
            modules: "lanCfg,wanBasicCfg,wanAdvCfg,internetStatus"
        )
        guard let payload = try? decoder.decode(TendaWanResponse.self, from: data) else {
            throw RouterError.invalidResponse(endpoint: "getWAN")
        }

        let basic = payload.wanBasicCfg
        let activeType = InternetConnectionType(rawValue: (basic?.wanType ?? "dhcp").lowercased()) ?? .dhcp

        var profiles: [InternetConnectionType: InternetProfileConfig] = [:]

        profiles[.pppoe] = InternetProfileConfig(
            userName: basic?.pppoe?.wanPPPoEUser ?? "",
            password: basic?.pppoe?.wanPPPoEPwd ?? "",
            mtu: basic?.pppoe?.wanMtu ?? InternetConnectionType.pppoe.defaultMTU,
            serverName: basic?.pppoe?.wanServerName ?? "",
            serviceName: basic?.pppoe?.wanServiceName ?? ""
        )

        profiles[.pppoe2] = InternetProfileConfig(
            userName: basic?.pppoe2?.wanPPPoEUser ?? "",
            password: basic?.pppoe2?.wanPPPoEPwd ?? "",
            mtu: basic?.pppoe2?.wanMtu ?? InternetConnectionType.pppoe2.defaultMTU,
            serverName: basic?.pppoe2?.wanServerName ?? "",
            serviceName: basic?.pppoe2?.wanServiceName ?? "",
            ipType: InternetAddressType(rawValue: (basic?.pppoe2?.ipType ?? "auto").lowercased()) ?? .auto,
            staticIP: InternetManualIPSettings(
                ipAddress: basic?.pppoe2?.manualIp ?? "",
                subnetMask: basic?.pppoe2?.manualMask ?? "",
                defaultGateway: basic?.pppoe2?.manualGateway ?? "",
                preferredDNS: basic?.pppoe2?.manualPrimaryDns ?? "",
                alternateDNS: basic?.pppoe2?.manualSecondaryDns ?? ""
            )
        )

        profiles[.staticIP] = InternetProfileConfig(
            mtu: basic?.staticConfig?.wanMtu ?? InternetConnectionType.staticIP.defaultMTU,
            staticIP: InternetManualIPSettings(
                ipAddress: basic?.staticConfig?.wanIP ?? basic?.wanIP ?? "",
                subnetMask: basic?.staticConfig?.wanMask ?? basic?.wanMask ?? "",
                defaultGateway: basic?.staticConfig?.wanGateway ?? basic?.wanGateway ?? "",
                preferredDNS: basic?.staticConfig?.wanDns1 ?? basic?.wanDns1 ?? "",
                alternateDNS: basic?.staticConfig?.wanDns2 ?? basic?.wanDns2 ?? ""
            )
        )

        profiles[.dhcp] = InternetProfileConfig(
            mtu: basic?.dhcp?.wanMtu ?? InternetConnectionType.dhcp.defaultMTU
        )

        profiles[.pptp] = InternetProfileConfig(
            serverAddr: basic?.pptp?.pptpServerAddr ?? "",
            userName: basic?.pptp?.pptpUserName ?? "",
            password: basic?.pptp?.pptpUserPassword ?? "",
            mtu: basic?.pptp?.wanMtu ?? InternetConnectionType.pptp.defaultMTU,
            ipType: InternetAddressType(rawValue: (basic?.pptp?.ipType ?? "auto").lowercased()) ?? .auto,
            staticIP: InternetManualIPSettings(
                ipAddress: basic?.pptp?.manualIp ?? "",
                subnetMask: basic?.pptp?.manualMask ?? "",
                defaultGateway: basic?.pptp?.manualGateway ?? "",
                preferredDNS: basic?.pptp?.manualPrimaryDns ?? "",
                alternateDNS: basic?.pptp?.manualSecondaryDns ?? ""
            )
        )

        profiles[.l2tp] = InternetProfileConfig(
            serverAddr: basic?.l2tp?.l2tpServerAddr ?? "",
            userName: basic?.l2tp?.l2tpUserName ?? "",
            password: basic?.l2tp?.l2tpUserPassword ?? "",
            mtu: basic?.l2tp?.wanMtu ?? InternetConnectionType.l2tp.defaultMTU,
            ipType: InternetAddressType(rawValue: (basic?.l2tp?.ipType ?? "auto").lowercased()) ?? .auto,
            staticIP: InternetManualIPSettings(
                ipAddress: basic?.l2tp?.manualIp ?? "",
                subnetMask: basic?.l2tp?.manualMask ?? "",
                defaultGateway: basic?.l2tp?.manualGateway ?? "",
                preferredDNS: basic?.l2tp?.manualPrimaryDns ?? "",
                alternateDNS: basic?.l2tp?.manualSecondaryDns ?? ""
            )
        )

        let status = InternetConnectionStatus(
            statusCode: payload.internetStatus?.wanConnectStatus ?? "",
            lanWanIPConflict: (payload.internetStatus?.lanWanIPConflict ?? "false").lowercased() == "true",
            newLanIP: payload.internetStatus?.newLanIP ?? ""
        )

        return InternetSettingsSnapshot(
            activeWanType: activeType,
            profiles: profiles,
            lanIP: payload.lanCfg?.lanIP ?? host,
            lanMask: payload.lanCfg?.lanMask ?? "255.255.255.0",
            hostMAC: payload.wanAdvCfg?.macHost ?? "",
            connectionStatus: status
        )
    }

    func fetchInternetConnectionStatus() async throws -> InternetConnectionStatus {
        let data = try await performGET(
            path: "/goform/getWAN",
            modules: "internetStatus"
        )
        guard let payload = try? decoder.decode(TendaWanResponse.self, from: data) else {
            throw RouterError.invalidResponse(endpoint: "getWAN")
        }
        return InternetConnectionStatus(
            statusCode: payload.internetStatus?.wanConnectStatus ?? "",
            lanWanIPConflict: (payload.internetStatus?.lanWanIPConflict ?? "false").lowercased() == "true",
            newLanIP: payload.internetStatus?.newLanIP ?? ""
        )
    }

    func updateInternetSettings(type: InternetConnectionType, profile: InternetProfileConfig) async throws {
        let ipTypeValue = type.supportsAddressType ? profile.ipType.rawValue : "auto"
        let isStaticMode = type == .staticIP
        let isManualMode = type.supportsAddressType && profile.ipType == .manual

        let fields: [(String, String)] = [
            ("module1", "wanBasicCfg"),
            ("wanType", type.rawValue),
            ("ipType", ipTypeValue),
            ("wanPPPoEUser", (type == .pppoe || type == .pppoe2) ? profile.userName : ""),
            ("wanPPPoEPwd", (type == .pppoe || type == .pppoe2) ? profile.password : ""),
            ("wanIP", isStaticMode ? profile.staticIP.ipAddress : ""),
            ("wanMask", isStaticMode ? profile.staticIP.subnetMask : ""),
            ("wanGateway", isStaticMode ? profile.staticIP.defaultGateway : ""),
            ("wanDns1", isStaticMode ? profile.staticIP.preferredDNS : ""),
            ("wanDns2", isStaticMode ? profile.staticIP.alternateDNS : ""),
            ("pptpServerAddr", type == .pptp ? profile.serverAddr : ""),
            ("pptpUserName", type == .pptp ? profile.userName : ""),
            ("pptpUserPassword", type == .pptp ? profile.password : ""),
            ("l2tpServerAddr", type == .l2tp ? profile.serverAddr : ""),
            ("l2tpUserName", type == .l2tp ? profile.userName : ""),
            ("l2tpUserPassword", type == .l2tp ? profile.password : ""),
            ("wanMtu", profile.mtu.trimmingCharacters(in: .whitespacesAndNewlines)),
            ("wanServerName", (type == .pppoe || type == .pppoe2) ? profile.serverName : ""),
            ("wanServiceName", (type == .pppoe || type == .pppoe2) ? profile.serviceName : ""),
            ("manualIp", isManualMode ? profile.staticIP.ipAddress : ""),
            ("manualMask", isManualMode ? profile.staticIP.subnetMask : ""),
            ("manualGateway", isManualMode ? profile.staticIP.defaultGateway : ""),
            ("manualPrimaryDns", isManualMode ? profile.staticIP.preferredDNS : ""),
            ("manualSecondaryDns", isManualMode ? profile.staticIP.alternateDNS : "")
        ]

        let responseData = try await performPOST(path: "/goform/setWAN", fields: fields)
        if let text = String(data: responseData, encoding: .utf8),
           text.contains("errCode") && !text.contains("\"errCode\":\"0\"") && !text.contains("\"errCode\":0") && !text.contains("100") {
            throw RouterError.saveFailed(action: "update internet settings", reason: "router returned \(text.prefix(80))")
        }
    }

    func cloneHostMAC(_ macAddress: String) async throws {
        let responseData = try await performPOST(
            path: "/goform/setMacClone",
            fields: [
                ("module1", "wanAdvCfg"),
                ("macClone", "clone"),
                ("wanMAC", macAddress)
            ]
        )
        if let text = String(data: responseData, encoding: .utf8),
           text.contains("errCode") && !text.contains("\"errCode\":\"0\"") && !text.contains("\"errCode\":0") {
            throw RouterError.saveFailed(action: "clone MAC address", reason: "router returned \(text.prefix(80))")
        }
    }

    func fetchStaticIPs() async throws -> StaticIPSnapshot {
        let data = try await performGET(
            path: "/goform/getNAT",
            modules: "staticIPList,lanCfg"
        )
        guard let payload = try? decoder.decode(TendaNatResponse.self, from: data) else {
            throw RouterError.invalidResponse(endpoint: "getNAT")
        }

        let pool = DhcpPoolConfig.parse(
            lanIP: payload.lanCfg?.lanIP ?? host,
            startIP: payload.lanCfg?.lanDhcpStartIP ?? "192.168.0.100",
            endIP: payload.lanCfg?.lanDhcpEndIP ?? "192.168.0.200"
        )

        let reservations: [StaticIPReservation] = (payload.staticIPList ?? []).compactMap { item in
            let ip = (item.staticIP ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let mac = NetworkFormatting.normalizeMAC(item.staticMac ?? "")
            guard !ip.isEmpty, !mac.isEmpty else { return nil }
            let remark = (item.staticRemark ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return StaticIPReservation(ipAddress: ip, macAddress: mac, remark: remark)
        }

        return StaticIPSnapshot(reservations: reservations, dhcpPool: pool)
    }

    func updateStaticIPs(_ reservations: [StaticIPReservation]) async throws {
        let rows = reservations.map { entry -> String in
            let ip = sanitizeField(entry.ipAddress)
            let mac = NetworkFormatting.normalizeMAC(entry.macAddress).uppercased()
            let remark = sanitizeStaticRemark(entry.remark)
            return "\(ip)\t\(mac)\t\(remark)\t"
        }
        let staticListString = rows.joined(separator: "\n")

        let responseData = try await performPOST(
            path: "/goform/setNAT",
            fields: [
                ("module1", "staticIPList"),
                ("staticList", staticListString)
            ]
        )

        if let text = String(data: responseData, encoding: .utf8),
           text.contains("errCode") && !text.contains("\"errCode\":\"0\"") && !text.contains("\"errCode\":0") && !text.contains("100") {
            throw RouterError.saveFailed(action: "update static IP reservations", reason: "router returned \(text.prefix(80))")
        }
    }

    func fetchPortForwardingRules() async throws -> PortForwardingSnapshot {
        let data = try await performGET(
            path: "/goform/getNAT",
            modules: "portList,lanCfg"
        )
        guard let payload = try? decoder.decode(TendaPortListResponse.self, from: data) else {
            throw RouterError.invalidResponse(endpoint: "getNAT")
        }

        let pool = DhcpPoolConfig.parse(
            lanIP: payload.lanCfg?.lanIP ?? host,
            startIP: payload.lanCfg?.lanDhcpStartIP ?? "192.168.0.100",
            endIP: payload.lanCfg?.lanDhcpEndIP ?? "192.168.0.200"
        )

        let rules: [PortForwardingRule] = (payload.portList ?? []).compactMap { item in
            let ip = (item.portListIntranetIP ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ip.isEmpty,
                  let inPort = Int((item.portListIntranetPort ?? "").trimmingCharacters(in: .whitespacesAndNewlines)),
                  let extPort = Int((item.portListExtranetPort ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) else {
                return nil
            }
            let rawProto = (item.portListProtocol ?? "both").lowercased()
            let proto = PortForwardingProtocol(rawValue: rawProto) ?? .both
            return PortForwardingRule(
                internalIP: ip,
                internalPort: inPort,
                externalPort: extPort,
                protocolType: proto
            )
        }

        return PortForwardingSnapshot(rules: rules, dhcpPool: pool)
    }

    func updatePortForwardingRules(_ rules: [PortForwardingRule]) async throws {
        let rows = rules.map { rule -> String in
            let ip = sanitizeField(rule.internalIP)
            return "\(ip);\(rule.internalPort);\(rule.externalPort);\(rule.protocolType.rawValue)"
        }
        let portListString = rows.joined(separator: "~")

        let responseData = try await performPOST(
            path: "/goform/setNAT",
            fields: [
                ("module1", "portList"),
                ("portList", portListString)
            ]
        )

        if let text = String(data: responseData, encoding: .utf8),
           text.contains("errCode") && !text.contains("\"errCode\":\"0\"") && !text.contains("\"errCode\":0") && !text.contains("100") {
            throw RouterError.saveFailed(action: "update port forwarding rules", reason: "router returned \(text.prefix(80))")
        }
    }

    func fetchRemoteAccessSettings() async throws -> RemoteAccessSettings {
        let sysData = try await performGET(
            path: "/goform/getSysTools",
            modules: "remoteWeb,lanCfg"
        )
        guard let sysPayload = try? decoder.decode(TendaRemoteWebResponse.self, from: sysData) else {
            throw RouterError.invalidResponse(endpoint: "getSysTools")
        }

        var wanIP = ""
        if let wanData = try? await performGET(path: "/goform/getWAN", modules: "wanBasicCfg"),
           let wanPayload = try? decoder.decode(TendaWanResponse.self, from: wanData) {
            wanIP = (wanPayload.wanBasicCfg?.wanIP ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let remote = sysPayload.remoteWeb
        let isEnabled = (remote?.remoteWebEn ?? "false").lowercased() == "true"
        let accessType = RemoteAccessMode(rawValue: (remote?.remoteWebType ?? "any").lowercased()) ?? .anyone
        let customIP = (remote?.remoteWebIP ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let port = Int((remote?.remoteWebPort ?? "8080").trimmingCharacters(in: .whitespacesAndNewlines)) ?? 8080

        return RemoteAccessSettings(
            isEnabled: isEnabled,
            accessType: accessType,
            customIP: customIP,
            port: port,
            lanIP: sysPayload.lanCfg?.lanIP ?? host,
            lanMask: sysPayload.lanCfg?.lanMask ?? "255.255.255.0",
            wanIP: wanIP
        )
    }

    func updateRemoteAccessSettings(_ settings: RemoteAccessSettings) async throws {
        let trimmedIP = settings.accessType == .custom
            ? settings.customIP.trimmingCharacters(in: .whitespacesAndNewlines)
            : ""

        let responseData = try await performPOST(
            path: "/goform/setSysTools",
            fields: [
                ("module1", "remoteWeb"),
                ("remoteWebEn", settings.isEnabled ? "true" : "false"),
                ("remoteWebType", settings.accessType.rawValue),
                ("remoteWebIP", trimmedIP),
                ("remoteWebPort", String(settings.port))
            ]
        )

        if let text = String(data: responseData, encoding: .utf8),
           text.contains("errCode") && !text.contains("\"errCode\":\"0\"") && !text.contains("\"errCode\":0") && !text.contains("100") {
            throw RouterError.saveFailed(action: "update remote access settings", reason: "router returned \(text.prefix(80))")
        }
    }

    func fetchRouterManagementInfo() async throws -> RouterManagementInfo {
        let data = try await performGET(
            path: "/goform/getSysTools",
            modules: "softWare,wifiRelay"
        )
        guard let payload = try? decoder.decode(TendaSoftwareResponse.self, from: data) else {
            throw RouterError.invalidResponse(endpoint: "getSysTools")
        }

        let version = (payload.softWare?.softVersion ?? "Unknown").trimmingCharacters(in: .whitespacesAndNewlines)
        let autoMaint = (payload.softWare?.autoMaintenanceEn ?? "false").lowercased() == "true"
        let relayType = (payload.wifiRelay?.wifiRelayType ?? "disabled").lowercased()
        let isRepeater = relayType != "wisp" && relayType != "disabled"

        return RouterManagementInfo(
            firmwareVersion: version.isEmpty ? "Unknown" : version,
            autoMaintenanceEnabled: autoMaint,
            isRepeaterMode: isRepeater
        )
    }

    func updateAutoMaintenance(isEnabled: Bool) async throws {
        let responseData = try await performPOST(
            path: "/goform/setSysTools",
            fields: [
                ("module1", "softWare"),
                ("autoMaintenanceEn", isEnabled ? "true" : "false")
            ]
        )

        if let text = String(data: responseData, encoding: .utf8),
           text.contains("errCode") && !text.contains("\"errCode\":\"0\"") && !text.contains("\"errCode\":0") && !text.contains("100") {
            throw RouterError.saveFailed(action: "update automatic maintenance", reason: "router returned \(text.prefix(80))")
        }
    }

    func fetchHasLoginPassword() async throws -> Bool {
        let data = try await performGET(
            path: "/goform/getSysTools",
            modules: "loginAuth"
        )
        guard let payload = try? decoder.decode(TendaLoginAuthResponse.self, from: data) else {
            return false
        }
        return (payload.loginAuth?.hasLoginPwd ?? "false").lowercased() == "true"
    }

    func rebootRouter() async throws {
        _ = try await performPOST(
            path: "/goform/sysReboot",
            fields: [
                ("module1", "sysOperate"),
                ("action", "reboot")
            ]
        )
    }

    func factoryResetRouter() async throws {
        let responseData = try await performPOST(
            path: "/goform/sysRestore",
            fields: [
                ("module1", "sysOperate"),
                ("action", "restore")
            ]
        )
        if let text = String(data: responseData, encoding: .utf8),
           text.contains("errCode") && !text.contains("\"errCode\":\"0\"") && !text.contains("\"errCode\":0") && !text.contains("100") {
            throw RouterError.saveFailed(action: "restore factory settings", reason: "router returned \(text.prefix(80))")
        }
    }

    func downloadConfigurationBackup() async throws -> Data {
        try await performRawGET(path: "/cgi-bin/DownloadCfg/RouterCfm.cfg")
    }

    func uploadConfigurationRestore(fileData: Data, filename: String) async throws {
        let responseData = try await performMultipartUpload(
            path: "/cgi-bin/UploadCfg",
            fieldName: "inportFile",
            filename: filename,
            fileData: fileData
        )
        try validateUploadResponse(responseData, action: "restore configuration")
    }

    func downloadSystemLog() async throws -> Data {
        try await performRawGET(path: "/cgi-bin/DownloadSyslog/RouterSystem.log")
    }

    func uploadFirmwareUpgrade(fileData: Data, filename: String) async throws {
        let responseData = try await performMultipartUpload(
            path: "/cgi-bin/upgrade",
            fieldName: "upgradeFile",
            filename: filename,
            fileData: fileData
        )
        try validateUploadResponse(responseData, action: "upgrade firmware")
    }

    // MARK: - HTTP Helpers

    private func baseURL() throws -> String {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw RouterError.invalidHost(host)
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        }
        return "http://\(trimmed)"
    }

    private func authenticateIfNeeded() async throws {
        guard let pwd = password, !pwd.isEmpty else { return }
        let encodedPwd = Data(pwd.utf8).base64EncodedString()
        let base = try baseURL()
        guard let url = URL(string: "\(base)/login/Auth") else {
            throw RouterError.invalidHost(host)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = formEncode([("password", encodedPwd)]).data(using: .utf8)

        let (_, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw RouterError.authenticationFailed
        }
    }

    private func performGET(path: String, modules: String, retryAuth: Bool = true) async throws -> Data {
        let base = try baseURL()
        let random = String(format: "%.6f", Double.random(in: 0..<1))
        guard let url = URL(string: "\(base)\(path)?random=\(random)&modules=\(modules)") else {
            throw RouterError.invalidHost(host)
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            throw RouterError.unreachable(host: host, underlying: error.localizedDescription)
        }

        if let setupURL = quickSetupURL(from: response, data: data, base: base) {
            throw RouterError.quickSetupRequired(setupURL: setupURL)
        }

        if let http = response as? HTTPURLResponse, (http.statusCode == 302 || http.statusCode == 401) {
            if retryAuth, let pwd = password, !pwd.isEmpty {
                try await authenticateIfNeeded()
                return try await performGET(path: path, modules: modules, retryAuth: false)
            }
            throw RouterError.authenticationRequired
        }

        // Tenda sometimes returns an HTML login page with 200 OK when session expired.
        if let text = String(data: data.prefix(64), encoding: .utf8),
           text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
            if retryAuth, let pwd = password, !pwd.isEmpty {
                try await authenticateIfNeeded()
                return try await performGET(path: path, modules: modules, retryAuth: false)
            }
            throw RouterError.authenticationRequired
        }

        return data
    }

    private func performPOST(path: String, fields: [(String, String)], retryAuth: Bool = true) async throws -> Data {
        let base = try baseURL()
        guard let url = URL(string: "\(base)\(path)") else {
            throw RouterError.invalidHost(host)
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = formEncode(fields).data(using: .utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            throw RouterError.unreachable(host: host, underlying: error.localizedDescription)
        }

        if let setupURL = quickSetupURL(from: response, data: data, base: base) {
            throw RouterError.quickSetupRequired(setupURL: setupURL)
        }

        if let http = response as? HTTPURLResponse, http.statusCode == 401 {
            if retryAuth, let pwd = password, !pwd.isEmpty {
                try await authenticateIfNeeded()
                return try await performPOST(path: path, fields: fields, retryAuth: false)
            }
            throw RouterError.authenticationRequired
        }

        return data
    }

    private func performRawGET(path: String, retryAuth: Bool = true) async throws -> Data {
        let base = try baseURL()
        let random = String(format: "%.6f", Double.random(in: 0..<1))
        guard let url = URL(string: "\(base)\(path)?\(random)") else {
            throw RouterError.invalidHost(host)
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            throw RouterError.unreachable(host: host, underlying: error.localizedDescription)
        }

        if let setupURL = quickSetupURL(from: response, data: data, base: base) {
            throw RouterError.quickSetupRequired(setupURL: setupURL)
        }

        if let http = response as? HTTPURLResponse, (http.statusCode == 302 || http.statusCode == 401) {
            if retryAuth, let pwd = password, !pwd.isEmpty {
                try await authenticateIfNeeded()
                return try await performRawGET(path: path, retryAuth: false)
            }
            throw RouterError.authenticationRequired
        }

        if let text = String(data: data.prefix(64), encoding: .utf8),
           text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("<!doctype") ||
           text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("<html") {
            if retryAuth, let pwd = password, !pwd.isEmpty {
                try await authenticateIfNeeded()
                return try await performRawGET(path: path, retryAuth: false)
            }
            throw RouterError.authenticationRequired
        }

        return data
    }

    private func performMultipartUpload(
        path: String,
        fieldName: String,
        filename: String,
        fileData: Data,
        retryAuth: Bool = true
    ) async throws -> Data {
        let base = try baseURL()
        guard let url = URL(string: "\(base)\(path)") else {
            throw RouterError.invalidHost(host)
        }

        let boundary = "----iNetworkBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var body = Data()
        let safeFilename = filename.replacingOccurrences(of: "\"", with: "_")
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(safeFilename)\"\r\n".utf8))
        body.append(Data("Content-Type: application/octet-stream\r\n\r\n".utf8))
        body.append(fileData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            throw RouterError.unreachable(host: host, underlying: error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, (http.statusCode == 302 || http.statusCode == 401) {
            if retryAuth, let pwd = password, !pwd.isEmpty {
                try await authenticateIfNeeded()
                return try await performMultipartUpload(
                    path: path,
                    fieldName: fieldName,
                    filename: filename,
                    fileData: fileData,
                    retryAuth: false
                )
            }
            throw RouterError.authenticationRequired
        }

        return data
    }

    private func validateUploadResponse(_ data: Data, action: String) throws {
        guard let text = String(data: data, encoding: .utf8) else { return }
        if text.contains("\"errCode\":\"201\"") || text.contains("\"errCode\":201") {
            throw RouterError.saveFailed(action: action, reason: "invalid or incompatible file")
        }
        if text.contains("\"errCode\":\"202\"") || text.contains("\"errCode\":202") {
            throw RouterError.saveFailed(action: action, reason: "router rejected the uploaded file")
        }
        if text.contains("\"errCode\":\"203\"") || text.contains("\"errCode\":203") {
            throw RouterError.saveFailed(action: action, reason: "firmware file size is too large")
        }
        if text.contains("errCode") && !text.contains("\"errCode\":\"0\"") && !text.contains("\"errCode\":0") && !text.contains("100") {
            throw RouterError.saveFailed(action: action, reason: "router returned \(text.prefix(80))")
        }
    }

    private func quickSetupURL(from response: URLResponse, data: Data, base: String) -> URL? {
        let fallbackURL = URL(string: "\(base)/quickset.html")

        if let http = response as? HTTPURLResponse {
            if let location = http.value(forHTTPHeaderField: "Location"),
               location.lowercased().contains("quickset") {
                if let resolved = URL(string: location, relativeTo: URL(string: base))?.absoluteURL {
                    return resolved
                }
                return fallbackURL
            }
            if let finalURL = http.url, finalURL.path.lowercased().contains("quickset") {
                return finalURL
            }
        } else if let finalURL = response.url, finalURL.path.lowercased().contains("quickset") {
            return finalURL
        }

        // Handle HTML meta-refresh / JS redirects to quickset.html returned with 200 OK.
        if let preview = String(data: data.prefix(512), encoding: .utf8),
           preview.lowercased().contains("quickset.html") {
            return fallbackURL
        }

        return nil
    }

    private func formEncode(_ fields: [(String, String)]) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?")
        return fields.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }

    private func encodeLimit(kbps: Int, isBlocked: Bool) -> String {
        if isBlocked { return "0" }
        if kbps <= 0 || kbps >= AppConfig.tendaUnlimitedKBps {
            return String(AppConfig.tendaUnlimitedKBps)
        }
        return String(kbps)
    }

    private func sanitizeField(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func sanitizeRemark(_ remark: String?, hostname: String) -> String {
        guard let raw = remark else { return "" }
        let cleaned = sanitizeField(raw)
        if cleaned.isEmpty || cleaned == hostname || cleaned.caseInsensitiveCompare("Unknown") == .orderedSame {
            return ""
        }
        return String(cleaned.prefix(63))
    }

    private func sanitizeStaticRemark(_ remark: String) -> String {
        let cleaned = sanitizeField(remark)
        if cleaned.isEmpty || cleaned.caseInsensitiveCompare("Unknown") == .orderedSame {
            return ""
        }
        var result = ""
        var byteCount = 0
        for ch in cleaned {
            let size = String(ch).utf8.count
            if byteCount + size > 63 { break }
            result.append(ch)
            byteCount += size
        }
        return result
    }
}

// MARK: - Tenda F3 Raw JSON Decodables

nonisolated private struct TendaStatusResponse: Decodable {
    let internetStatus: TendaInternetStatus?
    let deviceStastics: TendaDeviceStats?
}

nonisolated private struct TendaInternetStatus: Decodable {
    let wanConnectStatus: String?
    let newLanIP: String?
    let lanWanIPConflict: String?
}

nonisolated private struct TendaDeviceStats: Decodable {
    let statusOnlineNumber: String?
    let statusBlackNum: String?
    let statusUpSpeed: String?
    let statusDownSpeed: String?
}

nonisolated private struct TendaQosResponse: Decodable {
    let localhost: TendaLocalhost?
    let onlineList: [TendaQosDeviceItem]?
    let blackList: [TendaQosDeviceItem]?
}

nonisolated private struct TendaLocalhost: Decodable {
    let localhost: String?
    let lanMask: String?
}

nonisolated private struct TendaQosDeviceItem: Decodable {
    let qosListHostname: String?
    let qosListRemark: String?
    let qosListIP: String?
    let qosListConnectType: String?
    let qosListMac: String?
    let qosListDownSpeed: String?
    let qosListUpSpeed: String?
    let qosListDownLimit: String?
    let qosListUpLimit: String?
    let qosListAccess: String?
}

nonisolated private struct TendaWifiResponse: Decodable {
    let wifiEn: TendaWifiEn?
    let wifiBasicCfg: TendaWifiBasicCfg?
    let wifiAdvCfg: TendaWifiAdvCfg?
    let wifiPower: TendaWifiPower?
}

nonisolated private struct TendaWifiEn: Decodable {
    let wifiEn: String?
}

nonisolated private struct TendaWifiBasicCfg: Decodable {
    let wifiHideSSID: String?
    let wifiSSID: String?
    let wifiSecurityMode: String?
    let wifiPwd: String?
}

nonisolated private struct TendaWifiAdvCfg: Decodable {
    let wifiMode: String?
    let wifiChannel: String?
    let wifiChannelCurrent: String?
    let wifiBandwidth: String?
    let wifiBandwidthCurrent: String?
}

nonisolated private struct TendaWifiPower: Decodable {
    let wifiPower: String?
}

nonisolated private struct TendaWanResponse: Decodable {
    let lanCfg: TendaLanCfg?
    let wanBasicCfg: TendaWanBasicCfg?
    let wanAdvCfg: TendaWanAdvCfg?
    let internetStatus: TendaInternetStatus?
}

nonisolated private struct TendaLanCfg: Decodable {
    let lanIP: String?
    let lanMask: String?
    let dhcpEn: String?
    let lanDhcpStartIP: String?
    let lanDhcpEndIP: String?
    let lanDns1: String?
    let lanDns2: String?
}

nonisolated private struct TendaWanBasicCfg: Decodable {
    let wanType: String?
    let wanIP: String?
    let wanMask: String?
    let wanGateway: String?
    let wanDns1: String?
    let wanDns2: String?
    let staticConfig: TendaWanStaticCfg?
    let dhcp: TendaWanDhcpCfg?
    let pppoe: TendaWanPPPoECfg?
    let pppoe2: TendaWanPPPoE2Cfg?
    let pptp: TendaWanTunnelCfg?
    let l2tp: TendaWanTunnelCfg?

    enum CodingKeys: String, CodingKey {
        case wanType, wanIP, wanMask, wanGateway, wanDns1, wanDns2
        case staticConfig = "static"
        case dhcp, pppoe, pppoe2, pptp, l2tp
    }
}

nonisolated private struct TendaWanStaticCfg: Decodable {
    let wanIP: String?
    let wanMask: String?
    let wanGateway: String?
    let wanDns1: String?
    let wanDns2: String?
    let wanMtu: String?
}

nonisolated private struct TendaWanDhcpCfg: Decodable {
    let wanMtu: String?
}

nonisolated private struct TendaWanPPPoECfg: Decodable {
    let wanPPPoEUser: String?
    let wanPPPoEPwd: String?
    let wanMtu: String?
    let wanServiceName: String?
    let wanServerName: String?
}

nonisolated private struct TendaWanPPPoE2Cfg: Decodable {
    let wanPPPoEUser: String?
    let wanPPPoEPwd: String?
    let wanMtu: String?
    let wanServiceName: String?
    let wanServerName: String?
    let ipType: String?
    let manualIp: String?
    let manualMask: String?
    let manualGateway: String?
    let manualPrimaryDns: String?
    let manualSecondaryDns: String?
}

nonisolated private struct TendaWanTunnelCfg: Decodable {
    let pptpServerAddr: String?
    let pptpUserName: String?
    let pptpUserPassword: String?
    let l2tpServerAddr: String?
    let l2tpUserName: String?
    let l2tpUserPassword: String?
    let wanMtu: String?
    let ipType: String?
    let manualIp: String?
    let manualMask: String?
    let manualGateway: String?
    let manualPrimaryDns: String?
    let manualSecondaryDns: String?
}

nonisolated private struct TendaWanAdvCfg: Decodable {
    let wanMTU: String?
    let wanMTUCurrent: String?
    let macHost: String?
}

nonisolated private struct TendaLoginAuthResponse: Decodable {
    let loginAuth: TendaLoginAuth?
}

nonisolated private struct TendaLoginAuth: Decodable {
    let hasLoginPwd: String?
}

nonisolated private struct TendaRemoteWebResponse: Decodable {
    let remoteWeb: TendaRemoteWeb?
    let lanCfg: TendaLanCfg?
}

nonisolated private struct TendaRemoteWeb: Decodable {
    let remoteWebEn: String?
    let remoteWebType: String?
    let remoteWebIP: String?
    let remoteWebPort: String?
}

nonisolated private struct TendaSoftwareResponse: Decodable {
    let softWare: TendaSoftWare?
    let wifiRelay: TendaWifiRelay?
}

nonisolated private struct TendaSoftWare: Decodable {
    let softVersion: String?
    let autoMaintenanceEn: String?
}

nonisolated private struct TendaWifiRelay: Decodable {
    let wifiRelayType: String?
}

nonisolated private struct TendaNatResponse: Decodable {
    let staticIPList: [TendaStaticIPItem]?
    let lanCfg: TendaLanCfg?
}

nonisolated private struct TendaStaticIPItem: Decodable {
    let staticIP: String?
    let staticMac: String?
    let staticRemark: String?
}

nonisolated private struct TendaPortListResponse: Decodable {
    let portList: [TendaPortListItem]?
    let lanCfg: TendaLanCfg?
}

nonisolated private struct TendaPortListItem: Decodable {
    let portListIntranetIP: String?
    let portListIntranetPort: String?
    let portListExtranetPort: String?
    let portListProtocol: String?
}
