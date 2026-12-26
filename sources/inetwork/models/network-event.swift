import Foundation
import SwiftData

enum NetworkEventType: String, Codable, Sendable, CaseIterable {
    case deviceJoined
    case deviceLeft
    case nameRestored
    case limitRestored
    case limitChanged
    case deviceRenamed
    case deviceBlocked
    case deviceUnblocked
    case routerRebooted
    case connectionLost
    case connectionRestored

    var title: String {
        switch self {
        case .deviceJoined: "Device Joined"
        case .deviceLeft: "Device Disconnected"
        case .nameRestored: "Name Auto-Restored"
        case .limitRestored: "Limit Auto-Restored"
        case .limitChanged: "Speed Limit Updated"
        case .deviceRenamed: "Device Renamed"
        case .deviceBlocked: "Device Blocked"
        case .deviceUnblocked: "Device Unblocked"
        case .routerRebooted: "Router Rebooted"
        case .connectionLost: "Router Unreachable"
        case .connectionRestored: "Router Connected"
        }
    }

    var symbolName: String {
        switch self {
        case .deviceJoined: "wifi.circle.fill"
        case .deviceLeft: "wifi.slash"
        case .nameRestored: "arrow.triangle.2.circlepath.circle.fill"
        case .limitRestored: "gauge.with.dots.needle.33percent"
        case .limitChanged: "speedometer"
        case .deviceRenamed: "pencil.circle.fill"
        case .deviceBlocked: "hand.raised.circle.fill"
        case .deviceUnblocked: "checkmark.circle.fill"
        case .routerRebooted: "power.circle.fill"
        case .connectionLost: "exclamationmark.triangle.fill"
        case .connectionRestored: "checkmark.shield.fill"
        }
    }
}

@Model
final class NetworkEvent {
    var timestamp: Date
    var eventTypeRaw: String
    var deviceMAC: String?
    var deviceName: String?
    var message: String

    init(
        timestamp: Date = .now,
        type: NetworkEventType,
        deviceMAC: String? = nil,
        deviceName: String? = nil,
        message: String
    ) {
        self.timestamp = timestamp
        self.eventTypeRaw = type.rawValue
        self.deviceMAC = deviceMAC.map { NetworkFormatting.normalizeMAC($0) }
        self.deviceName = deviceName
        self.message = message
    }

    var type: NetworkEventType {
        NetworkEventType(rawValue: eventTypeRaw) ?? .deviceJoined
    }
}
