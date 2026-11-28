import AppKit
import SwiftUI
import UserNotifications

@main
struct AutoSymlinkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        if CommandLine.arguments.contains("--self-test") { exit(SelfTest.run() ? 0 : 1) }
        if CommandLine.arguments.contains("--scan") { SelfTest.printScan(); exit(0) }
    }

    var body: some Scene {
        MenuBarExtra("AutoSymlink", systemImage: "link.circle") {
            MenuView(store: delegate.store, openWindow: { delegate.showMainWindow() })
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    let store = AppStore()
    private var watcher: DirectoryWatcher?
    private var dataWatcher: DirectoryWatcher?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Notifier.setup(delegate: self)
        store.onRequestWindow = { [weak self] in self?.showMainWindow() }
        store.refresh()

        watcher = DirectoryWatcher(paths: AppScanner.appDirectories.map(\.path)) { [weak self] in
            Task { @MainActor in self?.store.scheduleRescan(after: 4) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            Task { @MainActor in self?.store.appTerminated(app) }
        }
        // While some new app is waiting for data, watch where data usually appears.
        dataWatcher = DirectoryWatcher(
            paths: [AppScanner.applicationSupport, AppScanner.caches, AppScanner.home].map(\.path)
        ) { [weak self] in
            Task { @MainActor in
                guard let self, !self.store.watchingApps.isEmpty else { return }
                self.store.scheduleRescan(after: 3)
            }
        }
        // Coming back (e.g. from System Settings after granting Full Disk Access): refresh statuses.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.store.refresh(detectNew: false) }
        }
        // A newly mounted drive may make the destination available again.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didMountNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.store.refresh(detectNew: false) }
        }

        if store.destinationPath == nil { showMainWindow() }
    }

    func showMainWindow() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 780, height: 580),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false
            )
            w.title = "AutoSymlink"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentView = NSHostingView(rootView: MainView(store: store))
            w.center()
            w.setFrameAutosaveName("MainWindow")
            window = w
        }
        // Show the app in the Dock while its window is open.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: - Notifications

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.actionIdentifier
        let appPath = response.notification.request.content.userInfo[Notifier.appPathKey] as? String
        completionHandler()
        Task { @MainActor in
            switch action {
            case Notifier.linkAction:
                if let appPath { self.store.handleMigrationResponse(appPath: appPath, action: .moveNow) }
            case Notifier.quitAndMoveAction:
                if let appPath { self.store.handleMigrationResponse(appPath: appPath, action: .quitAndMove) }
            case Notifier.moveWhenQuitAction:
                if let appPath { self.store.handleMigrationResponse(appPath: appPath, action: .moveWhenQuit) }
            case Notifier.ignoreAction, UNNotificationDismissActionIdentifier:
                break
            default:
                self.showMainWindow()
            }
        }
    }
}
