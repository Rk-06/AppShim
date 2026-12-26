import AppKit

@main
@MainActor
struct Integration {
    static func main() async throws {
        let build = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("build")
        let folder = build.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let id = "local.test.Receiver." + UUID().uuidString
        func makeReceiver(_ name: String) throws -> URL {
            let app = folder.appendingPathComponent(name + ".app")
            let contents = app.appendingPathComponent("Contents")
            try fm.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
            try fm.copyItem(at: build.appendingPathComponent("Receiver"), to: contents.appendingPathComponent("MacOS/Receiver"))
            let info: [String: Any] = [
                "CFBundleExecutable": "Receiver", "CFBundleName": name, "CFBundleIdentifier": id,
                "CFBundlePackageType": "APPL", "LSUIElement": true,
                "CFBundleDocumentTypes": [["CFBundleTypeRole": "Editor", "LSItemContentTypes": ["public.data"], "LSHandlerRank": "None"]]
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: contents.appendingPathComponent("Info.plist"))
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            process.arguments = ["-s", "-", "--force", app.path]
            try process.run()
            process.waitUntilExit()
            precondition(process.terminationStatus == 0)
            return app
        }

        let first = try makeReceiver("First")
        let second = try makeReceiver("Second")
        defer { NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() } }
        precondition(Launcher.suggestedName(for: URL(fileURLWithPath: "/Applications/KiCad.app")) == "KiCad Shim")
        let helper = build.appendingPathComponent("AppShim.app/Contents/Resources/Forwarder")
        var launcher = try Launcher.create(name: "日本語 Test", target: second, helper: helper, in: folder)
        defer { try? fm.removeItem(at: launcher.preference) }
        precondition((try? Launcher.list(in: folder).first?.id) == launcher.id)
        precondition((try? validate(launcher.url)) == nil)
        for invalid in ["", ".hidden", "../escape", "日本語 Test"] {
            if (try? Launcher.create(name: invalid, target: second, helper: helper, in: folder)) != nil {
                throw Problem("Invalid name accepted")
            }
        }
        let docs = ["試験 1.md", "file2.md"].map { folder.appendingPathComponent($0) }
        for doc in docs { try Data().write(to: doc) }
        func waitFor(_ app: URL, _ token: String) async throws {
            for _ in 0..<100 {
                let log = (try? String(contentsOf: app.appendingPathExtension("log"), encoding: .utf8)) ?? ""
                if log.contains(token) { print(app.lastPathComponent, token); return }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            throw Problem("Timed out: " + app.path + " " + token)
        }
        let defaults = UserDefaults(suiteName: id)!
        defer { defaults.removePersistentDomain(forName: id) }
        let destination = build.appendingPathComponent(UUID().uuidString + " 日本語/AppShim", isDirectory: true)
        defer { try? fm.removeItem(at: destination.deletingLastPathComponent()) }
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let conflict = destination.appendingPathComponent(launcher.url.lastPathComponent)
        try Data().write(to: conflict)
        do {
            try Launcher.relocate(from: folder, to: destination, defaults: defaults)
            preconditionFailure("Conflict accepted")
        } catch is Problem {}
        precondition(fm.fileExists(atPath: launcher.url.path))
        try fm.removeItem(at: conflict)
        try Launcher.relocate(from: folder, to: destination, defaults: defaults)
        let saved = UserDefaults(suiteName: id)!.url(forKey: folderKey)!
        precondition(canonical(saved) == canonical(destination))
        precondition(!fm.fileExists(atPath: launcher.url.path))
        let moved = try Launcher.list(in: saved)
        precondition(moved.count == 1 && moved[0].id == launcher.id)
        launcher = moved[0]
        precondition(fm.fileExists(atPath: docs[0].path))
        let finalFolder = folder.appendingPathComponent("別の場所/AppShim", isDirectory: true)
        try Launcher.relocate(from: destination, to: finalFolder, defaults: defaults)
        precondition(!fm.fileExists(atPath: destination.path))
        let hidden = finalFolder.appendingPathComponent(".keep")
        try Data().write(to: hidden)
        try Launcher.relocate(from: finalFolder, to: destination, defaults: defaults)
        precondition(fm.fileExists(atPath: hidden.path))
        print("Empty folder cleanup PASS")
        print("Folder migration PASS")
        func waitForExit() async throws {
            for _ in 0..<100 {
                if NSRunningApplication.runningApplications(withBundleIdentifier: launcher.id).isEmpty { return }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            throw Problem("Shim did not exit")
        }
        try await launch(first, files: [])
        try await waitFor(first, "ready")
        try await launcher.open(files: [])
        try await waitFor(second, "ready")
        try await waitForExit()
        try await launcher.open(files: docs)
        try await waitFor(second, "試験 1.md")
        try await waitFor(second, "file2.md")
        try await waitForExit()
        let log = try String(contentsOf: first.appendingPathExtension("log"), encoding: .utf8)
        precondition(log == "ready\n")
        try launcher.update(first)
        let restored = try Launcher(launcher.url).target()
        precondition(canonical(restored) == canonical(first))
        try await launcher.open(files: [docs[1]])
        try await waitFor(first, "file2.md")
        print("PASS")
    }
}
