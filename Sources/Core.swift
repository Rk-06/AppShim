import AppKit
import Darwin
import UniformTypeIdentifiers

let fm = FileManager.default
// Keep the existing settings domain and document handler IDs across the rename.
let managerID = "local.user.AppLauncher"
let launcherPrefix = managerID + ".target."
let defaultFolder = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/AppShim")
let folderKey = "LauncherDirectory"
var launcherFolder: URL {
    UserDefaults.standard.url(forKey: folderKey) ?? defaultFolder
}

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func canonical(_ url: URL) -> String {
    url.standardizedFileURL.resolvingSymlinksInPath().path
}

func validate(_ url: URL) throws {
    guard url.pathExtension.lowercased() == "app", let bundle = Bundle(url: url),
          let executable = bundle.executableURL, fm.isExecutableFile(atPath: executable.path) else {
        throw Problem("開くアプリが見つかりません。\n\(url.path)")
    }
    let id = bundle.bundleIdentifier ?? ""
    guard id != managerID, !id.hasPrefix(launcherPrefix) else {
        throw Problem("転送先には通常のアプリケーションを選んでください。")
    }
}

@MainActor
func chooseApp(prompt: String) -> URL? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.applicationBundle]
    panel.directoryURL = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
    panel.prompt = prompt
    return panel.runModal() == .OK ? panel.url : nil
}

struct Launcher: Identifiable {
    let id: String
    let url: URL
    let original: String
    var name: String { url.deletingPathExtension().lastPathComponent }
    static func suggestedName(for app: URL) -> String {
        app.deletingPathExtension().lastPathComponent + " Shim"
    }

    var preference: URL {
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let previous = support.appendingPathComponent("App Launcher/\(id).txt")
        if fm.fileExists(atPath: previous.path) { return previous }
        return support.appendingPathComponent("AppShim/\(id).txt")
    }

    init(_ url: URL) throws {
        let data = try Data(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] ?? [:]
        guard let identifier = info["CFBundleIdentifier"] as? String, identifier.hasPrefix(launcherPrefix),
              UUID(uuidString: String(identifier.dropFirst(launcherPrefix.count))) != nil,
              let path = info["LauncherTarget"] as? String, path.hasPrefix("/") else {
            throw Problem("ランチャーの設定を読み込めません。")
        }
        id = identifier
        original = path
        self.url = url
    }

    func target() throws -> URL {
        guard fm.fileExists(atPath: preference.path) else { return URL(fileURLWithPath: original) }
        let path = try String(contentsOf: preference, encoding: .utf8)
        guard path.hasPrefix("/") else { throw Problem("起動先を選び直してください。") }
        return URL(fileURLWithPath: path)
    }

    func update(_ target: URL) throws {
        try validate(target)
        try fm.createDirectory(at: preference.deletingLastPathComponent(), withIntermediateDirectories: true)
        try target.path.write(to: preference, atomically: true, encoding: .utf8)
    }

    @MainActor
    func open(files: [URL]) async throws {
        try await openApplication(at: url, files: files)
    }

