import Foundation

/// Finds installed applications and their data folders.
enum AppScanner {
    static let ownBundleID = "dev.autosymlink.app"

    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    static var appDirectories: [URL] {
        [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")]
    }

    static var applicationSupport: URL {
        home.appendingPathComponent("Library/Application Support")
    }

    /// Home folders that never belong to a single app.
    private static let homeBlacklist: Set<String> = [
        ".config", ".local", ".cache", ".trash", ".ssh", ".cups", ".zsh_sessions", ".zsh_history",
        ".bash_history", ".bash_sessions", ".cfusertextencoding", ".ds_store",
    ]
    /// Bundle ID suffixes too generic to be used as a folder name.
    private static let genericIDParts: Set<String> = ["app", "mac", "macos", "osx", "desktop", "client", "main"]

    struct ScanResult: Sendable {
        var apps: [InstalledApp]
        /// .app bundles still being copied (no readable Info.plist yet).
        var incomplete: [URL]
    }

    static func scanApplications() -> ScanResult {
        var result = ScanResult(apps: [], incomplete: [])
        var seenIDs = Set<String>()
        let fm = FileManager.default

        func visit(_ dir: URL, depth: Int) {
            guard let entries = try? fm.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
            ) else { return }
            for url in entries {
                if url.pathExtension == "app" {
                    switch readApp(at: url) {
                    case .some(let app):
                        let key = app.bundleID ?? app.id
                        if app.bundleID?.hasPrefix("com.apple.") == true || app.bundleID == ownBundleID { continue }
                        if seenIDs.insert(key).inserted { result.apps.append(app) }
                    case .none:
                        result.incomplete.append(url)
                    }
                } else if depth == 0,
                          (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    // Vendor folders, e.g. /Applications/Microsoft Office/
                    visit(url, depth: 1)
                }
            }
        }

        for dir in appDirectories { visit(dir, depth: 0) }
        result.apps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return result
    }

    private static func readApp(at url: URL) -> InstalledApp? {
        // Read the plist directly: Bundle(url:) caches and could return stale data for an
        // app that was still being copied.
        let plistURL = url.appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: plistURL) as? [String: Any], !info.isEmpty else { return nil }

        let fileName = url.deletingPathExtension().lastPathComponent
        let bundleName = info["CFBundleName"] as? String
        let displayName = info["CFBundleDisplayName"] as? String
        let bundleID = info["CFBundleIdentifier"] as? String

        var candidates: [String] = []
        for c in [displayName, bundleName, fileName, bundleID].compactMap({ $0 }) where !c.isEmpty {
            if !candidates.contains(where: { $0.caseInsensitiveCompare(c) == .orderedSame }) { candidates.append(c) }
        }
        return InstalledApp(url: url, name: displayName ?? fileName, bundleID: bundleID, nameCandidates: candidates)
    }

    /// Detects an app's data folders (Application Support, home dot-folder and manual ones).
    static func dataFolders(for app: InstalledApp, customPaths: [String]) -> [DataFolder] {
        let fm = FileManager.default
        var result: [DataFolder] = []
        var seen = Set<String>()

        func add(_ path: String, _ kind: FolderKind) {
            guard seen.insert(path.lowercased()).inserted, let status = status(of: path) else { return }
            result.append(DataFolder(path: path, kind: kind, status: status))
        }

        // ~/Library/Application Support/<Nombre | BundleID>
        let supportNames = Set(app.nameCandidates.map { $0.lowercased() })
        if let entries = try? fm.contentsOfDirectory(atPath: applicationSupport.path) {
            for entry in entries.sorted() where supportNames.contains(entry.lowercased()) {
                add(applicationSupport.appendingPathComponent(entry).path, .applicationSupport)
            }
        }

        // ~/.<nombre>
        var homeNames = Set<String>()
        for c in app.nameCandidates where c != app.bundleID {
            let l = c.lowercased()
            homeNames.insert("." + l.replacingOccurrences(of: " ", with: ""))
            homeNames.insert("." + l.replacingOccurrences(of: " ", with: "-"))
        }
        if let last = app.bundleID?.split(separator: ".").last?.lowercased(),
           last.count >= 3, !genericIDParts.contains(last) {
            homeNames.insert("." + last)
        }
        homeNames.subtract(homeBlacklist)
        if let entries = try? fm.contentsOfDirectory(atPath: home.path) {
            for entry in entries.sorted() where entry.hasPrefix(".") && homeNames.contains(entry.lowercased()) {
                add(home.appendingPathComponent(entry).path, .home)
            }
        }

        for path in customPaths { add(path, .custom) }
        return result
    }

    /// Status of a path without following symlinks; nil if it does not exist.
    static func status(of path: String) -> FolderStatus? {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: path) else { return nil }
        guard attrs[.type] as? FileAttributeType == .typeSymbolicLink else { return .local }
        let target = LinkManager.resolvedTarget(ofLink: path) ?? "?"
        return fm.fileExists(atPath: target) ? .linked(target: target) : .broken(target: target)
    }

    static func size(of path: String) -> Int64 {
        let url = URL(fileURLWithPath: path)
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }
        ) else { return 0 }
        var total: Int64 = 0
        while let item = enumerator.nextObject() as? URL {
            if let v = try? item.resourceValues(forKeys: Set(keys)) {
                total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            }
        }
        return total
    }
}
