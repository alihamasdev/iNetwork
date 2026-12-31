import Foundation
import SwiftData

@Model
final class SpeedSample {
    var timestamp: Date
    var totalDownloadKBps: Double
    var totalUploadKBps: Double
    var onlineDeviceCount: Int

    init(
        timestamp: Date = .now,
        totalDownloadKBps: Double,
        totalUploadKBps: Double,
        onlineDeviceCount: Int
    ) {
        self.timestamp = timestamp
        self.totalDownloadKBps = totalDownloadKBps
        self.totalUploadKBps = totalUploadKBps
        self.onlineDeviceCount = onlineDeviceCount
    }
}
