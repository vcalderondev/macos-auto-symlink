import AppKit
import SwiftUI

// All user-facing strings go through `L(_:)`; passing a `String` to SwiftUI views renders it verbatim.

struct MenuView: View {
    @ObservedObject var store: AppStore
    let openWindow: () -> Void

    var body: some View {
        Button(L("menu.open"), action: openWindow)
        Button(L("menu.rescan")) { store.refresh() }
        if !store.pendingApps.isEmpty || !store.watchingApps.isEmpty {
            Divider()
        }
        if !store.watchingApps.isEmpty {
            Text(L("menu.watching", store.watchingApps.count))
        }
        if !store.pendingApps.isEmpty {
            Text(L("menu.pending", store.pendingApps.count))
        }
        Divider()
        Button(L("menu.quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

struct MainView: View {
    @ObservedObject var store: AppStore
    @StateObject private var ui = MainViewState()

    private var filteredApps: [InstalledApp] {
        store.apps.filter { app in
            let hasData = !(store.folders[app.id] ?? []).isEmpty || store.pendingApps.contains(app.id)
                || store.watchingApps.contains(app.id)
            return (!ui.onlyWithData || hasData)
                && (ui.search.isEmpty || app.name.localizedCaseInsensitiveContains(ui.search))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            DestinationBar(store: store).padding(12)
            if store.hasBlockedFolders {
                PrivacyBanner()
            }
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("main.search"), text: $ui.search).textFieldStyle(.roundedBorder)
                Toggle(L("main.onlyWithData"), isOn: $ui.onlyWithData)
                Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help(L("main.rescan.help"))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)

            if filteredApps.isEmpty {
                Spacer()
                Text(store.apps.isEmpty ? L("main.scanning") : L("main.noMatches"))
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                List(filteredApps) { app in
                    AppRow(app: app, store: store)
                }
                .listStyle(.inset)
            }

            if let message = store.message {
                HStack(alignment: .top) {
                    Image(systemName: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(message.isError ? .red : .green)
                    Text(message.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { store.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                }
                .padding(10)
                .background(message.isError ? Color.red.opacity(0.1) : Color.green.opacity(0.1))
            }
            Divider()
            HStack {
                Toggle(L("main.launchAtLogin"), isOn: Binding(
                    get: { store.launchAtLogin }, set: { store.setLaunchAtLogin($0) }
                ))
                Spacer()
                Text(L("main.footer", store.apps.count, store.pendingApps.count))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
        }
        .frame(minWidth: 680, minHeight: 480)
    }
}

struct DestinationBar: View {
    @ObservedObject var store: AppStore

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "externaldrive.fill").font(.title2).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("destination.title")).font(.headline)
                if let path = store.destinationPath {
                    Text(path)
                        .font(.callout)
                        .foregroundStyle(store.destinationAvailable ? Color.secondary : Color.red)
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    if !store.destinationAvailable {
                        Text(L("destination.unavailable")).font(.caption).foregroundStyle(.red)
                    }
                } else {
                    Text(L("destination.notSet")).foregroundStyle(.orange)
                }
            }
            Spacer()
            if let path = store.destinationPath, store.destinationAvailable {
                Button(L("destination.reveal")) {
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
                }
            }
            Button(L("destination.choose")) { store.chooseDestination() }.keyboardShortcut("o")
        }
    }
}

struct AppRow: View {
    let app: InstalledApp
    @ObservedObject var store: AppStore
    @StateObject private var ui = AppRowState()

    private var folders: [DataFolder] { store.folders[app.id] ?? [] }
    private var localCount: Int { folders.filter { $0.isMovable }.count }
    private var linkedCount: Int { folders.filter { $0.status.isLinked }.count }
    private var protectedCount: Int { folders.filter { $0.kind.isProtected }.count }
    private var blockedCount: Int { folders.filter { $0.status.isBlocked }.count }
    private var brokenCount: Int { folders.filter { $0.status.isBroken }.count }

