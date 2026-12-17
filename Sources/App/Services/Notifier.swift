import Foundation
import UserNotifications

/// Notifiche: app bloccate (con azioni) e avvisi generali.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    enum Action: String {
        case allow15 = "DL_ALLOW_15"
        case allow60 = "DL_ALLOW_60"
        case allowAlways = "DL_ALLOW_ALWAYS"
        case open = "DL_OPEN"
    }

    static let blockedCategory = "DL_BLOCKED"

    /// (azione, chiave app)
    var onAction: ((Action, String?) -> Void)?

    private var center: UNUserNotificationCenter { .current() }

    func setup() {
        center.delegate = self
        let allow15 = UNNotificationAction(identifier: Action.allow15.rawValue, title: "Consenti per 15 minuti")
        let allow60 = UNNotificationAction(identifier: Action.allow60.rawValue, title: "Consenti per 1 ora")
        let always = UNNotificationAction(identifier: Action.allowAlways.rawValue, title: "Consenti sempre")
        let category = UNNotificationCategory(identifier: Self.blockedCategory,
                                              actions: [allow15, allow60, always],
                                              intentIdentifiers: [],
                                              options: [])
        center.setNotificationCategories([category])
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func notifyBlocked(key: String, name: String) {
        let content = UNMutableNotificationContent()
        content.title = "\(name) è stata bloccata"
        content.body = "DataLeash ha impedito a \(name) di usare la rete."
        content.categoryIdentifier = Self.blockedCategory
        content.userInfo = ["appKey": key]
        content.threadIdentifier = "blocked"
        post(id: "blocked-\(key)", content: content)
    }

    func notify(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        post(id: id, content: content)
    }

    private func post(id: String, content: UNNotificationContent) {
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let key = response.notification.request.content.userInfo["appKey"] as? String
        let action = Action(rawValue: response.actionIdentifier) ?? .open
        DispatchQueue.main.async { self.onAction?(action, key) }
        completionHandler()
    }
}
