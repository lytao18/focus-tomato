import Foundation
#if canImport(UserNotifications)
import UserNotifications

/// 本地通知调度：只负责"到点提醒"和"取消"，不持有计时状态。
public final class NotificationScheduler: @unchecked Sendable {
    public static let shared = NotificationScheduler()
    private let center = UNUserNotificationCenter.current()
    private let endIdentifier = "focus.timer.end"

    public func requestAuthorization() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    public func scheduleEnd(after seconds: TimeInterval, title: String, body: String) {
        cancelEnd()
        guard seconds > 0 else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        let request = UNNotificationRequest(identifier: endIdentifier, content: content, trigger: trigger)
        center.add(request)
    }

    public func cancelEnd() {
        center.removePendingNotificationRequests(withIdentifiers: [endIdentifier])
        center.removeDeliveredNotifications(withIdentifiers: [endIdentifier])
    }
}
#endif