    private var summary: String {
        if folders.isEmpty { return L("app.summary.none") }
        var parts: [String] = []
        if linkedCount > 0 { parts.append(L("app.summary.linked", linkedCount)) }
        if localCount > 0 { parts.append(L("app.summary.local", localCount)) }
        if blockedCount > 0 { parts.append(L("app.summary.blocked", blockedCount)) }
        if protectedCount > 0 { parts.append(L("app.summary.protected", protectedCount)) }
        if brokenCount > 0 { parts.append(L("app.summary.broken", brokenCount)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        DisclosureGroup(isExpanded: $ui.expanded) {
            VStack(alignment: .leading, spacing: 8) {
                if folders.isEmpty {
                    Text(L("app.noFolders")).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(folders) { folder in
                    FolderRow(folder: folder, app: app, store: store)
                }
                Button { store.addCustomFolder(for: app) } label: {
                    Label(L("app.addFolder"), systemImage: "plus")
                }
                .buttonStyle(.link).font(.caption)
            }
            .padding(.vertical, 4)
        } label: {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                    .resizable().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name).fontWeight(.medium)
                    Text(summary).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if store.watchingApps.contains(app.id) {
                    Label(L("app.watching"), systemImage: "eye").font(.caption).foregroundStyle(.blue)
                        .help(L("app.watching.help"))
                    Button(L("common.cancel")) { store.stopWatching(app) }.controlSize(.small)
                }
                if store.pendingApps.contains(app.id) {
                    Label(L("app.pending"), systemImage: "clock").font(.caption).foregroundStyle(.orange)
                        .help(L("app.pending.help"))
                    Button(L("common.cancel")) { store.cancelPending(app) }.controlSize(.small)
                }
                if localCount > 0 && !store.pendingApps.contains(app.id) {
                    Button(L("action.moveAndLink")) {
                        if app.isRunning { ui.confirmingRunning = true } else { ui.confirming = true }
                    }
                    .disabled(!store.destinationAvailable)
                }
            }
        }
        .confirmationDialog(L("confirm.title", app.name), isPresented: $ui.confirming) {
            Button(L("action.moveAndLink")) { Task { await store.moveAndLink(app: app) } }
            Button(L("common.cancel"), role: .cancel) {}
        } message: {
            Text(L("confirm.message", localCount, "\(store.destinationPath ?? "")/\(app.folderName)"))
        }
        .confirmationDialog(L("confirm.running.title", app.name), isPresented: $ui.confirmingRunning) {
            Button(L("action.quitAndMove", app.name)) { store.quitAndMove(app) }
            Button(L("action.moveWhenQuit")) { store.moveWhenQuit(app) }
            Button(L("common.cancel"), role: .cancel) {}
        } message: {
            Text(L("confirm.running.message"))
        }
    }
}

struct FolderRow: View {
    let folder: DataFolder
    let app: InstalledApp
    @ObservedObject var store: AppStore
    @StateObject private var ui = FolderRowState()

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(folder.displayPath).font(.system(.callout, design: .monospaced))
                    Text(folder.kind.label)
                        .font(.caption2)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                }
                Group {
                    if folder.kind.isProtected {
                        Text(L("folder.protected"))
                    } else {
                        switch folder.status {
                        case .local:
                            if let size = ui.size {
                                Text(L("folder.localSize", ByteCountFormatter.string(fromByteCount: size, countStyle: .file)))
                            } else {
                                Text(L("folder.local"))
                            }
                        case .linked(let target):
                            Text("→ \((target as NSString).abbreviatingWithTildeInPath)")
                        case .broken(let target):
                            Text(L("folder.broken", target)).foregroundStyle(.red)
                        case .blocked:
                            Text(L("folder.blocked")).foregroundStyle(.orange)
                        }
                    }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if folder.kind.isProtected {
                // Read-only: shown for information, never moved.
            } else if store.busyPaths.contains(folder.path) {
                ProgressView().controlSize(.small)
            } else {
                switch folder.status {
                case .local:
                    // Moving a single folder of an open app isn't offered; the app-level button
                    // can quit the app first.
                    Button(L("action.moveAndLink")) {
                        Task { await store.moveAndLink(app: app, only: [folder]) }
                    }
                    .controlSize(.small)
                    .disabled(!store.destinationAvailable || app.isRunning)
                    .help(app.isRunning ? L("folder.quitFirst.help", app.name) : "")
                case .linked(let target):
                    Button { NSWorkspace.shared.selectFile(target, inFileViewerRootedAtPath: "") } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless).help(L("folder.reveal.help"))
                    Button(L("action.restore")) { Task { await store.restore(folder, of: app) } }
                        .controlSize(.small)
                case .broken:
                    EmptyView()
                case .blocked:
                    Button(L("action.openPrivacySettings")) { Privacy.openFullDiskAccessSettings() }
                        .controlSize(.small)
                }
            }
            if folder.kind == .custom {
                Button { store.removeCustomFolder(folder, of: app) } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless).help(L("folder.remove.help"))
            }
        }
        .task(id: folder.status) {
            guard folder.isMovable else { ui.size = nil; return }
            let path = folder.path
            ui.size = await Task.detached(priority: .utility) { AppScanner.size(of: path) }.value
        }
    }

    private var icon: String {
        if folder.kind.isProtected { return "lock.fill" }
        switch folder.status {
        case .local: return "folder.fill"
        case .linked: return "link"
        case .broken: return "exclamationmark.triangle.fill"
        case .blocked: return "hand.raised.fill"
        }
    }

    private var color: Color {
        if folder.kind.isProtected { return .secondary }
        switch folder.status {
        case .local: return .blue
        case .linked: return .green
        case .broken: return .red
        case .blocked: return .orange
        }
    }
}

/// Explains why some folders are blocked and how to unblock them.
struct PrivacyBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange).font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text(L("banner.blocked.title")).fontWeight(.semibold)
                Text(L("banner.blocked.message")).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(L("action.openPrivacySettings")) { Privacy.openFullDiskAccessSettings() }
                    Button(L("action.relaunch")) { Privacy.relaunch() }
                }
                .padding(.top, 2)
            }
            Spacer()
        }
        .padding(12)
        .background(Color.orange.opacity(0.1))
    }
}

// Local view state. ObservableObject is used instead of @State so the app also builds with the
// Command Line Tools, which don't ship the SwiftUI macro plugin that @State requires.
final class MainViewState: ObservableObject {
    @Published var search = ""
    @Published var onlyWithData = true
}

final class AppRowState: ObservableObject {
    @Published var expanded = false
    @Published var confirming = false
    @Published var confirmingRunning = false
}

@MainActor
final class FolderRowState: ObservableObject {
    @Published var size: Int64?
}
