import Foundation

enum LinkError: LocalizedError {
    case alreadySymlink(String)
    case destinationUnavailable(String)
    case destinationExists(String)
    case destinationInsideSource
    case notASymlink(String)
    case targetMissing(String)

    var errorDescription: String? {
        switch self {
        case .alreadySymlink(let p): return L("error.alreadySymlink", p)
        case .destinationUnavailable(let p): return L("error.destinationUnavailable", p)
        case .destinationExists(let p): return L("error.destinationExists", p)
        case .destinationInsideSource: return L("error.destinationInsideSource")
        case .notASymlink(let p): return L("error.notASymlink", p)
        case .targetMissing(let p): return L("error.targetMissing", p)
        }
    }
}

/// Disk operations: move + link, and restore. All synchronous; call them off the main thread.
enum LinkManager {
    private static var fm: FileManager { FileManager.default }

    /// `<destination>/<App>/<Application Support|Home|Other>/<folder>`
    static func destinationURL(for folder: DataFolder, appFolderName: String, root: URL) -> URL {
        root.appendingPathComponent(appFolderName, isDirectory: true)
            .appendingPathComponent(folder.kind.subfolder, isDirectory: true)
            .appendingPathComponent(folder.name)
    }

    /// Moves the folder to the destination and leaves a symlink at the original location.
    /// If any step fails, everything is put back as it was.
    @discardableResult
    static func moveAndLink(folder: DataFolder, appFolderName: String, root: URL) throws -> URL {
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
        return dest
    }

    /// Removes the symlink and moves the data back to its original location.
    static func restore(linkPath: String) throws {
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
        // Clean up <destination>/<App>/<kind>/ and <destination>/<App>/ if they are now empty.
        var parent = target.deletingLastPathComponent()
        for _ in 0..<2 {
            guard removeIfEmpty(parent) else { break }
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
