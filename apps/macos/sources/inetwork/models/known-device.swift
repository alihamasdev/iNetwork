import Foundation
import SwiftData

@Model
final class KnownDevice {
    @Attribute(.unique) var macAddress: String
    var customName: String?
    var lastRouterHostname: String
    var lastIPAddress: String
    var vendorName: String?
    var categoryRaw: String
    var deviceModel: String = ""
    var isTrusted: Bool
    var savedDownloadLimitKBps: Int
    var savedUploadLimitKBps: Int
    var isBlocked: Bool
    var firstSeenAt: Date
    var lastSeenAt: Date
    /// Comma-separated normalized gateway MACs of routers where this device has been seen.
    var routerGatewayMACsRaw: String = ""

    init(
        macAddress: String,
        customName: String? = nil,
        lastRouterHostname: String = "Unknown",
        lastIPAddress: String = "",
        vendorName: String? = nil,
        category: DeviceCategory = .unknown,
        deviceModel: String = "",
        isTrusted: Bool = false,
        savedDownloadLimitKBps: Int = 0,
        savedUploadLimitKBps: Int = 0,
        isBlocked: Bool = false,
        firstSeenAt: Date = .now,
        lastSeenAt: Date = .now,
        routerGatewayMAC: String? = nil
    ) {
        self.macAddress = NetworkFormatting.normalizeMAC(macAddress)
        self.customName = customName
        self.lastRouterHostname = lastRouterHostname
        self.lastIPAddress = lastIPAddress
        self.vendorName = vendorName
        self.categoryRaw = category.rawValue
        self.deviceModel = deviceModel
        self.isTrusted = isTrusted
        self.savedDownloadLimitKBps = savedDownloadLimitKBps
        self.savedUploadLimitKBps = savedUploadLimitKBps
        self.isBlocked = isBlocked
        self.firstSeenAt = firstSeenAt
        self.lastSeenAt = lastSeenAt
        if let gw = routerGatewayMAC?.trimmingCharacters(in: .whitespacesAndNewlines), !gw.isEmpty {
            self.routerGatewayMACsRaw = NetworkFormatting.normalizeMAC(gw)
        } else {
            self.routerGatewayMACsRaw = ""
        }
    }

    var category: DeviceCategory {
        get { DeviceCategory(rawValue: categoryRaw) ?? .unknown }
        set { categoryRaw = newValue.rawValue }
    }

    var displayName: String {
        if let custom = customName?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        if !deviceModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return deviceModel
        }
        let host = lastRouterHostname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !host.isEmpty && host.caseInsensitiveCompare("Unknown") != .orderedSame {
            return host
        }
        if let vendor = vendorName, !vendor.isEmpty {
            return "\(vendor) Device"
        }
        return "Device (\(macAddress.suffix(5)))"
    }

    var hasCustomName: Bool {
        guard let custom = customName?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !custom.isEmpty
    }

    var isRandomizedMAC: Bool {
        NetworkFormatting.isRandomizedMAC(macAddress)
    }

    var routerGatewayMACs: Set<String> {
        Set(
            routerGatewayMACsRaw
                .split(separator: ",")
                .map { NetworkFormatting.normalizeMAC(String($0)) }
                .filter { !$0.isEmpty }
        )
    }

    func belongsTo(gatewayMAC: String) -> Bool {
        let normalized = NetworkFormatting.normalizeMAC(gatewayMAC)
        guard !normalized.isEmpty else { return true }
        return routerGatewayMACs.contains(normalized)
    }

    @discardableResult
    func addGatewayMAC(_ gatewayMAC: String?) -> Bool {
        guard let gatewayMAC, !gatewayMAC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        let normalized = NetworkFormatting.normalizeMAC(gatewayMAC)
        var set = routerGatewayMACs
        guard !set.contains(normalized) else { return false }
        set.insert(normalized)
        routerGatewayMACsRaw = set.sorted().joined(separator: ",")
        return true
    }

    func removeGatewayMAC(_ gatewayMAC: String?) {
        guard let gatewayMAC, !gatewayMAC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        let normalized = NetworkFormatting.normalizeMAC(gatewayMAC)
        var set = routerGatewayMACs
        set.remove(normalized)
        routerGatewayMACsRaw = set.sorted().joined(separator: ",")
    }
}
