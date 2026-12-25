import Foundation
import UserNotifications

enum ScanNotifications {
    static func send(count: Int) async throws {
        guard count > 0, UserDefaults.standard.bool(forKey: "notify") else { return }
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else { return }
        let content = UNMutableNotificationContent()
        content.title = "MyMacUninstaller"
        content.body = tr("Security alerts: ", "Avisos de seguridad: ") + String(count)
        try await center.add(UNNotificationRequest(identifier: "advisories", content: content, trigger: nil))
    }
}
