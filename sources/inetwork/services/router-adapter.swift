import Foundation

enum RouterAdapterKind: String, CaseIterable, Identifiable, Sendable {
    case tendaF3
    case mock

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tendaF3: "Tenda Router (192.168.0.1)"
        case .mock: "Demo / Simulator Mode"
        }
    }
}

struct DevicePolicyUpdate: Sendable {
    let macAddress: String
    let customName: String?
    let downloadLimitKBps: Int   // 0 = unlimited
    let uploadLimitKBps: Int     // 0 = unlimited
    let isBlocked: Bool
}

protocol RouterAdapter: Sendable {
    var kind: RouterAdapterKind { get }
    var host: String { get async }

    func configure(host: String, password: String?) async
    func fetchSnapshot() async throws -> RouterSnapshot
    func applyDevicePolicy(_ update: DevicePolicyUpdate) async throws
    func fetchWifiSettings() async throws -> WifiSettings
    func updateWifiSettings(_ settings: WifiSettings) async throws
    func fetchLanWanSettings() async throws -> LanWanSettings
    func rebootRouter() async throws
}
