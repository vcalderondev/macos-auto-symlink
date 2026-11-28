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

            try LinkManager.restore(linkPath: src.path)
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
            for f in folders { print("   [\(f.kind.label)] \(f.displayPath)  \(f.status)") }
        }
        let empty = scan.apps.filter { AppScanner.dataFolders(for: $0, customPaths: []).isEmpty }.count
        print("\n\(scan.apps.count) apps, \(empty) without detected folders")
    }
}
