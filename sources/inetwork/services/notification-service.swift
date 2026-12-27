import Foundation
import UserNotifications

@MainActor
final class NotificationService {
    static let shared = NotificationService()
    private var isAuthorized = false

    private var isRunningInAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    func requestPermissionIfAvailable() {
        guard isRunningInAppBundle else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Task { @MainActor in
                self.isAuthorized = granted
            }
        }
    }

    func notifyNewDevice(name: String, ip: String, mac: String) {
        guard isRunningInAppBundle, isAuthorized else { return }
        let content = UNMutableNotificationContent()
        content.title = "New Device Joined Your Wi-Fi"
        content.body = "\(name) connected at \(ip) (\(mac))"
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "inetwork-new-\(mac)-\(Int(Date.now.timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func deliverImmediateBackgroundAlert(name: String, ip: String, mac: String) async {
        guard isRunningInAppBundle else { return }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

        let content = UNMutableNotificationContent()
        content.title = "New Device Joined Your Wi-Fi"
        content.body = "\(name) connected at \(ip) (\(mac))"
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "inetwork-bg-\(mac)-\(Int(Date.now.timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }
}
