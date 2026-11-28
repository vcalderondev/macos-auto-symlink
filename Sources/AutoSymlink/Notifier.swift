import Foundation
import UserNotifications

enum Notifier {
    static let newAppCategory = "NEW_APP"
    static let linkAction = "LINK_ACTION"
    static let ignoreAction = "IGNORE_ACTION"
    static let appPathKey = "appPath"

    static func setup(delegate: UNUserNotificationCenterDelegate) {
        let center = UNUserNotificationCenter.current()
        center.delegate = delegate
        let link = UNNotificationAction(identifier: linkAction, title: L("notification.action.link"), options: [])
        let ignore = UNNotificationAction(identifier: ignoreAction, title: L("notification.action.ignore"), options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: newAppCategory, actions: [link, ignore], intentIdentifiers: [], options: [])
        ])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func notifyNewApp(_ app: InstalledApp) {
        let content = UNMutableNotificationContent()
        content.title = L("notification.newApp.title", app.name)
        content.body = L("notification.newApp.body")
        content.categoryIdentifier = newAppCategory
        content.userInfo = [appPathKey: app.id]
        content.sound = .default
        post(id: "new-app-\(app.id)", content)
    }

    static func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        post(id: UUID().uuidString, content)
    }

    private static func post(id: String, _ content: UNNotificationContent) {
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
