import AppKit

@main
@MainActor
class Receiver: NSObject, NSApplicationDelegate {
    static func main() {
        let delegate = Receiver()
        let app = NSApplication.shared
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func record(_ files: [String]) {
        let url = Bundle.main.bundleURL.appendingPathExtension("log")
        let history = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try! (history + files.joined(separator: "|") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        record(["ready"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { NSApp.terminate(nil) }
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        record(urls.map(\.lastPathComponent))
    }
}
