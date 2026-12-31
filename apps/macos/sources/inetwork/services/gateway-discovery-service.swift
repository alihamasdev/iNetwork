import Foundation

enum GatewayDiscoveryService {
    /// Reads the active default router gateway IP from macOS routing table (same IP shown in System Settings → Wi-Fi → Router).
    static func detectDefaultGateway() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/route")
        process.arguments = ["-n", "get", "default"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let output = String(data: data, encoding: .utf8) else { return nil }

            for line in output.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("gateway:") {
                    let ip = trimmed
                        .replacingOccurrences(of: "gateway:", with: "")
                        .trimmingCharacters(in: .whitespaces)
                    if !ip.isEmpty {
                        return ip
                    }
                }
            }
        } catch {
            return nil
        }
        return nil
    }
}
