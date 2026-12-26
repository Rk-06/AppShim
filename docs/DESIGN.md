# App Launcher 設計

## 構成

SwiftUI の NavigationSplitView に一覧と詳細を配置し、NSOpenPanel でアプリや書類を選ぶ。管理アプリに署名済みの小さな AppKit 実行ファイルを同梱する。ビルドは swiftc と codesign を使い、外部依存を持たない。

生成先の初期値は ~/Applications/App Launcher/。移動先は UserDefaults の LauncherDirectory に保存する。表示名をファイル名に使い、UUID から一意のバンドルIDを作る。各 .app は Info.plist、実行ファイル、アイコンを持つ。LSUIElement で Dock への常駐を抑え、CFBundleDocumentTypes で書類の受け取りを宣言する。作業用ディレクトリで組み立て、署名成功後に移動して Launch Services に登録する。

## 永続化と起動

生成された .app の独自 Info.plist キーから一覧を復元する。初期パスを同梱し、変更時は Application Support 配下にIDごとのパスを原子的に保存する。別の場所に同じIDのアプリがあっても検索で補完しない。起動前にアプリの実行可能性と再帰を検査する。

Finder → ランチャーの NSApplicationDelegate → NSWorkspace.open の順で書類URLをまとめて渡す。単独起動では openApplication を使う。allowsRunningApplicationSubstitution を false にし、結果の bundleURL も照合する。イベント処理が終わると終了する。リンク切れ時はアプリ選択後に保存して再試行する。

## 関連付けと検証

UTType(filenameExtension:) でファイルタイプを解決し、NSWorkspace.setDefaultApplication で登録する。成功時は現在のハンドラを再取得する。OSの関連付けを表示の基準にする。

テスト用に同一IDで別パスの受信アプリを2つ用意し、先に片方を起動してから生成ランチャー経由で他方への到達を記録する。ユーザーの既定設定を変更せずに試験する。
