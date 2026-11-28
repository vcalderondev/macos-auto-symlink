import Foundation
import UserNotifications

enum Notifier {
    /// Offer to move data of an app that is not running.
    static let dataReadyCategory = "DATA_READY"
    /// Offer to move data of an app that is running: quit it now, or move it when it quits.
    static let dataReadyRunningCategory = "DATA_READY_RUNNING"

    static let linkAction = "LINK_ACTION"
    static let quitAndMoveAction = "QUIT_AND_MOVE_ACTION"
    static let moveWhenQuitAction = "MOVE_WHEN_QUIT_ACTION"
    static let ignoreAction = "IGNORE_ACTION"
    static let appPathKey = "appPath"

    static func setup(delegate: UNUserNotificationCenterDelegate) {
        let center = UNUserNotificationCenter.current()
        center.delegate = delegate
        let link = UNNotificationAction(identifier: linkAction, title: L("notification.action.link"), options: [])
        let quitAndMove = UNNotificationAction(identifier: quitAndMoveAction, title: L("notification.action.quitAndMove"), options: [])
        let moveWhenQuit = UNNotificationAction(identifier: moveWhenQuitAction, title: L("notification.action.moveWhenQuit"), options: [])
        let ignore = UNNotificationAction(identifier: ignoreAction, title: L("notification.action.ignore"), options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: dataReadyCategory, actions: [link, ignore],
                                   intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: dataReadyRunningCategory, actions: [quitAndMove, moveWhenQuit, ignore],
                                   intentIdentifiers: [], options: []),
        ])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Informational: a new app was installed and is being watched until it creates data.
    static func notifyNewApp(_ app: InstalledApp) {
        let content = UNMutableNotificationContent()
        content.title = L("notification.newApp.title", app.name)
        content.body = L("notification.newApp.body")
        content.userInfo = [appPathKey: app.id]
        post(id: "new-app-\(app.id)", content)
    }

    /// Actionable: the app now has data that can be moved.
    static func notifyDataReady(_ app: InstalledApp, folderCount: Int, size: Int64, isRunning: Bool) {
        let content = UNMutableNotificationContent()
        let sizeText = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        content.title = L("notification.dataReady.title", app.name)
        content.body = isRunning
            ? L("notification.dataReady.bodyRunning", folderCount, sizeText)
            : L("notification.dataReady.body", folderCount, sizeText)
        content.categoryIdentifier = isRunning ? dataReadyRunningCategory : dataReadyCategory
        content.userInfo = [appPathKey: app.id]
        content.sound = .default
        // Same identifier as the "new app" notice, so it replaces it in Notification Center.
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
