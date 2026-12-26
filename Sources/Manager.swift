import SwiftUI
import UniformTypeIdentifiers

@main
struct Manager: App {
    var body: some Scene {
        Window("App Launcher", id: "main") {
            LibraryView()
                .frame(minWidth: 760, minHeight: 510)
        }
        .defaultSize(width: 880, height: 580)
    }
}

struct AppIcon: View {
    let url: URL
    let size: CGFloat
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable().frame(width: size, height: size)
    }
}

struct LibraryView: View {
    @State private var folder = launcherFolder
    @State private var pendingDeletion: Launcher?
    @State private var items: [Launcher] = []
    @State private var selection: String?
    @State private var candidate: URL?
    @State private var title = ""
    @State private var failure: String?
    @Environment(\.scenePhase) private var phase

    func reload() {
        do {
            items = try Launcher.list(in: folder)
            if !items.contains(where: { $0.id == selection }) { selection = items.first?.id }
        } catch {
            items = []
            failure = error.localizedDescription
        }
    }

    func changeFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = folder.deletingLastPathComponent()
        panel.message = "選択した場所に「App Launcher」フォルダを作成します。"
        panel.prompt = "保存先を選択"
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        let destination = parent.appendingPathComponent("App Launcher", isDirectory: true)
        guard canonical(destination) != canonical(folder) else { return }
        let alert = NSAlert()
        alert.messageText = "ランチャーの保存先を変更しますか？"
        let available = fm.fileExists(atPath: folder.path)
        alert.informativeText = available
            ? "登録済みのランチャーを次の場所に移動します。\n\(destination.path)\n\n移動元の「App Launcher」フォルダは空になったら削除します。"
            : "現在の保存先が見つからないため、移動せずに次の場所を使用します。\n\(destination.path)"
        alert.addButton(withTitle: "変更")
        alert.addButton(withTitle: "キャンセル")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            if available {
                try Launcher.relocate(from: folder, to: destination)
            } else {
                try fm.createDirectory(at: destination, withIntermediateDirectories: true)
                _ = try Launcher.list(in: destination)
                UserDefaults.standard.set(destination, forKey: folderKey)
            }
            folder = destination
            reload()
        } catch {
            reload()
            failure = error.localizedDescription
        }
    }

    func add() {
        guard let url = chooseApp(prompt: "起動先を選択") else { return }
        do {
            try validate(url)
            title = url.deletingPathExtension().lastPathComponent + " Launcher"
            candidate = url
        } catch { failure = error.localizedDescription }
    }

    var body: some View {
        NavigationSplitView {
            List(items, selection: $selection) { item in
                HStack(spacing: 9) {
                    if let target = try? item.target() {
                        AppIcon(url: target, size: 28)
                    }
                    Text(item.name).lineLimit(1)
                }.padding(.vertical, 3).tag(item.id)
                .contextMenu {
                    Button(role: .destructive) { pendingDeletion = item } label: {
                        Label("ランチャーを削除…", systemImage: "trash")
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 185, ideal: 230, max: 340)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Button(action: add) {
                        Label("ランチャーを追加", systemImage: "plus").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                    Divider()
                    Button(action: changeFolder) {
                        Label("保存先を変更…", systemImage: "folder").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered)
                    Text((folder.path as NSString).abbreviatingWithTildeInPath)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        .truncationMode(.middle).help(folder.path).textSelection(.enabled)
                }
                .controlSize(.large).frame(maxWidth: .infinity, alignment: .leading)
                .padding().background(.bar)
            }
        } detail: {
            if let item = items.first(where: { $0.id == selection }) {
                Detail(item: item, reload: reload, deleteLauncher: { pendingDeletion = item }).id(item.id)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "square.stack.3d.up.fill").font(.system(size: 54)).foregroundStyle(.tint)
                    Text("最初のランチャーを作成").font(.title2.bold())
                    Text("Finder から書類を開くときに使いたいアプリを選んでください。")
                        .foregroundStyle(.secondary)
                    Button("アプリを選択…", action: add).buttonStyle(.borderedProminent).controlSize(.large)
                }.padding()
            }
        }
        .onAppear { reload() }
        .onChange(of: phase) { if phase == .active { reload() } }
        .sheet(isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } })) {
            if let url = candidate {
                VStack(alignment: .leading, spacing: 16) {
                    Text("新規ランチャー").font(.title2.bold())
                    HStack {
                        AppIcon(url: url, size: 40)
                        Text(url.path).lineLimit(3).truncationMode(.middle)
                    }
                    TextField("ランチャー名", text: $title)
                    HStack {
                        Spacer()
                        Button("キャンセル") { candidate = nil }.keyboardShortcut(.cancelAction)
                        Button("作成") {
                            do {
                                guard let helper = Bundle.main.url(forResource: "Forwarder", withExtension: nil)
                                    else { throw Problem("転送プログラムがありません。再ビルドしてください。") }
                                let item = try Launcher.create(name: title, target: url, helper: helper, in: folder)
                                candidate = nil
                                reload()
                                selection = item.id
                            } catch {
                                NSAlert(error: error).runModal()
                            }
                        }.keyboardShortcut(.defaultAction)
                    }
                }.padding(24).frame(width: 440)
            }
        }
        .alert("「\(pendingDeletion?.name ?? "")」をゴミ箱に移しますか？", isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }), presenting: pendingDeletion) { item in
            Button("ゴミ箱に移す", role: .destructive) {
                do {
                    try fm.trashItem(at: item.url, resultingItemURL: nil)
                    reload()
                } catch { failure = error.localizedDescription }
            }
            Button("キャンセル", role: .cancel) {}
        } message: { _ in Text("既定に設定した書類がある場合は、先に別のアプリに切り替えてください。") }
        .alert("操作できませんでした", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("閉じる") { failure = nil }
        } message: { Text(failure ?? "") }
    }
}

