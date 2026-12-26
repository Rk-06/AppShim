import AppKit

@main
@MainActor
final class Forwarder: NSObject, NSApplicationDelegate {
    static func main() {
        let delegate = Forwarder()
        let app = NSApplication.shared
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private var queue = [[URL]]()
    private var processing = false

    func application(_ sender: NSApplication, open urls: [URL]) {
        enqueue(urls)
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        enqueue([])
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        enqueue([])
        return false
    }

    private func enqueue(_ files: [URL]) {
        queue.append(files)
        guard !processing else { return }
        processing = true
        Task {
            while !queue.isEmpty {
                let batch = queue.removeFirst()
                do {
                    let launcher = try Launcher(Bundle.main.bundleURL)
                    let target: URL
                    do {
                        target = try launcher.target()
                        try validate(target)
                    } catch {
                        NSApp.activate(ignoringOtherApps: true)
                        guard let replacement = chooseApp(prompt: "起動先を再設定") else { continue }
                        try launcher.update(replacement)
                        try await launch(replacement, files: batch)
                        continue
                    }
                    try await launch(target, files: batch)
                } catch {
                    NSApp.activate(ignoringOtherApps: true)
                    NSAlert(error: error).runModal()
                }
            }
            NSApp.terminate(nil)
        }
    }
}
