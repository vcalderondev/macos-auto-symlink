import Foundation
import Security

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

        let fileName = clean(url.deletingPathExtension().lastPathComponent)
        let bundleName = (info["CFBundleName"] as? String).map(clean)
        let displayName = (info["CFBundleDisplayName"] as? String).map(clean)
        let bundleID = info["CFBundleIdentifier"] as? String

        var candidates: [String] = []
        for c in [displayName, bundleName, fileName, bundleID].compactMap({ $0 }) where !c.isEmpty {
            if !candidates.contains(where: { $0.caseInsensitiveCompare(c) == .orderedSame }) { candidates.append(c) }
        }
        return InstalledApp(url: url, name: displayName ?? fileName, bundleID: bundleID, nameCandidates: candidates,
                            appGroups: applicationGroups(of: url))
    }

    static var caches: URL { home.appendingPathComponent("Library/Caches") }
    static var containers: URL { home.appendingPathComponent("Library/Containers") }
    static var groupContainers: URL { home.appendingPathComponent("Library/Group Containers") }

    /// Lowercased, without spaces, dashes, underscores or dots: "Riot Games" ≈ "riotgames".
    static func normalized(_ s: String) -> String {
        s.lowercased().filter { !" -_.".contains($0) }
    }

    /// Removes invisible formatting characters (e.g. U+200E LEFT-TO-RIGHT MARK, which WhatsApp puts
    /// at the start of its display name) so they don't end up in folder names or break matching.
    static func clean(_ s: String) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: s.unicodeScalars.filter { $0.properties.generalCategory != .format })
        return String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Detects an app's data folders:
    /// - `Application Support` and `Caches`: `<name|bundle ID>` and vendor folders such as
    ///   `Google/Chrome` (vendor taken from the bundle ID, e.g. `com.google.Chrome`);
    /// - the app's dot-folder in the home directory;
    /// - sandbox containers (`Containers/<bundle ID>*` and its app groups), reported as protected;
    /// - folders added manually.
    static func dataFolders(for app: InstalledApp, customPaths: [String]) -> [DataFolder] {
        let fm = FileManager.default
        var result: [DataFolder] = []
        var seen = Set<String>()

        /// `root` is the folder the path was found in; its relative path is kept for the destination.
        func add(_ path: String, _ kind: FolderKind, under root: URL) {
            guard seen.insert(path.lowercased()).inserted, var status = status(of: path) else { return }
            // Containers are never opened (that would trigger a privacy prompt on macOS 14+).
            if status.isLocal, !kind.isProtected, isAccessBlocked(path) { status = .blocked }
            result.append(DataFolder(path: path, kind: kind, status: status,
                                     relativePath: relativePath(of: path, under: root)))
        }
        func isDirectory(_ url: URL) -> Bool {
            (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        }

        let names = Set(app.nameCandidates.map(normalized))
        var vendors = Set<String>()
        if let parts = app.bundleID?.split(separator: "."), parts.count >= 3 {
            let vendor = normalized(String(parts[1]))
            if vendor.count >= 3, !genericIDParts.contains(vendor), vendor != "apple" { vendors.insert(vendor) }
        }

        // ~/Library/Application Support and ~/Library/Caches
        for (root, kind) in [(applicationSupport, FolderKind.applicationSupport), (caches, .caches)] {
            guard let entries = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            for entry in entries.sorted() {
                let url = root.appendingPathComponent(entry)
                let key = normalized(entry)
                if names.contains(key) {
                    add(url.path, kind, under: root)
                } else if vendors.contains(key), isDirectory(url),
                          let inner = try? fm.contentsOfDirectory(atPath: url.path) {
                    for sub in inner.sorted() where names.contains(normalized(sub)) {
                        add(url.appendingPathComponent(sub).path, kind, under: root)
                    }
                }
            }
        }

        // ~/.<name>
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
                add(home.appendingPathComponent(entry).path, .home, under: home)
            }
        }

        // Sandbox containers. Only names are listed: reading inside other apps' containers
        // triggers a privacy prompt on macOS 14+.
        if let bundleID = app.bundleID {
            let id = bundleID.lowercased()
            if let entries = try? fm.contentsOfDirectory(atPath: containers.path) {
                for entry in entries.sorted() where entry.lowercased() == id || entry.lowercased().hasPrefix(id + ".") {
                    add(containers.appendingPathComponent(entry).path, .container, under: containers)
                }
            }
            let groups = Set(app.appGroups.map { $0.lowercased() })
            if let entries = try? fm.contentsOfDirectory(atPath: groupContainers.path) {
                for entry in entries.sorted() {
                    let e = entry.lowercased()
                    if groups.contains(e) || e.hasPrefix("group.\(id)") {
                        add(groupContainers.appendingPathComponent(entry).path, .groupContainer, under: groupContainers)
                    }
                }
            }
        }

        for path in customPaths { add(path, .custom, under: home) }
        return result
    }

    /// `path` relative to `root`; paths outside `root` keep their full path (without the leading
    /// slash), e.g. a manual folder `/Volumes/Data/x` becomes `Volumes/Data/x`.
    static func relativePath(of path: String, under root: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let full = URL(fileURLWithPath: path).standardizedFileURL.path
        if full.hasPrefix(rootPath + "/") { return String(full.dropFirst(rootPath.count + 1)) }
        return String(full.drop(while: { $0 == "/" }))
    }

    /// True when macOS privacy protection denies reading `path` even though POSIX permissions
    /// allow it. Such denials fail with EPERM; ordinary permission problems fail with EACCES.
    static func isAccessBlocked(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return false }
        if isDir.boolValue {
            guard let dir = opendir(path) else { return errno == EPERM }
            closedir(dir)
        } else {
            let fd = open(path, O_RDONLY)
            guard fd >= 0 else { return errno == EPERM }
            close(fd)
        }
        return false
    }

    /// App groups declared in the app's code signature (`com.apple.security.application-groups`).
    static func applicationGroups(of url: URL) -> [String] {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return [] }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any],
              let entitlements = dict[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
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
