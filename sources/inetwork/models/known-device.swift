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
    var notes: String
    var isTrusted: Bool
    var savedDownloadLimitKBps: Int
    var savedUploadLimitKBps: Int
    var isBlocked: Bool
    var autoReapplyToRouter: Bool
    var firstSeenAt: Date
    var lastSeenAt: Date

    init(
        macAddress: String,
        customName: String? = nil,
        lastRouterHostname: String = "Unknown",
        lastIPAddress: String = "",
        vendorName: String? = nil,
        category: DeviceCategory = .unknown,
        notes: String = "",
        isTrusted: Bool = false,
        savedDownloadLimitKBps: Int = 0,
        savedUploadLimitKBps: Int = 0,
        isBlocked: Bool = false,
        autoReapplyToRouter: Bool = true,
        firstSeenAt: Date = .now,
        lastSeenAt: Date = .now
    ) {
        self.macAddress = NetworkFormatting.normalizeMAC(macAddress)
        self.customName = customName
        self.lastRouterHostname = lastRouterHostname
        self.lastIPAddress = lastIPAddress
        self.vendorName = vendorName
        self.categoryRaw = category.rawValue
        self.notes = notes
        self.isTrusted = isTrusted
        self.savedDownloadLimitKBps = savedDownloadLimitKBps
        self.savedUploadLimitKBps = savedUploadLimitKBps
        self.isBlocked = isBlocked
        self.autoReapplyToRouter = autoReapplyToRouter
        self.firstSeenAt = firstSeenAt
        self.lastSeenAt = lastSeenAt
    }

    var category: DeviceCategory {
        get { DeviceCategory(rawValue: categoryRaw) ?? .unknown }
        set { categoryRaw = newValue.rawValue }
    }

    var displayName: String {
        if let custom = customName?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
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
}
