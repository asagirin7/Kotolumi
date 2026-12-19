import AppKit
import Combine
import Sparkle

/// 更新の仕組み(Sparkle 2)。メニューの「アップデートを確認…」と、設定の「アップデート」の行の中身。
/// 更新の一覧(appcast)は Info.plist の SUFeedURL(GitHub Releases の最新のリリースに置く appcast.xml)。
/// dmg の中(読み取り専用のボリューム)から開いているときは入れ替えられないので動かさない。
/// 確かめる頻度・自動で確かめるかの値は Sparkle が自分の設定(SUEnableAutomaticChecks など)に持つので、ここは中継するだけ。
@MainActor
final class AppUpdater: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = AppUpdater()

    /// 「アップデートを確認…」を押せるか(確かめている最中は押せない)
    @Published private(set) var canCheckForUpdates = false
    /// 動いているか(設定の行を押せるか)
    @Published private(set) var isRunning = false
    /// 自動でアップデートを確認する
    @Published var automaticallyChecks = false {
        didSet {
            guard let u = controller?.updater, u.automaticallyChecksForUpdates != automaticallyChecks else { return }
            u.automaticallyChecksForUpdates = automaticallyChecks
        }
    }

    private var controller: SPUStandardUpdaterController?
    private var observation: NSKeyValueObservation?

    /// 起動し終えたときに 1 回だけ呼ぶ
    func start() {
        guard controller == nil,
              let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String, !feed.isEmpty,
              !(Bundle.main.bundleIdentifier ?? "").hasSuffix(".setuptest"),
              !Self.isOnReadOnlyVolume else { return }
        let c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        controller = c
        isRunning = true
        canCheckForUpdates = c.updater.canCheckForUpdates
        automaticallyChecks = c.updater.automaticallyChecksForUpdates
        observation = c.updater.observe(\.canCheckForUpdates, options: [.new]) { updater, _ in
            MainActor.assumeIsolated { AppUpdater.shared.canCheckForUpdates = updater.canCheckForUpdates }
        }
    }

    func checkForUpdates() { controller?.checkForUpdates(nil) }

    /// dmg の中から開いたまま(Translocation を含む)。入れ替えられないので動かさない
    private static var isOnReadOnlyVolume: Bool {
        (try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
            || Bundle.main.bundlePath.contains("/AppTranslocation/")
    }

    /// 表示用の版「0.1.0 (1)」
    static var versionText: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (\(build))"
    }
}
