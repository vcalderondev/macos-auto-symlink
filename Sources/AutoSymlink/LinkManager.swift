import Foundation

enum LinkError: LocalizedError {
    case alreadySymlink(String)
    case destinationUnavailable(String)
    case destinationExists(String)
    case destinationInsideSource
    case notASymlink(String)
    case targetMissing(String)
    case protectedFolder(String)
    case accessBlocked(String)

    var errorDescription: String? {
        switch self {
        case .alreadySymlink(let p): return L("error.alreadySymlink", p)
        case .destinationUnavailable(let p): return L("error.destinationUnavailable", p)
        case .destinationExists(let p): return L("error.destinationExists", p)
        case .destinationInsideSource: return L("error.destinationInsideSource")
        case .notASymlink(let p): return L("error.notASymlink", p)
        case .targetMissing(let p): return L("error.targetMissing", p)
        case .protectedFolder(let p): return L("error.protectedFolder", p)
        case .accessBlocked(let p): return L("error.accessBlocked", p)
        }
    }
}

/// Disk operations: move + link, and restore. All synchronous; call them off the main thread.
enum LinkManager {
    private static var fm: FileManager { FileManager.default }

    /// `<destination>/<App>/<Application Support|Caches|Home|Other>/<path relative to that root>`
    static func destinationURL(for folder: DataFolder, appFolderName: String, root: URL) -> URL {
        root.appendingPathComponent(appFolderName, isDirectory: true)
            .appendingPathComponent(folder.kind.subfolder, isDirectory: true)
            .appendingPathComponent(folder.destinationRelativePath)
    }

    /// Moves the folder to the destination and leaves a symlink at the original location.
    /// If any step fails, everything is put back as it was.
    @discardableResult
    static func moveAndLink(folder: DataFolder, appFolderName: String, root: URL) throws -> URL {
        if folder.kind.isProtected { throw LinkError.protectedFolder(folder.displayPath) }
        if AppScanner.isAccessBlocked(folder.path) { throw LinkError.accessBlocked(folder.displayPath) }
        let src = URL(fileURLWithPath: folder.path)
        let attrs = try fm.attributesOfItem(atPath: src.path)
        if attrs[.type] as? FileAttributeType == .typeSymbolicLink { throw LinkError.alreadySymlink(folder.displayPath) }

        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
            throw LinkError.destinationUnavailable(root.path)
        }
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        let srcPath = src.resolvingSymlinksInPath().standardizedFileURL.path
        if rootPath == srcPath || rootPath.hasPrefix(srcPath + "/") { throw LinkError.destinationInsideSource }

        let dest = destinationURL(for: folder, appFolderName: appFolderName, root: root)
        if (try? fm.attributesOfItem(atPath: dest.path)) != nil { throw LinkError.destinationExists(dest.path) }
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try transfer(from: src, to: dest)
        } catch {
            // Don't leave empty folders behind after a failure.
            removeEmptyParents(of: dest, upTo: root)
            throw error
        }
        return dest
    }

    /// Moves `src` to `dest` and leaves a symlink at `src`, rolling back on failure.
    private static func transfer(from src: URL, to dest: URL) throws {
        if sameVolume(src.deletingLastPathComponent(), dest.deletingLastPathComponent()) {
            try fm.moveItem(at: src, to: dest)
            do {
                try fm.createSymbolicLink(at: src, withDestinationURL: dest)
            } catch {
                try? fm.moveItem(at: dest, to: src)
                throw error
            }
        } else {
            // Across volumes: copy, set the original aside, create the link, and only then delete the original.
            do {
                try fm.copyItem(at: src, to: dest)
            } catch {
                try? fm.removeItem(at: dest)
                throw error
            }
            let backup = src.deletingLastPathComponent()
                .appendingPathComponent(".\(src.lastPathComponent).autosymlink-backup")
            try? fm.removeItem(at: backup)
            do {
                try fm.moveItem(at: src, to: backup)
            } catch {
                try? fm.removeItem(at: dest)
                throw error
            }
            do {
                try fm.createSymbolicLink(at: src, withDestinationURL: dest)
            } catch {
                try? fm.moveItem(at: backup, to: src)
                try? fm.removeItem(at: dest)
                throw error
            }
            try? fm.removeItem(at: backup)
        }
    }

    /// Removes the symlink and moves the data back to its original location.
    /// `destinationRoot` bounds the cleanup of now-empty folders in the destination.
    static func restore(linkPath: String, destinationRoot: URL? = nil) throws {
        let link = URL(fileURLWithPath: linkPath)
        let attrs = try fm.attributesOfItem(atPath: linkPath)
        guard attrs[.type] as? FileAttributeType == .typeSymbolicLink else { throw LinkError.notASymlink(linkPath) }
        guard let targetPath = resolvedTarget(ofLink: linkPath), fm.fileExists(atPath: targetPath) else {
            throw LinkError.targetMissing(resolvedTarget(ofLink: linkPath) ?? linkPath)
        }
        let target = URL(fileURLWithPath: targetPath)

        try fm.removeItem(at: link) // removes only the link
        if sameVolume(link.deletingLastPathComponent(), target.deletingLastPathComponent()) {
            do {
                try fm.moveItem(at: target, to: link)
            } catch {
                try? fm.createSymbolicLink(at: link, withDestinationURL: target)
                throw error
            }
        } else {
            do {
                try fm.copyItem(at: target, to: link)
            } catch {
                try? fm.removeItem(at: link)
                try? fm.createSymbolicLink(at: link, withDestinationURL: target)
                throw error
            }
            try? fm.removeItem(at: target)
        }
        if let destinationRoot {
            removeEmptyParents(of: target, upTo: destinationRoot)
        } else {
            // Unknown root (e.g. the destination changed since linking): only the app's own levels.
            var parent = target.deletingLastPathComponent()
            for _ in 0..<2 {
                guard removeIfEmpty(parent) else { break }
                parent = parent.deletingLastPathComponent()
            }
        }
    }

    /// Removes empty folders above `url`, walking up but never removing `root` itself.
    static func removeEmptyParents(of url: URL, upTo root: URL) {
        let rootPath = root.standardizedFileURL.path
        var parent = url.deletingLastPathComponent().standardizedFileURL
        while parent.path.hasPrefix(rootPath + "/"), removeIfEmpty(parent) {
            parent = parent.deletingLastPathComponent()
        }
    }

    static func resolvedTarget(ofLink path: String) -> String? {
        guard let raw = try? fm.destinationOfSymbolicLink(atPath: path) else { return nil }
        if raw.hasPrefix("/") { return raw }
        return URL(fileURLWithPath: path).deletingLastPathComponent()
            .appendingPathComponent(raw).standardizedFileURL.path
    }

    static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        guard let va = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier,
              let vb = try? b.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier
        else { return false }
        return va.isEqual(vb)
    }

    @discardableResult
    private static func removeIfEmpty(_ dir: URL) -> Bool {
        guard let items = try? fm.contentsOfDirectory(atPath: dir.path) else { return false }
        if items.allSatisfy({ $0 == ".DS_Store" }) {
            return (try? fm.removeItem(at: dir)) != nil
        }
        return false
    }
}
