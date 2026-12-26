import Foundation
import Network

struct PingResult: Identifiable, Sendable {
    let id = UUID()
    let targetName: String
    let host: String
    let avgLatencyMs: Double?
    let minLatencyMs: Double?
    let maxLatencyMs: Double?
    let packetLossPercent: Double
    let isReachable: Bool
    let measuredAt: Date
}

struct ArpEntry: Identifiable, Sendable, Hashable {
    var id: String { "\(ipAddress)-\(macAddress)" }
    let ipAddress: String
    let macAddress: String
    let interfaceName: String
    let vendorName: String?
    let isRandomizedMAC: Bool
}

struct DiscoveredService: Identifiable, Sendable, Hashable {
    var id: String { "\(name)-\(serviceType)" }
    let name: String
    let serviceType: String
    let domain: String
}

enum NetworkDiagnosticsService {
    static func runPing(targetName: String, host: String, count: Int = 4) async -> PingResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/sbin/ping")
                process.arguments = ["-c", "\(count)", "-t", "5", host]

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe

                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8) ?? ""
                    let parsed = parsePingOutput(output, targetName: targetName, host: host)
                    continuation.resume(returning: parsed)
                } catch {
                    continuation.resume(returning: PingResult(
                        targetName: targetName,
                        host: host,
                        avgLatencyMs: nil,
                        minLatencyMs: nil,
                        maxLatencyMs: nil,
                        packetLossPercent: 100,
                        isReachable: false,
                        measuredAt: .now
                    ))
                }
            }
        }
    }

    static func scanLocalArpTable() async -> [ArpEntry] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/sbin/arp")
                process.arguments = ["-an"]

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = Pipe()

                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8) ?? ""
                    continuation.resume(returning: parseArpOutput(output))
                } catch {
                    continuation.resume(returning: [])
                }
            }
        }
    }

    static func discoverBonjourServices(durationSeconds: Double = 2.5) async -> [DiscoveredService] {
        let types = ["_http._tcp", "_ssh._tcp", "_airplay._tcp", "_smb._tcp", "_ipp._tcp"]
        let collector = BonjourCollector()
        let queue = DispatchQueue(label: "com.inetwork.bonjour")
        var browsers: [NWBrowser] = []

        for type in types {
            let descriptor = NWBrowser.Descriptor.bonjour(type: type, domain: "local.")
            let browser = NWBrowser(for: descriptor, using: .tcp)
            browser.browseResultsChangedHandler = { results, _ in
                for result in results {
                    if case let .service(name, svcType, domain, _) = result.endpoint {
                        let item = DiscoveredService(name: name, serviceType: svcType, domain: domain)
                        Task { await collector.add(item) }
                    }
                }
            }
            browser.start(queue: queue)
            browsers.append(browser)
        }

        try? await Task.sleep(for: .seconds(durationSeconds))
        for browser in browsers {
            browser.cancel()
        }
        return await collector.snapshot()
    }

    private static func parsePingOutput(_ output: String, targetName: String, host: String) -> PingResult {
        var loss: Double = 100
        if let lossRange = output.range(of: #"([0-9]+(?:\.[0-9]+)?)% packet loss"#, options: .regularExpression) {
            let match = String(output[lossRange]).replacingOccurrences(of: "% packet loss", with: "")
            loss = Double(match) ?? 100
        }

        var minMs: Double?
        var avgMs: Double?
        var maxMs: Double?

        if let statsRange = output.range(of: #"=\s*([0-9.]+)/([0-9.]+)/([0-9.]+)/([0-9.]+)\s*ms"#, options: .regularExpression) {
            let snippet = String(output[statsRange])
                .replacingOccurrences(of: "=", with: "")
                .replacingOccurrences(of: "ms", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = snippet.split(separator: "/").compactMap { Double($0) }
            if parts.count >= 3 {
                minMs = parts[0]
                avgMs = parts[1]
                maxMs = parts[2]
            }
        }

        return PingResult(
            targetName: targetName,
            host: host,
            avgLatencyMs: avgMs,
            minLatencyMs: minMs,
            maxLatencyMs: maxMs,
            packetLossPercent: loss,
            isReachable: avgMs != nil && loss < 100,
            measuredAt: .now
        )
    }

    private static func parseArpOutput(_ output: String) -> [ArpEntry] {
        var entries: [ArpEntry] = []
        let lines = output.split(separator: "\n")

        for line in lines {
            let text = String(line)
            guard let ipStart = text.firstIndex(of: "("),
                  let ipEnd = text.firstIndex(of: ")"),
                  ipStart < ipEnd else { continue }
            let ip = String(text[text.index(after: ipStart)..<ipEnd])

            guard let atRange = text.range(of: " at "),
                  let onRange = text.range(of: " on ") else { continue }

            let rawMAC = String(text[atRange.upperBound..<onRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            if rawMAC == "(incomplete)" || rawMAC == "ff:ff:ff:ff:ff:ff" { continue }

            // Pad single-digit hex octets from macOS arp output (e.g. "0:f:f5" -> "00:0F:F5")
            let normalizedMAC = rawMAC
                .split(separator: ":")
                .map { $0.count == 1 ? "0\($0)" : String($0) }
                .joined(separator: ":")
                .uppercased()

            let afterOn = text[onRange.upperBound...]
            let iface = String(afterOn.split(separator: " ").first ?? "")

            // Skip multicast/broadcast IPs
            if ip.hasPrefix("224.") || ip.hasPrefix("239.") || ip.hasSuffix(".255") { continue }

            let vendor = OuiVendorService.shared.lookupVendor(mac: normalizedMAC)
            entries.append(ArpEntry(
                ipAddress: ip,
                macAddress: normalizedMAC,
                interfaceName: iface,
                vendorName: vendor,
                isRandomizedMAC: NetworkFormatting.isRandomizedMAC(normalizedMAC)
            ))
        }

        return entries.sorted { $0.ipAddress.localizedStandardCompare($1.ipAddress) == .orderedAscending }
    }
}

private actor BonjourCollector {
    private var items: Set<DiscoveredService> = []

    func add(_ item: DiscoveredService) {
        items.insert(item)
    }

    func snapshot() -> [DiscoveredService] {
        items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