struct Detail: View {
    let item: Launcher
    let reload: () -> Void
    @State private var ext = ""
    let deleteLauncher: () -> Void
    @State private var message: String?
    @State private var busy = false
    @State private var revision = 0
    @Environment(\.scenePhase) private var phase

    var contentType: UTType? {
        let value = ext.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let suffix = value.hasPrefix(".") ? String(value.dropFirst()) : value
        guard !suffix.isEmpty, suffix.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !suffix.contains("."), !suffix.contains("/") else { return nil }
        return UTType(filenameExtension: suffix)
    }

    func openFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { run(panel.urls) }
    }

    func run(_ files: [URL]) {
        Task {
            do {
                try await item.open(files: files)
            } catch { message = error.localizedDescription }
        }
    }

    func setDefault(_ type: UTType) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await NSWorkspace.shared.setDefaultApplication(at: item.url, toOpen: type)
                revision += 1
                if NSWorkspace.shared.urlForApplication(toOpen: type).map(canonical) != canonical(item.url) {
                    message = "変更を確認できませんでした。Finder の「情報を見る」から「このアプリケーションで開く」を選び、「すべてを変更」を押してください。"
                }
            } catch { message = error.localizedDescription }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                let target = try? item.target()
                let available = target.flatMap { try? validate($0) } != nil
                HStack(spacing: 14) {
                    if let url = target { AppIcon(url: url, size: 62) }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.name).font(.title.bold()).textSelection(.enabled)
                        Text(item.id).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Spacer()
                }
                HStack {
                    Button { run([]) } label: { Label("起動", systemImage: "play.fill") }
                        .buttonStyle(.borderedProminent)
                    Button("ファイルを開く…", action: openFiles)
                    Spacer()
                    Button("Finder で表示") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                }
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("起動先").font(.headline)
                            Spacer()
                            Button("変更…") {
                                guard let url = chooseApp(prompt: "起動先を変更") else { return }
                                do {
                                    try item.update(url)
                                    revision += 1
                                    reload()
                                } catch { message = error.localizedDescription }
                            }
                        }
                        if let url = target {
                            Text(url.path).textSelection(.enabled)
                            if let version = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                                Text("バージョン " + version).foregroundStyle(.secondary)
                            }
                        }
                        if !available {
                            Label("起動先を選び直してください", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                    }.padding(10)
                }
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Finder の既定アプリ").font(.headline)
                        HStack {
                            TextField("拡張子（例：md）", text: $ext)
                            Button("既定に設定") { if let type = contentType { setDefault(type) } }
                                .disabled(contentType == nil || busy || !available)
                        }
                        if let type = contentType {
                            let current = NSWorkspace.shared.urlForApplication(toOpen: type)
                            Text("ファイルタイプ　" + type.identifier).textSelection(.enabled)
                            Text("現在の既定　" + (current?.path ?? "未設定")).textSelection(.enabled)
                        }
                        Text("同じファイルタイプに属する他の拡張子にも適用されます。")
                            .font(.callout).foregroundStyle(.secondary)
                    }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Spacer()
                    Button(role: .destructive, action: deleteLauncher) {
                        Label("ランチャーを削除…", systemImage: "trash")
                    }.buttonStyle(.borderless)
                }
            }.padding(28).id(revision)
        }
        .onChange(of: phase) { if phase == .active { revision += 1 } }
        .alert("操作を確認してください", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("閉じる") { message = nil }
        } message: { Text(message ?? "") }
    }
}
