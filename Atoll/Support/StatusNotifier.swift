import AppKit
import Foundation
import UserNotifications

@MainActor
final class StatusNotifier: NSObject, UNUserNotificationCenterDelegate {
    func prepare() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func announce(_ event: StatusEvent, task: BoardTask?) {
        let content = UNMutableNotificationContent()
        content.title = event.announcementHeadline(for: task)
        if let task {
            if let session = task.session {
                content.subtitle = session.source.title
                content.body = session.title
            } else if !task.progress.isEmpty {
                content.body = task.progress
            }
        }
        content.sound = .default
        content.userInfo = ["taskNumber": event.taskNumber]
        let request = UNNotificationRequest(identifier: "atoll-\(event.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
