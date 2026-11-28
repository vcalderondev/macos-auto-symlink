import AppKit
import Foundation

/// An application installed in /Applications or ~/Applications.
struct InstalledApp: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let bundleID: String?
    /// Names the app typically uses for its data folders.
    let nameCandidates: [String]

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
    case home
    case custom

    var label: String {
        switch self {
        case .applicationSupport: return L("folderKind.applicationSupport")
        case .home: return L("folderKind.home")
        case .custom: return L("folderKind.custom")
        }
    }

    /// Subfolder inside `<destination>/<App>/` where this kind of data is stored.
    /// Not localized: it is part of the on-disk layout.
    var subfolder: String {
        switch self {
        case .applicationSupport: return "Application Support"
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

    var isLocal: Bool { if case .local = self { return true } else { return false } }
    var isLinked: Bool { if case .linked = self { return true } else { return false } }
}

/// A data folder of an app, at its original location.
struct DataFolder: Identifiable, Hashable, Sendable {
    let path: String
    let kind: FolderKind
    let status: FolderStatus

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var displayPath: String { (path as NSString).abbreviatingWithTildeInPath }
}

struct StatusMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}
