import SwiftUI

struct MenuBarLabelView: View {
    @Environment(NetworkStore.self) private var store

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: store.connectionError == nil ? "wifi" : "wifi.exclamationmark")
            if store.showSpeedsInMenuBar {
                Text("↓\(NetworkFormatting.formatCompactSpeed(kbps: store.overview.totalDownloadKBps)) ↑\(NetworkFormatting.formatCompactSpeed(kbps: store.overview.totalUploadKBps))")
                    .font(.caption.monospacedDigit())
            }
        }
    }
}
