import Foundation

enum RouterAdapterKind: String, CaseIterable, Identifiable, Sendable {
    case tendaF3

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tendaF3: "Tenda Router"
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
    func fetchStatus() async throws -> RouterStatusSnapshot
    func fetchQos() async throws -> RouterQosSnapshot
    func applyDevicePolicy(_ update: DevicePolicyUpdate) async throws
    func fetchWifiSettings() async throws -> WifiSettings
    func updateWifiSettings(_ settings: WifiSettings) async throws
    func fetchLanWanSettings() async throws -> LanWanSettings
    func fetchInternetSettings() async throws -> InternetSettingsSnapshot
    func fetchInternetConnectionStatus() async throws -> InternetConnectionStatus
    func updateInternetSettings(type: InternetConnectionType, profile: InternetProfileConfig) async throws
    func cloneHostMAC(_ macAddress: String) async throws
    func fetchStaticIPs() async throws -> StaticIPSnapshot
    func updateStaticIPs(_ reservations: [StaticIPReservation]) async throws
    func fetchPortForwardingRules() async throws -> PortForwardingSnapshot
    func updatePortForwardingRules(_ rules: [PortForwardingRule]) async throws
    func fetchRemoteAccessSettings() async throws -> RemoteAccessSettings
    func updateRemoteAccessSettings(_ settings: RemoteAccessSettings) async throws
    func fetchRouterManagementInfo() async throws -> RouterManagementInfo
    func updateAutoMaintenance(isEnabled: Bool) async throws
    func fetchHasLoginPassword() async throws -> Bool
    func rebootRouter() async throws
    func factoryResetRouter() async throws
    func downloadConfigurationBackup() async throws -> Data
    func uploadConfigurationRestore(fileData: Data, filename: String) async throws
    func downloadSystemLog() async throws -> Data
    func uploadFirmwareUpgrade(fileData: Data, filename: String) async throws
}
