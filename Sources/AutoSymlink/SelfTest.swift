import Foundation

/// Exercises move/link/restore on temporary folders. Developer tool, not localized.
/// Run: AutoSymlink.app/Contents/MacOS/AutoSymlink --self-test [destination-folder]
enum SelfTest {
    static func run() -> Bool {
        let fm = FileManager.default
        let args = CommandLine.arguments
        let base = fm.temporaryDirectory.appendingPathComponent("autosymlink-selftest-\(UUID().uuidString)")
        let destRoot: URL
        if let i = args.firstIndex(of: "--self-test"), i + 1 < args.count {
            destRoot = URL(fileURLWithPath: args[i + 1]).appendingPathComponent("autosymlink-selftest-\(UUID().uuidString)")
        } else {
            destRoot = base.appendingPathComponent("dest")
        }
        defer {
            try? fm.removeItem(at: base)
            try? fm.removeItem(at: destRoot)
        }

        func check(_ cond: Bool, _ msg: String) -> Bool {
            print(cond ? "  ✔ \(msg)" : "  ✘ \(msg)")
            return cond
        }

        do {
            let src = base.appendingPathComponent("Application Support/SampleApp")
            try fm.createDirectory(at: src.appendingPathComponent("sub"), withIntermediateDirectories: true)
            try "hello".write(to: src.appendingPathComponent("sub/data.txt"), atomically: true, encoding: .utf8)
            try fm.createDirectory(at: destRoot, withIntermediateDirectories: true)
            let sameVol = LinkManager.sameVolume(src.deletingLastPathComponent(), destRoot)
            print("Source: \(src.path)\nDestination: \(destRoot.path) (same volume: \(sameVol))")

            let folder = DataFolder(path: src.path, kind: .applicationSupport, status: .local)
            let dest = try LinkManager.moveAndLink(folder: folder, appFolderName: "SampleApp", root: destRoot)

            var ok = true
            ok = check(AppScanner.status(of: src.path) == .linked(target: dest.path), "original location is a symlink to the destination") && ok
            ok = check((try? String(contentsOf: src.appendingPathComponent("sub/data.txt"), encoding: .utf8)) == "hello",
                       "data is readable through the link") && ok
            ok = check(dest.path.hasSuffix("SampleApp/Application Support/SampleApp"), "layout is <destination>/<App>/Application Support/<folder>") && ok

            do {
                try LinkManager.moveAndLink(folder: folder, appFolderName: "SampleApp", root: destRoot)
                ok = check(false, "refuses to link twice") && ok
            } catch {
                ok = check(true, "refuses to link twice") && ok
            }

            let container = base.appendingPathComponent("Containers/com.example.Sandboxed")
            try fm.createDirectory(at: container, withIntermediateDirectories: true)
            do {
                try LinkManager.moveAndLink(folder: DataFolder(path: container.path, kind: .container, status: .local),
                                            appFolderName: "Sandboxed", root: destRoot)
                ok = check(false, "refuses to move sandbox containers") && ok
            } catch {
                ok = check(AppScanner.status(of: container.path) == .local, "refuses to move sandbox containers") && ok
            }

            if !sameVol {
                // A copy that fails halfway must leave the original untouched and no empty folders behind.
                let bad = base.appendingPathComponent("Application Support/BrokenApp")
                try fm.createDirectory(at: bad, withIntermediateDirectories: true)
                let unreadable = bad.appendingPathComponent("secret.db")
                try "x".write(to: unreadable, atomically: true, encoding: .utf8)
                chmod(unreadable.path, 0)
                defer { chmod(unreadable.path, 0o644) }
                do {
                    try LinkManager.moveAndLink(folder: DataFolder(path: bad.path, kind: .applicationSupport, status: .local),
                                                appFolderName: "BrokenApp", root: destRoot)
                    ok = check(false, "failed copy rolls back cleanly") && ok
                } catch {
                    ok = check(AppScanner.status(of: bad.path) == .local
                               && fm.fileExists(atPath: unreadable.path)
                               && !fm.fileExists(atPath: destRoot.appendingPathComponent("BrokenApp").path),
                               "failed copy rolls back cleanly") && ok
                }
            }

            // Same folder name at two depths (Riot Client vs Riot Games/Riot Client) must not collide.
            let support = base.appendingPathComponent("Application Support")
            let top = support.appendingPathComponent("Riot Client")
            let nested = support.appendingPathComponent("Riot Games/Riot Client")
            for dir in [top, nested] {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                try dir.path.write(to: dir.appendingPathComponent("origin.txt"), atomically: true, encoding: .utf8)
            }
            let folders = [top, nested].map {
                DataFolder(path: $0.path, kind: .applicationSupport, status: .local,
                           relativePath: AppScanner.relativePath(of: $0.path, under: support))
            }
            let topDest = try LinkManager.moveAndLink(folder: folders[0], appFolderName: "Riot Client", root: destRoot)
            let nestedDest = try LinkManager.moveAndLink(folder: folders[1], appFolderName: "Riot Client", root: destRoot)
            ok = check(nestedDest.path.hasSuffix("Riot Client/Application Support/Riot Games/Riot Client")
                       && topDest != nestedDest
                       && (try? String(contentsOf: nested.appendingPathComponent("origin.txt"), encoding: .utf8)) == nested.path,
                       "nested folders with the same name don't collide") && ok
            for dir in [top, nested] { try LinkManager.restore(linkPath: dir.path, destinationRoot: destRoot) }
            ok = check(!fm.fileExists(atPath: destRoot.appendingPathComponent("Riot Client").path)
                       && fm.fileExists(atPath: destRoot.path),
                       "restore cleans nested folders but keeps the destination root") && ok

            try LinkManager.restore(linkPath: src.path, destinationRoot: destRoot)
            ok = check(AppScanner.status(of: src.path) == .local, "restore leaves a real folder") && ok
            ok = check((try? String(contentsOf: src.appendingPathComponent("sub/data.txt"), encoding: .utf8)) == "hello",
                       "data comes back intact") && ok
            ok = check(!fm.fileExists(atPath: destRoot.appendingPathComponent("SampleApp").path), "empty destination folders are cleaned up") && ok

            print(ok ? "OK" : "FAILED")
            return ok
        } catch {
            print("Error: \(error.localizedDescription)")
            return false
        }
    }

    /// Lists detected apps and their data folders without changing anything.
    static func printScan() {
        let scan = AppScanner.scanApplications()
        for app in scan.apps {
            let folders = AppScanner.dataFolders(for: app, customPaths: [])
            guard !folders.isEmpty else { continue }
            print(app.name)
            for f in folders {
                var line = "   [\(f.kind.label)] \(f.displayPath)  \(f.status)"
                if f.isMovable {
                    line += "  → <destination>/\(app.folderName)/\(f.kind.subfolder)/\(f.destinationRelativePath)"
                }
                print(line)
            }
        }
        let empty = scan.apps.filter { AppScanner.dataFolders(for: $0, customPaths: []).isEmpty }.count
        print("\n\(scan.apps.count) apps, \(empty) without detected folders")
    }
}
