import AppKit
import Foundation

/// An application installed in /Applications or ~/Applications.
struct InstalledApp: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let bundleID: String?
    /// Names the app typically uses for its data folders.
    let nameCandidates: [String]
    /// App groups from the code signature; used to find its group containers.
    let appGroups: [String]

    var id: String { url.path }

    /// File-system-safe name used for the app's folder inside the destination.
    var folderName: String {
        name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    }

    var isRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { matches($0) }
    }

    func matches(_ running: NSRunningApplication) -> Bool {
        if let bundleID, running.bundleIdentifier == bundleID { return true }
        return running.bundleURL?.standardizedFileURL.path == url.standardizedFileURL.path
    }
}

enum FolderKind: String, Codable, Sendable {
    case applicationSupport
    case caches
    case home
    case container
    case groupContainer
    case custom

    var label: String {
        switch self {
        case .applicationSupport: return L("folderKind.applicationSupport")
        case .caches: return L("folderKind.caches")
        case .container: return L("folderKind.container")
        case .groupContainer: return L("folderKind.groupContainer")
        case .home: return L("folderKind.home")
        case .custom: return L("folderKind.custom")
        }
    }

    /// Sandbox containers can't be relocated: the App Sandbox checks the resolved path, so an app
    /// whose container is a symlink to another drive loses access to its own data.
    var isProtected: Bool { self == .container || self == .groupContainer }

    /// Subfolder inside `<destination>/<App>/` where this kind of data is stored.
    /// Not localized: it is part of the on-disk layout.
    var subfolder: String {
        switch self {
        case .applicationSupport: return "Application Support"
        case .caches: return "Caches"
        case .container: return "Containers"
        case .groupContainer: return "Group Containers"
        case .home: return "Home"
        case .custom: return "Other"
        }
    }
}

enum FolderStatus: Hashable, Sendable {
    /// A real folder in its original location.
    case local
    /// A symbolic link whose target exists.
    case linked(target: String)
    /// A symbolic link whose target is missing (e.g. the drive is disconnected).
    case broken(target: String)
    /// A real folder that macOS privacy protection (e.g. a `com.apple.macl` access list, as on
    /// Chrome's profile) won't let AutoSymlink read. Movable only after granting Full Disk Access.
    case blocked

    var isLocal: Bool { if case .local = self { return true } else { return false } }
    var isLinked: Bool { if case .linked = self { return true } else { return false } }
    var isBroken: Bool { if case .broken = self { return true } else { return false } }
    var isBlocked: Bool { self == .blocked }
}

/// A data folder of an app, at its original location.
struct DataFolder: Identifiable, Hashable, Sendable {
    let path: String
    let kind: FolderKind
    let status: FolderStatus
    /// Path relative to the root it was found in (e.g. `Riot Games/Riot Client` inside
    /// Application Support). Mirrored in the destination so nested folders never collide.
    var relativePath: String? = nil

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var destinationRelativePath: String { relativePath ?? name }
    /// A real local folder that AutoSymlink is allowed to move.
    var isMovable: Bool { status.isLocal && !kind.isProtected }
    var displayPath: String { (path as NSString).abbreviatingWithTildeInPath }
}

struct StatusMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}
