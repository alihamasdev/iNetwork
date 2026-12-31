import Foundation

enum RouterCompatibility: Sendable, Equatable {
    case supportedTenda
    case unsupportedRouter(brand: String?, model: String?, gatewayIP: String, isTendaModel: Bool)
    case mobileHotspot(gatewayIP: String)
    case offline
}

struct CachedRouterRecord: Codable, Sendable, Equatable {
    enum Kind: String, Codable, Sendable {
        case supportedTenda
        case unsupportedRouter
        case mobileHotspot
    }

    let kind: Kind
    let brand: String?
    let model: String?
    let isTendaModel: Bool
    let updatedAt: Date
}

enum RouterCompatibilityCache {
    private static let storageKey = "knownRouterCompatibilityByMAC"

    static func load(mac: String) -> CachedRouterRecord? {
        let normalized = NetworkFormatting.normalizeMAC(mac)
        guard !normalized.isEmpty else { return nil }
        return loadAll()[normalized]
    }

    static func save(_ compatibility: RouterCompatibility, forMAC mac: String) {
        let normalized = NetworkFormatting.normalizeMAC(mac)
        guard !normalized.isEmpty else { return }

        let record: CachedRouterRecord
        switch compatibility {
        case .supportedTenda:
            record = CachedRouterRecord(
                kind: .supportedTenda,
                brand: "Tenda",
                model: nil,
                isTendaModel: true,
                updatedAt: .now
            )
        case .unsupportedRouter(let brand, let model, _, let isTendaModel):
            record = CachedRouterRecord(
                kind: .unsupportedRouter,
                brand: brand,
                model: model,
                isTendaModel: isTendaModel,
                updatedAt: .now
            )
        case .mobileHotspot:
            record = CachedRouterRecord(
                kind: .mobileHotspot,
                brand: nil,
                model: nil,
                isTendaModel: false,
                updatedAt: .now
            )
        case .offline:
            return
        }

        var all = loadAll()
        all[normalized] = record
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    static func toCompatibility(_ record: CachedRouterRecord, gatewayIP: String) -> RouterCompatibility {
        switch record.kind {
        case .supportedTenda:
            return .supportedTenda
        case .unsupportedRouter:
            return .unsupportedRouter(
                brand: record.brand,
                model: record.model,
                gatewayIP: gatewayIP,
                isTendaModel: record.isTendaModel
            )
        case .mobileHotspot:
            return .mobileHotspot(gatewayIP: gatewayIP)
        }
    }

    private static func loadAll() -> [String: CachedRouterRecord] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: CachedRouterRecord].self, from: data) else {
            return [:]
        }
        return decoded
    }
}

enum RouterFingerprintService {
    static func detect(gatewayIP: String?) async -> RouterCompatibility {
        guard let ip = gatewayIP?.trimmingCharacters(in: .whitespacesAndNewlines), !ip.isEmpty else {
            return .offline
        }

        // 1. Lookup gateway MAC in ARP table -> OUI manufacturer
        let gatewayMAC = lookupGatewayMAC(for: ip)
        let ouiVendor = gatewayMAC.flatMap { OuiVendorService.shared.lookupVendor(mac: $0) }
        let isRandomizedGatewayMAC = gatewayMAC.map { NetworkFormatting.isRandomizedMAC($0) } ?? false

        // 2. Quick HTTP probe on http://<gatewayIP>/
        let httpResult = await probeHTTP(host: ip)

        let result: RouterCompatibility
        switch httpResult {
        case .tendaGoAhead:
            result = .supportedTenda

        case .httpResponse(let serverHeader, let pageTitle, let bodySnippet):
            let combined = "\(serverHeader) \(pageTitle) \(bodySnippet)".lowercased()
            let inferredBrand = inferBrand(from: combined, ouiVendor: ouiVendor)
            let inferredModel = inferModel(fromTitle: pageTitle, brand: inferredBrand)
            let isTenda = (inferredBrand?.lowercased().contains("tenda") ?? false)
                || (ouiVendor?.lowercased().contains("tenda") ?? false)
            result = .unsupportedRouter(
                brand: inferredBrand ?? ouiVendor,
                model: inferredModel,
                gatewayIP: ip,
                isTendaModel: isTenda
            )

        case .unreachable:
            if isLikelyHotspot(ip: ip, ouiVendor: ouiVendor, isRandomizedMAC: isRandomizedGatewayMAC) {
                result = .mobileHotspot(gatewayIP: ip)
            } else if let vendor = ouiVendor {
                let isTenda = vendor.lowercased().contains("tenda")
                result = .unsupportedRouter(brand: vendor, model: nil, gatewayIP: ip, isTendaModel: isTenda)
            } else {
                result = .unsupportedRouter(brand: nil, model: nil, gatewayIP: ip, isTendaModel: false)
            }
        }

        if let mac = gatewayMAC {
            RouterCompatibilityCache.save(result, forMAC: mac)
        }
        return result
    }

