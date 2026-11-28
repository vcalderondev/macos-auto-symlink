import AppKit
import Foundation
import ServiceManagement

/// Central app state: detected apps, their folders, the destination, and two queues:
/// - `watchingApps`: newly installed apps with no movable data yet; the user is offered to move
///   their data as soon as some appears.
/// - `pendingApps`: apps the user agreed to move while they were running; moved when they quit.
@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var apps: [InstalledApp] = []
    @Published private(set) var folders: [String: [DataFolder]] = [:]
    @Published private(set) var busyPaths: Set<String> = []
    @Published private(set) var pendingApps: Set<String> {
        didSet { defaults.set(Array(pendingApps), forKey: Keys.pending) }
    }
    @Published private(set) var watchingApps: Set<String> {
        didSet { defaults.set(Array(watchingApps), forKey: Keys.watching) }
    }
    @Published private(set) var destinationPath: String? {
        didSet { defaults.set(destinationPath, forKey: Keys.destination) }
    }
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var message: StatusMessage?

    /// Set by the AppDelegate so the store can bring up the main window.
    var onRequestWindow: (() -> Void)?

    private let defaults = UserDefaults.standard
    private var knownApps: Set<String>
    private var customFolders: [String: [String]]
    private var rescanWork: DispatchWorkItem?

    private enum Keys {
        static let destination = "destinationPath"
        static let pending = "pendingApps"
        static let watching = "watchingApps"
        static let known = "knownApps"
        static let knownInitialized = "knownAppsInitialized"
        static let custom = "customFolders"
    }

    init() {
        destinationPath = defaults.string(forKey: Keys.destination)
        pendingApps = Set(defaults.stringArray(forKey: Keys.pending) ?? [])
        watchingApps = Set(defaults.stringArray(forKey: Keys.watching) ?? [])
        knownApps = Set(defaults.stringArray(forKey: Keys.known) ?? [])
        customFolders = (defaults.dictionary(forKey: Keys.custom) as? [String: [String]]) ?? [:]
    }

    // MARK: - Destination

    var hasBlockedFolders: Bool {
        folders.values.contains { $0.contains { $0.status.isBlocked } }
    }

    var destinationAvailable: Bool {
        guard let destinationPath else { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: destinationPath, isDirectory: &isDir) && isDir.boolValue
    }

    func chooseDestination() {
        let panel = NSOpenPanel()
        panel.title = L("panel.destination.title")
        panel.prompt = L("panel.destination.prompt")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if let destinationPath { panel.directoryURL = URL(fileURLWithPath: destinationPath) }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let path = url.standardizedFileURL.path
        let library = AppScanner.home.appendingPathComponent("Library").path
        if path == AppScanner.home.path || path.hasPrefix(library + "/") || path == library {
            message = StatusMessage(text: L("error.destinationInLibrary"), isError: true)
            return
        }
        destinationPath = path
        message = StatusMessage(text: L("message.destinationSet", path), isError: false)
        processPendingIfPossible()
    }

    private func destinationURLOrReport() -> URL? {
        guard let destinationPath else {
            message = StatusMessage(text: L("error.chooseDestinationFirst"), isError: true)
            onRequestWindow?()
            return nil
        }
        guard destinationAvailable else {
            message = StatusMessage(text: LinkError.destinationUnavailable(destinationPath).localizedDescription, isError: true)
            return nil
        }
        return URL(fileURLWithPath: destinationPath)
    }

    // MARK: - Scanning

    func refresh(detectNew: Bool = true) {
        let custom = customFolders
        Task {
            let (scan, map) = await Task.detached(priority: .userInitiated) {
                let scan = AppScanner.scanApplications()
                var map: [String: [DataFolder]] = [:]
                for app in scan.apps {
                    map[app.id] = AppScanner.dataFolders(for: app, customPaths: custom[app.id] ?? [])
                }
                return (scan, map)
            }.value
            apps = scan.apps
            folders = map
            if detectNew { handleNewApps(scan.apps) }
            checkWatchedApps()
            // Some .app is still being copied: look again shortly.
            if !scan.incomplete.isEmpty { scheduleRescan(after: 10) }
            processPendingIfPossible()
        }
    }

    /// Debounced rescan (an install produces a burst of file-system events).
    func scheduleRescan(after seconds: Double) {
        rescanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        rescanWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func reloadFolders(for app: InstalledApp) {
        folders[app.id] = AppScanner.dataFolders(for: app, customPaths: customFolders[app.id] ?? [])
    }

    private func handleNewApps(_ apps: [InstalledApp]) {
        let current = Set(apps.map(\.id))
        // First launch: apps that are already installed are not announced.
        guard defaults.bool(forKey: Keys.knownInitialized) else {
            knownApps = current
            defaults.set(Array(knownApps), forKey: Keys.known)
            defaults.set(true, forKey: Keys.knownInitialized)
            return
        }
        let newApps = apps.filter { !knownApps.contains($0.id) }
        guard !newApps.isEmpty else { return }
        knownApps.formUnion(current)
        defaults.set(Array(knownApps), forKey: Keys.known)
        for app in newApps {
            if hasMovableData(app) {
                offerMigration(app) // e.g. a reinstall: data is already there
            } else {
                watchingApps.insert(app.id)
                Notifier.notifyNewApp(app)
            }
        }
    }

    // MARK: - Actions

    struct LinkResult { var moved = 0; var errors: [String] = [] }

    @discardableResult
    func moveAndLink(app: InstalledApp, only: [DataFolder]? = nil, silent: Bool = false) async -> LinkResult {
        var result = LinkResult()
        guard let root = destinationURLOrReport() else { return result }
        if app.isRunning {
            pendingApps.insert(app.id)
            message = StatusMessage(text: L("message.appRunningPending", app.name), isError: false)
            return result
        }
        let targets = (only ?? folders[app.id] ?? []).filter { $0.isMovable }
        let appFolder = app.folderName
        for folder in targets {
            busyPaths.insert(folder.path)
            do {
                try await Task.detached(priority: .userInitiated) {
                    _ = try LinkManager.moveAndLink(folder: folder, appFolderName: appFolder, root: root)
                }.value
                result.moved += 1
            } catch {
                result.errors.append("\(folder.displayPath): \(error.localizedDescription)")
            }
            busyPaths.remove(folder.path)
        }
        reloadFolders(for: app)
        if result.moved > 0 && only == nil { pendingApps.remove(app.id) }
        if !silent {
            if result.errors.isEmpty {
                message = StatusMessage(text: L("message.linked", app.name, result.moved), isError: false)
            } else {
                message = StatusMessage(text: result.errors.joined(separator: "\n"), isError: true)
            }
        }
        return result
    }

    func restore(_ folder: DataFolder, of app: InstalledApp) async {
        if app.isRunning {
            message = StatusMessage(text: L("error.quitBeforeRestore", app.name), isError: true)
            return
        }
        busyPaths.insert(folder.path)
        let root = destinationPath.map { URL(fileURLWithPath: $0) }
        do {
            try await Task.detached(priority: .userInitiated) {
                try LinkManager.restore(linkPath: folder.path, destinationRoot: root)
            }.value
            message = StatusMessage(text: L("message.restored", folder.displayPath), isError: false)
        } catch {
            message = StatusMessage(text: error.localizedDescription, isError: true)
        }
        busyPaths.remove(folder.path)
        reloadFolders(for: app)
    }

    func addCustomFolder(for app: InstalledApp) {
        let panel = NSOpenPanel()
        panel.title = L("panel.addFolder.title", app.name)
        panel.prompt = L("panel.addFolder.prompt")
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.showsHiddenFiles = true
        panel.directoryURL = AppScanner.home
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        var list = customFolders[app.id] ?? []
        for url in panel.urls where !list.contains(url.path) { list.append(url.path) }
        customFolders[app.id] = list
        defaults.set(customFolders, forKey: Keys.custom)
        reloadFolders(for: app)
    }

    func removeCustomFolder(_ folder: DataFolder, of app: InstalledApp) {
        customFolders[app.id]?.removeAll { $0 == folder.path }
        defaults.set(customFolders, forKey: Keys.custom)
        reloadFolders(for: app)
    }

    func cancelPending(_ app: InstalledApp) {
        pendingApps.remove(app.id)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = StatusMessage(text: L("error.launchAtLogin", error.localizedDescription), isError: true)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - New and pending apps

    enum MigrationAction { case moveNow, quitAndMove, moveWhenQuit }

    /// Handles the user's answer to a "data can be moved" notification.
    func handleMigrationResponse(appPath: String, action: MigrationAction) {
        guard destinationPath != nil else {
            pendingApps.insert(appPath)
            message = StatusMessage(text: L("message.newAppPendingNoDestination"), isError: false)
            onRequestWindow?()
            return
        }
        guard let app = apps.first(where: { $0.id == appPath }) else { return }
        switch action {
        case .quitAndMove:
            quitAndMove(app)
        case .moveWhenQuit:
            moveWhenQuit(app)
        case .moveNow:
            // The app may have been opened since the notification was shown.
            if app.isRunning { moveWhenQuit(app) } else { Task { await moveAndLinkAndNotify(app) } }
        }
    }

    /// Asks the app to quit (like ⌘Q, so it can still ask about unsaved changes) and moves its
    /// data as soon as it has closed. If the user cancels the quit, the app simply stays pending.
    func quitAndMove(_ app: InstalledApp) {
        guard destinationURLOrReport() != nil else { return }
        pendingApps.insert(app.id)
        for running in NSWorkspace.shared.runningApplications where app.matches(running) {
            running.terminate()
        }
        message = StatusMessage(text: L("message.quitting", app.name), isError: false)
    }

    /// Queues the app so its data is moved the next time it quits.
    func moveWhenQuit(_ app: InstalledApp) {
        guard destinationURLOrReport() != nil else { return }
        pendingApps.insert(app.id)
        message = StatusMessage(text: L("message.appRunningPending", app.name), isError: false)
        Notifier.notify(title: L("notification.waiting.title", app.name), body: L("notification.waiting.body"))
    }

    func stopWatching(_ app: InstalledApp) {
        watchingApps.remove(app.id)
    }

    private func hasMovableData(_ app: InstalledApp) -> Bool {
        (folders[app.id] ?? []).contains { $0.isMovable }
    }

    /// Offers to move a watched app's data once it has some. Each app is offered once; after
    /// that it can still be moved from the window.
    func checkWatchedApps() {
        let installed = Set(apps.map(\.id))
        if !apps.isEmpty { watchingApps.formIntersection(installed) } // forget uninstalled apps
        for app in apps where watchingApps.contains(app.id) && hasMovableData(app) {
            watchingApps.remove(app.id)
            offerMigration(app)
        }
    }

    private func offerMigration(_ app: InstalledApp) {
        let movable = (folders[app.id] ?? []).filter { $0.isMovable }
        let paths = movable.map(\.path)
        Task {
            let size = await Task.detached(priority: .utility) {
                paths.reduce(Int64(0)) { $0 + AppScanner.size(of: $1) }
            }.value
            Notifier.notifyDataReady(app, folderCount: movable.count, size: size, isRunning: app.isRunning)
        }
    }

    /// Called whenever any application quits.
    func appTerminated(_ running: NSRunningApplication) {
        for app in apps where app.matches(running) {
            if pendingApps.contains(app.id) {
                // Give the app a moment to finish writing its files.
                Task {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    await processPending(app)
                }
            } else if watchingApps.contains(app.id) {
                // First run just ended: its data (possibly in nested vendor folders that the
                // directory watchers can't see) should be there now.
                Task {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    reloadFolders(for: app)
                    checkWatchedApps()
                }
            }
        }
    }

    func processPendingIfPossible() {
        guard destinationAvailable else { return }
        let installed = Set(apps.map(\.id))
        if !apps.isEmpty { pendingApps.formIntersection(installed) } // forget uninstalled apps
        for app in apps where pendingApps.contains(app.id) && !app.isRunning {
            Task { await processPending(app) }
        }
    }

    private func processPending(_ app: InstalledApp) async {
        guard pendingApps.contains(app.id), !app.isRunning, destinationAvailable else { return }
        reloadFolders(for: app)
        guard (folders[app.id] ?? []).contains(where: { $0.isMovable }) else { return }
        await moveAndLinkAndNotify(app)
    }

    private func moveAndLinkAndNotify(_ app: InstalledApp) async {
        let result = await moveAndLink(app: app)
        if result.moved > 0 {
            Notifier.notify(title: L("notification.linked.title", app.name), body: L("notification.linked.body", result.moved))
        }
        if !result.errors.isEmpty {
            Notifier.notify(title: L("notification.error.title", app.name), body: result.errors.joined(separator: "\n"))
        }
    }
}