    static func list(in folder: URL = launcherFolder) throws -> [Launcher] {
        if canonical(folder) == canonical(defaultFolder), !fm.fileExists(atPath: folder.path) { return [] }
        return try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter { $0.pathExtension == "app" }
            .compactMap { try? Launcher($0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func relocate(from source: URL, to destination: URL, defaults: UserDefaults = .standard) throws {
        let oldPath = canonical(source)
        let newPath = canonical(destination)
        guard newPath != oldPath else { return }
        guard !newPath.hasPrefix(oldPath + "/") else {
            throw Problem("現在の保存先の外にあるフォルダを選んでください。")
        }
        let launchers = try list(in: source)
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        guard fm.isWritableFile(atPath: destination.path) else {
            throw Problem("選択したフォルダに書き込めません。")
        }
        let existing = try list(in: destination)
        for item in launchers {
            let next = destination.appendingPathComponent(item.url.lastPathComponent)
            if fm.fileExists(atPath: next.path) || existing.contains(where: { $0.id == item.id }) {
                throw Problem("移動先に「\(item.name)」と同名または同じIDのアプリがあります。")
            }
        }
        var moved: [(old: URL, new: URL)] = []
        do {
            for item in launchers {
                let next = destination.appendingPathComponent(item.url.lastPathComponent)
                try fm.moveItem(at: item.url, to: next)
                moved.append((item.url, next))
            }
        } catch {
            var remaining = [String]()
            for pair in moved.reversed() {
                do { try fm.moveItem(at: pair.new, to: pair.old) }
                catch { remaining.append(pair.new.path) }
            }
            if !remaining.isEmpty {
                throw Problem("次のアプリは移動先に残っています。\n" + remaining.joined(separator: "\n"))
            }
            throw error
        }
        defaults.set(destination, forKey: folderKey)
        for pair in moved { LSRegisterURL(pair.new as CFURL, true) }
        // rmdir only removes an empty directory, even if a file arrives during migration.
        if ["AppShim", "App Launcher"].contains(source.lastPathComponent) {
            _ = source.withUnsafeFileSystemRepresentation { path in
                guard let path else { return Int32(-1) }
                return rmdir(path)
            }
        }
    }

    static func create(name: String, target: URL, helper: URL, in folder: URL = launcherFolder) throws -> Launcher {
        try validate(target)
        if canonical(folder) != canonical(defaultFolder), !fm.fileExists(atPath: folder.path) {
            throw Problem("保存先が見つかりません。フォルダの接続を確認してください。")
        }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !title.hasPrefix("."), !title.contains("/"), !title.contains(":"),
              title.rangeOfCharacter(from: .controlCharacters) == nil, title.utf8.count <= 200 else {
            throw Problem("名前を入力してください。先頭のピリオド、/、:、制御文字は使えません。")
        }
        let destination = folder.appendingPathComponent(title + ".app")
        guard !fm.fileExists(atPath: destination.path) else { throw Problem("同じ名前のアプリがあります。別の名前を選んでください。") }
        let uuid = UUID().uuidString.lowercased()
        let stage = folder.appendingPathComponent("." + uuid + ".app")
        let contents = stage.appendingPathComponent("Contents")
        try fm.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        try fm.copyItem(at: helper, to: contents.appendingPathComponent("MacOS/Forwarder"))
        let icon = helper.deletingLastPathComponent().appendingPathComponent("AppShim.icns")
        try fm.createDirectory(at: contents.appendingPathComponent("Resources"), withIntermediateDirectories: true)
        try fm.copyItem(at: icon, to: contents.appendingPathComponent("Resources/AppShim.icns"))
        let info: [String: Any] = [
            "CFBundleIdentifier": launcherPrefix + uuid, "CFBundleName": title,
            "CFBundleIconFile": "AppShim.icns",
            "CFBundleExecutable": "Forwarder", "CFBundlePackageType": "APPL",
            "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0",
            "LSMinimumSystemVersion": "13.0", "LSUIElement": true, "LauncherTarget": target.path,
            "CFBundleDocumentTypes": [["CFBundleTypeName": "Documents", "CFBundleTypeRole": "Editor",
                                       "LSHandlerRank": "Alternate", "LSItemContentTypes": ["public.item", "public.data"]]]
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", stage.path]
        try sign.run()
        sign.waitUntilExit()
        guard sign.terminationStatus == 0 else { throw Problem("ランチャーに署名できませんでした。") }
        try fm.moveItem(at: stage, to: destination)
        LSRegisterURL(destination as CFURL, true)
        return try Launcher(destination)
    }
}

@MainActor
func launch(_ target: URL, files: [URL]) async throws {
    try validate(target)
    try await openApplication(at: target, files: files)
}

@MainActor
private func openApplication(at target: URL, files: [URL]) async throws {
    let config = NSWorkspace.OpenConfiguration()
    config.allowsRunningApplicationSubstitution = false
    let running: NSRunningApplication
    if files.isEmpty {
        running = try await NSWorkspace.shared.openApplication(at: target, configuration: config)
    } else {
        running = try await NSWorkspace.shared.open(files, withApplicationAt: target, configuration: config)
    }
    guard let actual = running.bundleURL, canonical(actual) == canonical(target) else {
        throw Problem("指定した場所と異なるアプリが応答しました。起動先を確認してください。")
    }
}