    // MARK: - Private Helpers

    private enum HTTPProbeResult {
        case tendaGoAhead
        case httpResponse(serverHeader: String, pageTitle: String, bodySnippet: String)
        case unreachable
    }

    private static let probeSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 4
        return URLSession(configuration: config)
    }()

    private static func probeHTTP(host: String) async -> HTTPProbeResult {
        guard let url = URL(string: "http://\(host)/") else { return .unreachable }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData

        do {
            let (data, response) = try await probeSession.data(for: req)
            let http = response as? HTTPURLResponse
            let server = (http?.value(forHTTPHeaderField: "Server") ?? "")
            let setCookie = (http?.value(forHTTPHeaderField: "Set-Cookie") ?? "")
            let body = String(data: data.prefix(4096), encoding: .utf8) ?? ""
            let title = extractHTMLTitle(from: body) ?? ""

            let isGoAheadTenda = server.localizedCaseInsensitiveContains("GoAhead-Webs")
                || setCookie.localizedCaseInsensitiveContains("ecos_pw")
                || (body.localizedCaseInsensitiveContains("tenda") && body.localizedCaseInsensitiveContains("goform"))

            if isGoAheadTenda {
                return .tendaGoAhead
            }

            return .httpResponse(serverHeader: server, pageTitle: title, bodySnippet: String(body.prefix(1024)))
        } catch {
            return .unreachable
        }
    }

    static func lookupGatewayMAC(for ip: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/arp")
        process.arguments = ["-n", ip]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let output = String(data: data, encoding: .utf8) else { return nil }
            guard let atRange = output.range(of: " at "),
                  let onRange = output.range(of: " on ") else { return nil }
            let rawMAC = String(output[atRange.upperBound..<onRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            if rawMAC == "(incomplete)" || rawMAC.isEmpty { return nil }
            return rawMAC
                .split(separator: ":")
                .map { $0.count == 1 ? "0\($0)" : String($0) }
                .joined(separator: ":")
                .uppercased()
        } catch {
            return nil
        }
    }

    private static func extractHTMLTitle(from html: String) -> String? {
        guard let start = html.range(of: "<title>", options: .caseInsensitive),
              let end = html.range(of: "</title>", options: .caseInsensitive, range: start.upperBound..<html.endIndex) else {
            return nil
        }
        let raw = String(html[start.upperBound..<end.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? nil : raw
    }

    private static func inferBrand(from text: String, ouiVendor: String?) -> String? {
        let knownBrands: [(keyword: String, display: String)] = [
            ("tp-link", "TP-Link"),
            ("tplink", "TP-Link"),
            ("archer", "TP-Link"),
            ("tl-wr", "TP-Link"),
            ("mercusys", "Mercusys"),
            ("huawei", "Huawei"),
            ("echolife", "Huawei"),
            ("hg8245", "Huawei"),
            ("hg8145", "Huawei"),
            ("zte", "ZTE"),
            ("zxhn", "ZTE"),
            ("ptcl", "PTCL"),
            ("fiberhome", "FiberHome"),
            ("nokia", "Nokia"),
            ("asus", "ASUS"),
            ("netgear", "Netgear"),
            ("d-link", "D-Link"),
            ("linksys", "Linksys"),
            ("mikrotik", "MikroTik"),
            ("ubiquiti", "Ubiquiti"),
            ("unifi", "Ubiquiti"),
            ("tenda", "Tenda")
        ]

        for entry in knownBrands where text.contains(entry.keyword) {
            return entry.display
        }
        return ouiVendor
    }

    private static func inferModel(fromTitle title: String, brand: String?) -> String? {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let genericTitles: Set<String> = ["", "login", "router", "wireless router", "index", "home", "welcome", "error"]
        guard !genericTitles.contains(cleaned.lowercased()) else { return nil }
        if let brand, cleaned.caseInsensitiveCompare(brand) == .orderedSame {
            return nil
        }
        return String(cleaned.prefix(40))
    }

    private static func isLikelyHotspot(ip: String, ouiVendor: String?, isRandomizedMAC: Bool) -> Bool {
        // Common iOS (172.20.10.1), Android (192.168.43.1, 10.x.x.x), Windows (192.168.137.1) hotspot gateways
        if ip == "172.20.10.1" || ip == "192.168.43.1" || ip == "192.168.137.1" || ip.hasPrefix("10.") {
            return true
        }
        if isRandomizedMAC {
            return true
        }
        let phoneVendors = ["apple", "samsung", "oppo", "xiaomi", "google", "vivo", "realme"]
        if let vendor = ouiVendor?.lowercased(), phoneVendors.contains(where: { vendor.contains($0) }) {
            return true
        }
        return false
    }
}
