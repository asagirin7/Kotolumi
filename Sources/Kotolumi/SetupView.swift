import AppKit
import Combine
import CoreGraphics
import SwiftUI
import TranslateCore

// 初回のセットアップ。専用の窓(大きさは固定)で、左に手順の列、右に中身を出す。
// 中身の高さはどの手順でも同じにして、進めても窓や下のボタンが動かないようにする。

enum SetupStep: Int, CaseIterable, Identifiable {
    case welcome, access, screen, ai, language, shortcut, tryIt, done

    var id: Int { rawValue }

    /// 左の列の名前
    var railTitle: String {
        switch self {
        case .welcome: return L("ようこそ")
        case .access: return L("文字を読む許可")
        case .screen: return L("画像の翻訳")
        case .ai: return L("翻訳に使う AI")
        case .language: return L("言語")
        case .shortcut: return L("ショートカット")
        case .tryIt: return L("試してみる")
        case .done: return L("完了")
        }
    }

    var title: String {
        switch self {
        case .welcome: return L("Kotolumi へようこそ")
        case .access: return L("選んだ文字を読む許可")
        case .screen: return L("画像を訳すための許可")
        case .ai: return L("翻訳に使う AI")
        case .language: return L("訳す先の言語")
        case .shortcut: return L("呼び出し方")
        case .tryIt: return L("試してみましょう")
        case .done: return L("準備ができました")
        }
    }

    var subtitle: String {
        switch self {
        case .welcome: return L("選んで、押すだけ。どのアプリの文字も、その場で訳します。")
        case .access: return AccessStyle.current.subtitle
        case .screen: return L("画面の一部を切り抜いて訳すときだけ使います")
        case .ai: return L("この Mac に入っている AI を自動で探しました")
        case .language: return L("原文の言語は自動で見分けます")
        case .shortcut: return L("どのアプリからでも、この操作で訳せます")
        case .tryIt: return L("下の文を選んで、ショートカットを押してください")
        case .done: return L("設定はあとからいつでも変えられます")
        }
    }

    /// 飛ばしてもよい手順
    var skippable: Bool { self == .access || self == .screen }
}

/// 文字を読む許可の出し方。macOS の版で変わる(分けるのは許可の 1 画面だけ)
enum AccessStyle: Equatable {
    /// 27.3 以上: 問い合わせは出ず、「システムとアプリの保護の上書き」に＋で足す
    case override
    /// 27.3 未満: 問い合わせが出て、一覧のスイッチをオンにする。listName は一覧の名前
    case toggle(listName: String, promptTitle: String)

    static func forOS(_ v: OperatingSystemVersion) -> AccessStyle {
        if v.majorVersion > 27 || (v.majorVersion == 27 && v.minorVersion >= 3) { return .override }
        if v.majorVersion == 27 {
            // 文言は macOS 27.3 の universalAccessAuthWarn.app の表(window.title.accessibility・message.title.formatter.accessibility)
            return .toggle(listName: L("デバイスの制御とデータへのアクセス"),
                           promptTitle: L("“Kotolumi”から、このMacの制御とデータへのアクセス権を求められています。"))
        }
        return .toggle(listName: L("アクセシビリティ"),
                       promptTitle: L("“Kotolumi”から、アクセシビリティ機能を使用してこのコンピュータを制御するアクセスが要求されました。"))
    }

    static var current: AccessStyle { forOS(ProcessInfo.processInfo.operatingSystemVersion) }

    var hints: [AccessHint] { self == .override ? [.open, .add, .override, .confirm] : [.prompt, .toggle] }

    /// システム設定の一覧の名前
    var listName: String {
        switch self {
        case .override: return L("システムとアプリの保護の上書き")
        case .toggle(let name, _): return name
        }
    }

    var subtitle: String {
        switch self {
        case .override: return L("システム設定の一覧に Kotolumi を足します")
        case .toggle: return L("macOS の確認が出たら、一覧で Kotolumi をオンにします")
        }
    }
}

/// 許可の手順の中の小さな手順(図を 1 枚ずつ見せる)
enum AccessHint: Int, CaseIterable, Identifiable {
    // 27.3 以上
    case open, add, override, confirm
    // 27.3 未満
    case prompt, toggle
    var id: Int { rawValue }

    var chip: String {
        switch self {
        case .open: return L("開く")
        case .add: return L("＋で追加")
        case .override: return L("上書きを選ぶ")
        case .confirm: return L("OK を押す")
        case .prompt: return L("開く")
        case .toggle: return L("スイッチをオン")
        }
    }

    func caption(_ style: AccessStyle) -> String {
        switch self {
        case .open:
            return L("「システム設定を開く」を押すと、この画面が開きます。開かないときは、システム設定 › プライバシーとセキュリティ › システムとアプリの保護の上書き。")
        case .add:
            return L("一覧の下の「＋」を押し、「最近の要求」にある Kotolumi を選びます。")
        case .override:
            return L("「システム保護を上書き」を押します。「アプリを選択」では、選んだアプリの中でしか訳せません。")
        case .confirm:
            return L("5 つの「OK」を押すと、左下の「システムとアプリの保護の上書きを許可」が押せるようになります。押したら Mac のパスワード(または Touch ID)で終わりです。")
        case .prompt:
            return L("この確認が出たら、左の「システム設定を開く」を押します。出ないときは、下の「システム設定を開く」から。")
        case .toggle:
            return L("システム設定 › プライバシーとセキュリティ › \(style.listName) の一覧で、Kotolumi のスイッチをオンにします。")
        }
    }
}

struct ProviderStatus: Equatable {
    var found: Bool
    var path: String?
}

enum TryState: Equatable {
    case waiting
    /// 訳している途中(届いたところまで)
    case running(String)
    case success(String)
    case noSelection
    case cannotRead
    case aiFailed(String)
}

@MainActor
final class SetupFlow: ObservableObject {
    @Published var step: SetupStep = .welcome
    @Published var hint: AccessHint
    @Published var accessGranted = false
    @Published var screenGranted = false
    /// 画面収録の許可を一度求めた(許可しても開き直すまで分からないことがあるので、求めたら次へ進めてよい)
    @Published var screenRequested = false
    @Published var screenHint: ScreenHint = .ask
    /// 許可を外されたので戻した手順(戻した画面に一言出す)
    @Published var revoked: SetupStep?
    @Published var skipped: Set<SetupStep> = []
    @Published var claude = ProviderStatus(found: false)
    @Published var codex = ProviderStatus(found: false)
    @Published var tryState: TryState = .waiting
    @Published var launchAtLogin = false
    /// 許可が外れたときは、許可の手順だけを出す
    @Published var regrantOnly = false
    /// ここまで進んだ(左の列で戻れるのはここまで)
    @Published var furthest: SetupStep = .welcome
    /// 見本の描画では、システムの状態を読まない
    var preview = false
    let accessStyle: AccessStyle

    weak var model: AppModel?
    weak var settings: AppSettings?
    /// 窓を閉じる(終えたとき・あとで)。AppDelegate が入れる
    var close: (() -> Void)?
    /// 「使いはじめる」で終えた
    private(set) var finished = false
    /// 試す画面の見本の文(ここで選んでいる所を訳す)
    weak var sampleTextView: NSTextView?

    private var timer: Timer?
    private var activeObserver: NSObjectProtocol?
    private var prompted = false
    private var advanceWork: DispatchWorkItem?
    private var tryID: UUID?
    private var trySink: AnyCancellable?

    init(style: AccessStyle = .current) {
        accessStyle = style
        hint = style.hints[0]
    }

    var steps: [SetupStep] { regrantOnly ? [.access] : SetupStep.allCases }

    func state(of s: SetupStep) -> RailState {
        if s == step { return .current }
        if skipped.contains(s) { return .skipped }
        return s.rawValue < step.rawValue ? .done : .upcoming
    }

    enum RailState { case done, current, upcoming, skipped }

    // MARK: 見張り

    /// 窓を出したら呼ぶ。許可を 1 秒ごとと、アプリが前に出たときに見る
    func start() {
        guard !preview else { return }
        guard timer == nil else { refresh(); return }
        launchAtLogin = LoginItem.status == .enabled
        refresh()
        detectProviders()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
                self?.detectProviders()
            }
        }
        if !regrantOnly { settings?.setupStep = step.rawValue }
        entered(step)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let o = activeObserver { NotificationCenter.default.removeObserver(o) }
        activeObserver = nil
        advanceWork?.cancel()
        trySink = nil
    }

    func refresh() {
        guard !preview else { return }
        let ax = SelectionReader.isTrusted
        if ax != accessGranted {
            accessGranted = ax
            model?.accessibilityTrusted = ax
            if ax {
                // 許可の画面で許可されたら、少し「許可されました」を見せてから自動で進む
                if step == .access { scheduleAdvance(from: .access) }
            } else {
                // 許可を外されたら、先へ進めずに許可の画面へ戻す(飛ばした人はそのまま)
                advanceWork?.cancel()
                if !skipped.contains(.access), step.rawValue > SetupStep.access.rawValue { revoked = .access; go(.access) }
            }
        }
        let sc = Self.screenCaptureAllowed()
        if sc != screenGranted {
            screenGranted = sc
            if sc {
                if step == .screen { scheduleAdvance(from: .screen) }
            } else {
                advanceWork?.cancel()
                if screenRequested, !skipped.contains(.screen), step.rawValue > SetupStep.screen.rawValue { revoked = .screen; go(.screen) }
            }
        }
    }

    /// 画面収録が許されているか。CGPreflightScreenCaptureAccess は許可しても開き直すまで false のままのことがあるので、
    /// ほかのアプリの窓の名前が読めるか(画面収録の許可が無いと読めない)でも見る
    static func screenCaptureAllowed() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != me,
                  let owner = w[kCGWindowOwnerName as String] as? String,
                  owner != "Window Server", owner != "Dock", owner != "コントロールセンター", owner != "Control Center",
                  (w[kCGWindowLayer as String] as? Int) == 0 else { continue }
            if let name = w[kCGWindowName as String] as? String, !name.isEmpty { return true }
        }
        return false
    }

    /// 開き直した後(画面収録の「終了して再度開く」など)は、前に出ていた手順から続ける
    func resume(at s: SetupStep) {
        step = s
        furthest = s
        if s == .screen { screenRequested = true; screenHint = .relaunch }
    }

    private func scheduleAdvance(from s: SetupStep) {
        advanceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.step == s else { return }
                // 待つ間に外されていたら進まない
                if s == .access, !self.accessGranted { return }
                if s == .screen, !self.screenGranted { return }
                if self.regrantOnly { self.close?() } else { self.next() }
            }
        }
        advanceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    /// claude・codex が入っているか(ファイルを見るだけ)
    func detectProviders() {
        guard !preview else { return }
        let c = ClaudeCLITranslator.locateExecutable(override: settings?.claudePath)
        let x = CodexCLITranslator.locateExecutable(override: settings?.codexPath)
        claude = ProviderStatus(found: c != nil, path: c.map { Self.abbreviate($0.path) })
        codex = ProviderStatus(found: x != nil, path: x.map { Self.abbreviate($0.path) })
        // 選んでいるモデルが呼べず、ほかに呼べるものがあればそちらにする
        if let model, let settings, !model.isAvailable(settings.model),
           let alt = model.pickerModels.first(where: { $0.provider != .local && model.isAvailable($0) }) {
            settings.modelID = alt.id
        }
    }

    private static func abbreviate(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    // MARK: 進む・戻る

    func go(_ s: SetupStep) {
        advanceWork?.cancel()
        step = s
        if !regrantOnly, !preview { settings?.setupStep = s.rawValue }
        if s.rawValue > furthest.rawValue { furthest = s }
        entered(s)
    }

    private func entered(_ s: SetupStep) {
        guard !preview else { return }
        switch s {
        case .access:
            // 問い合わせを 1 回だけ呼ぶ。27.3 未満は確認が出て、27.3 以上は「最近の要求」に Kotolumi が載る
            if !accessGranted, !prompted {
                prompted = true
                SelectionReader.requestTrust()
            }
        case .ai:
            detectProviders()
        default:
            break
        }
    }

    private func following(_ s: SetupStep) -> SetupStep? {
        var n = SetupStep(rawValue: s.rawValue + 1)
        // 許可済みなら許可の画面は飛ばす(どの OS でも)
        if n == .access, accessGranted { n = .screen }
        return n
    }

    func next() {
        revoked = nil
        skipped.remove(step)
        if let n = following(step) { go(n) }
    }

    func back() {
        var p = SetupStep(rawValue: step.rawValue - 1)
        if p == .access, accessGranted { p = .welcome }
        if let p { go(p) }
    }

    /// 「あとで」: 飛ばした印を付けて次へ
    func skip() {
        skipped.insert(step)
        if let n = following(step) { go(n) }
    }

    func canJump(to s: SetupStep) -> Bool { !regrantOnly && s.rawValue <= furthest.rawValue && s != step }

    // MARK: 許可

    func openAccessSettings() {
        guard !preview else { return }
        if !prompted {
            prompted = true
            SelectionReader.requestTrust()
        }
        SelectionReader.openAccessibilitySettings()
        // 開いたら、図を次の手順に送る
        let hints = accessStyle.hints
        if hint == hints[0], hints.count > 1 { hint = hints[1] }
    }

    func requestScreen() {
        guard !preview else { return }
        if screenRequested {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        screenRequested = true
        if CGRequestScreenCaptureAccess() { screenGranted = true }
        screenHint = .toggle
    }

    // MARK: 試す

    /// 見本の文で選んでいる所(無ければ全部)
    func sampleSelection() -> String {
        guard let tv = sampleTextView else { return "" }
        let r = tv.selectedRange()
        let all = tv.string as NSString
        guard r.length > 0, r.location + r.length <= all.length else { return "" }
        return all.substring(with: r)
    }

    func tryTranslate(_ raw: String?) {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { tryState = .noSelection; return }
        guard let model, let id = model.translate(text) else { return }
        watchTry(id)
    }

    /// 画像で試す: 撮った画像を訳して、結果を同じ枠に出す
    func tryTranslateImage(_ file: URL) {
        guard let model, let id = model.translateImage(at: file) else {
            tryState = .aiFailed(L("撮った画像を読めませんでした"))
            return
        }
        watchTry(id)
    }

    /// 画像で試すボタン: 範囲選びを始める(窓は隠さないので、見本の文を囲める)
    func startImageTry() {
        guard !preview else { return }
        model?.requestImageCapture?()
    }

    private func watchTry(_ id: UUID) {
        guard let model else { return }
        // 試しの訳は、感謝と Star の案内の回数に数えない
        model.excludeFromUsageCount(id)
        tryID = id
        tryState = .running("")
        trySink = model.$entries.combineLatest(model.$states)
            .receive(on: RunLoop.main)
            .sink { [weak self] entries, states in
                MainActor.assumeIsolated { self?.updateTry(entries, states) }
            }
    }

    private func updateTry(_ entries: [HistoryEntry], _ states: [UUID: [TranslationMode: ModeState]]) {
        guard let id = tryID, let e = entries.first(where: { $0.id == id }) else { return }
        let out = e.output(.literal) ?? ""
        switch states[id]?[.literal]?.phase {
        case .failed(let why)?:
            tryState = .aiFailed(why)
            trySink = nil
        case .done?:
            tryState = .success(out)
            trySink = nil
        case nil:
            // 前に訳した文なら、その訳がそのまま出る
            if !out.isEmpty { tryState = .success(out); trySink = nil }
        default:
            tryState = .running(out)
        }
    }

    // MARK: 終える

    func finish() {
        guard !preview else { return }
        finished = true
        settings?.setupDone = true
        settings?.setupStep = nil
        if launchAtLogin, LoginItem.status != .enabled { _ = LoginItem.set(true) }
        close?()
    }
}

// MARK: - 窓の中身

struct SetupView: View {
    @EnvironmentObject var flow: SetupFlow
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var model: AppModel
    static let size = CGSize(width: 840, height: 600)
    /// 許可だけをやり直すときは左の列を出さない
    static let regrantSize = CGSize(width: 640, height: 600)

    var body: some View {
        HStack(spacing: 0) {
            if !flow.regrantOnly {
                SetupRail()
                    .frame(width: 214)
                Rectangle().fill(Theme.stroke).frame(width: 1)
            }
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.bottom, 22)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                footer
                    .padding(.top, 18)
            }
            .padding(.horizontal, 34)
            .padding(.top, 52)
            .padding(.bottom, 26)
            .background(Theme.window)
        }
        .frame(width: flow.regrantOnly ? Self.regrantSize.width : Self.size.width, height: Self.size.height)
        // ショートカットの記録中に、ほかの場所を押したら記録をやめる(押せる部品はそれぞれが受けるので、ここには来ない)
        .contentShape(Rectangle())
        .onTapGesture {
            if model.recordingShortcut { model.recordingShortcut = false }
        }
        .floatLayer()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(flow.regrantOnly ? L("文字を読む許可が外れています") : flow.step.title)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.text)
            Text(flow.regrantOnly ? L("macOS のアップデートや入れ直しで外れることがあります。もう一度だけ許可してください")
                 : flow.revoked == flow.step ? L("許可が外されたので、この手順に戻りました。もう一度許可してください")
                 : flow.step == .access ? flow.accessStyle.subtitle : flow.step.subtitle)
                .font(.system(size: 13.5))
                .foregroundStyle(flow.revoked == flow.step && !flow.regrantOnly ? Theme.danger : Theme.subtext)
        }
    }

    @ViewBuilder private var content: some View {
        switch flow.step {
        case .welcome: WelcomeStep()
        case .access: AccessStep()
        case .screen: ScreenStep()
        case .ai: AIStep()
        case .language: LanguageStep()
        case .shortcut: ShortcutStep()
        case .tryIt: TryStep()
        case .done: DoneStep()
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if flow.regrantOnly {
                SetupButton(title: L("あとで"), kind: .plain) { flow.close?() }
            } else if flow.step != .welcome {
                SetupButton(title: L("戻る"), kind: .secondary, symbol: "chevron.left") { flow.back() }
            }
            Spacer(minLength: 0)
            if !flow.regrantOnly && flow.step.skippable && !(flow.step == .access && flow.accessGranted) && !(flow.step == .screen && flow.screenGranted) {
                SetupButton(title: flow.step == .screen ? L("使わない・あとで") : L("あとで"), kind: .plain) { flow.skip() }
            }
            SetupButton(title: primaryTitle, kind: .primary, enabled: primaryEnabled) { primary() }
        }
        .frame(height: 40)
    }

    private var primaryTitle: String {
        if flow.regrantOnly { return flow.accessGranted ? L("閉じる") : L("許可を待っています") }
        switch flow.step {
        case .welcome: return L("はじめる")
        case .done: return L("使いはじめる")
        case .tryIt: if case .success = flow.tryState { return L("次へ") } else { return L("飛ばして次へ") }
        default: return L("次へ")
        }
    }

    private var primaryEnabled: Bool {
        switch flow.step {
        case .access: return flow.accessGranted
        case .screen: return flow.screenGranted || flow.screenRequested
        default: return true
        }
    }

    private func primary() {
        if flow.regrantOnly { flow.close?(); return }
        switch flow.step {
        case .done: flow.finish()
        default: flow.next()
        }
    }
}

// MARK: - 左の列

private struct SetupRail: View {
    @EnvironmentObject var flow: SetupFlow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                AppIconMark(size: 26)
                Text("セットアップ")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.text)
            }
            .padding(.bottom, 22)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(flow.steps) { s in
                    if flow.canJump(to: s) {
                        Button { flow.go(s) } label: { RailRow(step: s, state: flow.state(of: s)) }
                            .buttonStyle(.plain)
                            .pointerStyle(.link)
                    } else {
                        RailRow(step: s, state: flow.state(of: s))
                    }
                }
            }
            Spacer(minLength: 0)
            Text("あとで 設定 › 一般 から\nやり直せます")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.faint)
                .lineSpacing(2)
        }
        .padding(.horizontal, 18)
        .padding(.top, 56)
        .padding(.bottom, 26)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.sidebar)
    }
}

private struct RailRow: View {
    let step: SetupStep
    let state: SetupFlow.RailState

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                switch state {
                case .done:
                    Circle().fill(Theme.accent)
                    Image(systemName: "checkmark").font(.system(size: 9.5, weight: .heavy)).foregroundStyle(Theme.onAccent)
                case .current:
                    Circle().strokeBorder(Theme.accent, lineWidth: 2)
                    Circle().fill(Theme.accent).frame(width: 8, height: 8)
                case .upcoming:
                    Circle().strokeBorder(Theme.faint.opacity(0.7), lineWidth: 1.5)
                case .skipped:
                    Circle().strokeBorder(Theme.faint.opacity(0.7), lineWidth: 1.5)
                    Rectangle().fill(Theme.faint).frame(width: 7, height: 1.5)
                }
            }
            .frame(width: 19, height: 19)
            Text(step.railTitle)
                .font(.system(size: 13.5, weight: state == .current ? .bold : .medium))
                .foregroundStyle(state == .upcoming ? Theme.faint : Theme.text)
            Spacer(minLength: 0)
            if state == .skipped {
                Text("あとで").font(.system(size: 11)).foregroundStyle(Theme.faint)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(state == .current ? Theme.rowFill(selected: true, hover: false) : .clear))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - 部品

extension Theme {
    /// 差し色の上に乗せる文字(ダークの差し色は明るいので暗い文字にする)
    static let onAccent = dyn(light: .white, dark: rgb(0.149, 0.110, 0.212))
}

struct SetupButton: View {
    enum Kind { case primary, secondary, plain }
    let title: String
    var kind: Kind = .secondary
    var symbol: String?
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) }
                Text(title).font(.system(size: 14, weight: kind == .primary ? .semibold : .medium))
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, kind == .plain ? 10 : 18)
            .frame(height: 38)
            .background(background)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointerStyle(enabled ? .link : nil)
        .disabled(!enabled)
    }

    private var foreground: Color {
        switch kind {
        case .primary: return enabled ? Theme.onAccent : Theme.faint
        case .secondary: return Theme.text
        case .plain: return Theme.subtext
        }
    }

    @ViewBuilder private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        switch kind {
        case .primary:
            shape.fill(enabled ? Theme.accent : Theme.chip.opacity(0.7))
        case .secondary:
            shape.fill(Theme.card).overlay(shape.strokeBorder(Theme.controlStroke, lineWidth: 1))
        case .plain:
            Color.clear
        }
    }
}

/// アプリのアイコンの代わり(紫の角丸に白い吹き出し)
struct AppIconMark: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(LinearGradient(colors: [Color(nsColor: Theme.rgb(0.55, 0.34, 0.90)), Color(nsColor: Theme.rgb(0.36, 0.18, 0.66))],
                                     startPoint: .top, endPoint: .bottom))
            AppGlyph(size: size * 0.62).foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

/// 中身の箱(手順ごとの図や選択肢を入れる)
private struct Panel<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
    }
}

/// 状態の行(待っている・できた)
private struct StatusStrip<Trailing: View>: View {
    let done: Bool
    let text: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            if done {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(Theme.success)
            } else {
                ProgressView().controlSize(.small).frame(width: 17, height: 17)
            }
            Text(text)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(done ? Theme.success : Theme.text)
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(done ? Theme.success.opacity(0.10) : Theme.rowFill(selected: true, hover: false)))
    }
}

// MARK: - ようこそ

private struct WelcomeStep: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            // 使い方を 3 コマで
            HStack(spacing: 0) {
                frame(n: 1, title: L("文字を選ぶ")) {
                    VStack(alignment: .leading, spacing: 5) {
                        bar(0.9)
                        HStack(spacing: 0) {
                            bar(0.22)
                            Text(SetupSample.snippet(SetupSample.sourceCode(target: settings.targetCode)))
                                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                                .padding(.horizontal, 3).background(Theme.accent.opacity(0.28)).padding(.horizontal, 3)
                            bar(0.25)
                        }
                        bar(0.7)
                    }
                }
                arrow
                frame(n: 2, title: L("ショートカットを押す")) {
                    KeyCaps(combo: settings.hotKey).scaleEffect(0.95)
                }
                arrow
                frame(n: 3, title: L("その場で訳が出る")) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(SetupSample.short(settings.targetCode, period: false))
                            .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.text)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        bar(0.85)
                        bar(0.55)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.window))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.accent.opacity(0.6), lineWidth: 1.2))
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("これから 2〜3 分で、次のことを決めます")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.subtext)
                todo("lock.open", L("文字を読む許可"), L("選んだ文字を読むのに必要です"))
                todo("viewfinder", L("画像の翻訳"), L("使わないなら飛ばせます"))
                todo("sparkles", L("翻訳に使う AI"), L("入っている AI を自動で探します"))
                todo("keyboard", L("言語とショートカット"), L("最後に、実際に 1 回訳して確かめます"))
            }
        }
    }

    private func frame<C: View>(n: Int, title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 12) {
            c()
                .frame(width: 150, height: 74)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
            HStack(spacing: 6) {
                Text("\(n)").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.onAccent)
                    .frame(width: 18, height: 18).background(Circle().fill(Theme.accent))
                Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.text)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var arrow: some View {
        Image(systemName: "arrow.right").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.faint)
            .padding(.bottom, 30)
    }

    private func bar(_ w: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 2).fill(Theme.faint.opacity(0.45)).frame(width: 120 * w, height: 5)
    }

    private func todo(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.rowFill(selected: true, hover: false)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text)
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.subtext)
            }
        }
    }
}

// MARK: - 文字を読む許可

private struct AccessStep: View {
    @EnvironmentObject var flow: SetupFlow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 小さな手順の札(押すとその図を出す)
            // 細い窓(許可だけ)で入りきらないときは、札の間の矢印を外して詰める
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(flow.accessStyle.hints.enumerated()), id: \.element) { i, h in
                        if i > 0 { ChipArrow() }
                        hintChip(h, number: i + 1)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 6) {
                    ForEach(Array(flow.accessStyle.hints.enumerated()), id: \.element) { i, h in
                        hintChip(h, number: i + 1)
                    }
                    Spacer(minLength: 0)
                }
            }
            // 図(高さは固定)
            ZStack {
                if flow.accessGranted {
                    switch flow.accessStyle {
                    case .override: SketchGranted()
                    case .toggle(let name, _): SketchToggleList(listName: name, granted: true)
                    }
                } else {
                    switch flow.hint {
                    case .open: SketchOpen()
                    case .add: SketchAdd()
                    case .override: SketchOverride()
                    case .confirm: SketchConfirm()
                    case .prompt:
                        if case .toggle(let name, let title) = flow.accessStyle {
                            SketchPrompt(title: title, windowTitle: name, badge: "accessibility")
                        }
                    case .toggle: SketchToggleList(listName: flow.accessStyle.listName, granted: false)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 182)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(SketchColor.backdrop))
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
            .modifier(SketchPager(index: hints.firstIndex(of: flow.hint) ?? 0, count: hints.count, enabled: !flow.accessGranted) { flow.hint = hints[$0] })

            Text(flow.accessGranted ? grantedCaption : flow.hint.caption(flow.accessStyle))
                .font(.system(size: 13))
                .foregroundStyle(Theme.text)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 38, alignment: .topLeading)

            StatusStrip(done: flow.accessGranted,
                        text: flow.accessGranted ? L("許可されました。次へ進めます") : L("許可を待っています(許可されたら自動で進みます)")) {
                if !flow.accessGranted {
                    SetupButton(title: L("システム設定を開く"), kind: .secondary, symbol: "arrow.up.forward.app") { flow.openAccessSettings() }
                }
            }
            Text("macOS の確認画面は強い言い方ですが、Kotolumi が読むのはショートカットを押したときに選んでいる文字だけで、訳すときだけ AI に送ります。")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.faint)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hints: [AccessHint] { flow.accessStyle.hints }

    private var grantedCaption: String {
        flow.accessStyle == .override
            ? L("一覧に Kotolumi が「このMac全体とすべてのアプリを制御します」で並べば完了です。")
            : L("一覧の Kotolumi のスイッチがオンになっていれば完了です。")
    }

    private func hintChip(_ h: AccessHint, number: Int) -> some View {
        let current = !flow.accessGranted && flow.hint == h
        let passed = flow.accessGranted || h.rawValue < flow.hint.rawValue
        return Button { flow.hint = h } label: {
            HStack(spacing: 6) {
                ZStack {
                    Circle().fill(current ? Theme.accent : (passed ? Theme.accent.opacity(0.22) : Theme.chip))
                    if passed && !current {
                        Image(systemName: "checkmark").font(.system(size: 8.5, weight: .heavy)).foregroundStyle(Theme.accent)
                    } else {
                        Text("\(number)").font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(current ? Theme.onAccent : Theme.subtext)
                    }
                }
                .frame(width: 18, height: 18)
                Text(h.chip).font(.system(size: 12.5, weight: current ? .bold : .medium))
                    .foregroundStyle(current ? Theme.text : Theme.subtext)
            }
            .padding(.leading, 6).padding(.trailing, 11)
            .frame(height: 30)
            .background(Capsule().fill(current ? Theme.rowFill(selected: true, hover: false) : .clear))
            .overlay(Capsule().strokeBorder(current ? Theme.accent.opacity(0.5) : Theme.stroke, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .fixedSize()
    }
}

// MARK: - システム設定の略図(macOS の灰色の見た目で描き、押す場所だけ紫の輪で示す)

enum SketchColor {
    static let backdrop = Theme.dyn(light: Theme.rgb(0.90, 0.89, 0.92), dark: Theme.rgb(0.07, 0.06, 0.08))
    static let window = Theme.dyn(light: Theme.rgb(0.975, 0.975, 0.98), dark: Theme.rgb(0.17, 0.17, 0.18))
    static let sidebar = Theme.dyn(light: Theme.rgb(0.93, 0.93, 0.94), dark: Theme.rgb(0.13, 0.13, 0.14))
    static let row = Theme.dyn(light: .white, dark: Theme.rgb(0.21, 0.21, 0.22))
    static let line = Theme.dyn(light: NSColor.black.withAlphaComponent(0.10), dark: NSColor.white.withAlphaComponent(0.10))
    static let text = Theme.dyn(light: NSColor.black.withAlphaComponent(0.85), dark: NSColor.white.withAlphaComponent(0.88))
    static let sub = Theme.dyn(light: NSColor.black.withAlphaComponent(0.50), dark: NSColor.white.withAlphaComponent(0.50))
    static let blue = Theme.dyn(light: Theme.rgb(0.0, 0.48, 1.0), dark: Theme.rgb(0.04, 0.52, 1.0))
    static let red = Color(nsColor: Theme.rgb(0.93, 0.27, 0.25))
}

/// 押す場所の印(紫の輪と番号)
private struct Ring: ViewModifier {
    var radius: CGFloat = 8
    func body(content: Content) -> some View {
        content
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2.5).padding(-4))
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "cursorarrow")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Theme.text)
                    .shadow(color: .black.opacity(0.25), radius: 1)
                    .offset(x: 12, y: 14)
            }
    }
}

private extension View {
    func ring(_ radius: CGFloat = 8) -> some View { modifier(Ring(radius: radius)) }
}

/// システム設定の窓の略図
private struct SketchSettingsWindow<Content: View>: View {
    var selected = L("プライバシーとセキュリティ")
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    ForEach([Color.red, .yellow, .green], id: \.self) { c in Circle().fill(c.opacity(0.85)).frame(width: 8, height: 8) }
                }
                .padding(.bottom, 8)
                ForEach([L("一般"), L("外観"), L("プライバシーとセキュリティ"), L("デスクトップとDock")], id: \.self) { item in
                    Text(item)
                        .font(.system(size: 10, weight: item == selected ? .semibold : .regular))
                        .foregroundStyle(item == selected ? Color.white : SketchColor.text)
                        .fixedSize()
                        .padding(.horizontal, 7).frame(height: 20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 5).fill(item == selected ? SketchColor.blue : .clear))
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(width: 162)
            .background(SketchColor.sidebar)
            content
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 540, height: 172)
        .background(SketchColor.window)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(SketchColor.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }
}

/// 一覧の 1 行(アプリの名前と赤い「!」の説明)
private struct SketchAppRow: View {
    let name: String
    var mark: AnyView = AnyView(RoundedRectangle(cornerRadius: 5).fill(SketchColor.sub.opacity(0.35)))
    var detail = L("このMac全体とすべてのアプリを制御します")

    var body: some View {
        HStack(spacing: 8) {
            mark.frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(SketchColor.text)
                HStack(spacing: 3) {
                    Image(systemName: "exclamationmark.circle.fill").font(.system(size: 8.5)).foregroundStyle(SketchColor.red)
                    Text(detail).font(.system(size: 9)).foregroundStyle(SketchColor.sub)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "info.circle").font(.system(size: 11)).foregroundStyle(SketchColor.sub)
        }
        .padding(.horizontal, 8).frame(height: 32)
    }
}

private struct SketchPaneTitle: View {
    var title = L("システムとアプリの保護の上書き")
    var detail = L("Macとアプリを完全に制御できるアプリの一覧")
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 12.5, weight: .bold)).foregroundStyle(SketchColor.text)
            // 言語によっては長いので、略図の幅に収まるよう縮める(はみ出して切れないように)
            Text(detail)
                .font(.system(size: 8.5)).foregroundStyle(SketchColor.sub)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}

private struct SketchList<Footer: View>: View {
    var rows: [String]
    @ViewBuilder var footer: Footer
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                SketchAppRow(name: r)
                if i < rows.count - 1 { Rectangle().fill(SketchColor.line).frame(height: 1).padding(.leading, 36) }
            }
            Rectangle().fill(SketchColor.line).frame(height: 1)
            HStack(spacing: 0) { footer; Spacer(minLength: 0) }
                .frame(height: 22)
        }
        .background(RoundedRectangle(cornerRadius: 7).fill(SketchColor.row))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(SketchColor.line, lineWidth: 1))
    }
}

private struct PlusMinus: View {
    var ringPlus = false
    var body: some View {
        HStack(spacing: 0) {
            Group {
                if ringPlus {
                    Text("＋").font(.system(size: 11, weight: .medium)).foregroundStyle(SketchColor.text).frame(width: 22).ring(5)
                } else {
                    Text("＋").font(.system(size: 11, weight: .medium)).foregroundStyle(SketchColor.text).frame(width: 22)
                }
            }
            Rectangle().fill(SketchColor.line).frame(width: 1, height: 12)
            Text("－").font(.system(size: 11, weight: .medium)).foregroundStyle(SketchColor.text).frame(width: 22)
        }
        .padding(.leading, 4)
    }
}

private struct SketchOpen: View {
    var body: some View {
        SketchSettingsWindow {
            VStack(alignment: .leading, spacing: 10) {
                SketchPaneTitle().ring(6)
                SketchList(rows: ["Raycast", L("ターミナル")]) { PlusMinus() }
            }
        }
    }
}

private struct SketchAdd: View {
    var body: some View {
        SketchSettingsWindow {
            VStack(alignment: .leading, spacing: 10) {
                SketchPaneTitle()
                SketchList(rows: ["Raycast"]) { PlusMinus(ringPlus: true) }
            }
        }
        // 「＋」から出るメニュー(＋の右下に開く)
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 2) {
                Text("最近の要求").font(.system(size: 9, weight: .semibold)).foregroundStyle(SketchColor.sub).padding(.horizontal, 8).padding(.top, 4)
                HStack(spacing: 6) {
                    AppIconMark(size: 15)
                    Text("Kotolumi").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6).frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(SketchColor.blue))
                .ring(6)
                Rectangle().fill(SketchColor.line).frame(height: 1).padding(.vertical, 2)
                Text("アプリを選択…").font(.system(size: 10.5)).foregroundStyle(SketchColor.text).padding(.horizontal, 8).padding(.bottom, 4)
            }
            .padding(4)
            .frame(width: 150)
            .background(RoundedRectangle(cornerRadius: 8).fill(SketchColor.row).shadow(color: .black.opacity(0.25), radius: 8, y: 3))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(SketchColor.line, lineWidth: 1))
            .offset(x: 206, y: 100)
        }
    }
}

/// 確認の窓の略図
private struct SketchDialog<Content: View>: View {
    var width: CGFloat = 330
    var spacing: CGFloat = 9
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: spacing) { content }
            .padding(padding)
            .frame(width: width)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(SketchColor.window))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(SketchColor.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
    }
}

private struct SketchOverride: View {
    // 文言とボタンの並びは macOS 27.3 の実物(本人のスクショ)に合わせる
    var body: some View {
        SketchDialog(width: 420) {
            AppIconMark(size: 28)
            Text("“Kotolumi”が制御できるアプリを選択").font(.system(size: 11.5, weight: .bold)).foregroundStyle(SketchColor.text)
            Text("このアプリにシステム保護を上書きすることを許可すると、このMacではデータのプライバシーとセキュリティを保護できなくなります。")
                .font(.system(size: 8.5)).foregroundStyle(SketchColor.sub).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("代わりにこのアプリが制御できるアプリを個別に指定することもできます。")
                .font(.system(size: 8.5)).foregroundStyle(SketchColor.sub).multilineTextAlignment(.center)
            Rectangle().fill(SketchColor.line).frame(height: 1).padding(.horizontal, -16)
            HStack(spacing: 8) {
                dialogButton(L("システム保護を上書き")).ring(9)
                Spacer(minLength: 0)
                dialogButton(L("キャンセル"))
                dialogButton(L("アプリを選択"), primary: true)
            }
        }
    }
}

/// 確認の窓のボタン(灰色 / 青)
private func dialogButton(_ title: String, primary: Bool = false, dim: Bool = false) -> some View {
    Text(title).font(.system(size: 9.5, weight: .medium))
        .foregroundStyle(primary ? Color.white : (dim ? SketchColor.sub.opacity(0.6) : SketchColor.text))
        .padding(.horizontal, 10).frame(height: 21)
        .background(RoundedRectangle(cornerRadius: 7).fill(primary ? SketchColor.blue : SketchColor.sub.opacity(0.14)))
        .fixedSize()
}

private struct SketchConfirm: View {
    // 「OK」を全部押すと左下のボタンが押せるようになる(macOS 27.3 の実物に合わせる)
    private let items: [(String, String)] = [
        (L("すべてのデータの読み取り、変更、削除、および書き出し"), "photo"),
        (L("非表示の写真と最近削除した写真を表示"), "lock.fill"),
        (L("履歴を確認し、あなた本人としてウェブサイトで閲覧"), "lock.fill"),
        (L("このMac、アプリ、および設定を制御"), "lock.fill"),
        (L("すべての読み取りと監視"), "lock.fill"),
    ]
    var body: some View {
        SketchDialog(width: 340, spacing: 6, padding: 11) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.octagon.fill").font(.system(size: 18)).foregroundStyle(SketchColor.red)
                VStack(alignment: .leading, spacing: 1) {
                    Text("このMacでは、“Kotolumi”からデータを保護できなくなります。").font(.system(size: 9.5, weight: .bold)).foregroundStyle(SketchColor.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("続けるには、このアプリで実行できるようになる操作を確認してください。").font(.system(size: 7.5)).foregroundStyle(SketchColor.sub)
                }
            }
            VStack(spacing: 3) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 6) {
                        Image(systemName: item.1).font(.system(size: 8)).foregroundStyle(SketchColor.sub)
                        Text(item.0).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(SketchColor.text).lineLimit(1)
                        Spacer(minLength: 4)
                        Text("OK").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(SketchColor.red)
                            .frame(width: 34, height: 15).background(RoundedRectangle(cornerRadius: 5).fill(SketchColor.sub.opacity(0.14)))
                    }
                    .padding(.horizontal, 7).frame(height: 17)
                    .background(RoundedRectangle(cornerRadius: 5).fill(SketchColor.sub.opacity(0.07)))
                }
            }
            .ring(8)
            HStack {
                dialogButton(L("システムとアプリの保護の上書きを許可"), dim: true)
                Spacer(minLength: 0)
                dialogButton(L("キャンセル"))
            }
        }
    }
}

private struct SketchGranted: View {
    var body: some View {
        SketchSettingsWindow {
            VStack(alignment: .leading, spacing: 10) {
                SketchPaneTitle()
                VStack(spacing: 0) {
                    SketchAppRow(name: "Kotolumi", mark: AnyView(AppIconMark(size: 20)))
                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.success.opacity(0.14)))
                        .overlay(alignment: .trailing) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(Theme.success).padding(.trailing, 30)
                        }
                    Rectangle().fill(SketchColor.line).frame(height: 1).padding(.leading, 36)
                    SketchAppRow(name: "Raycast")
                    Rectangle().fill(SketchColor.line).frame(height: 1)
                    HStack(spacing: 0) { PlusMinus(); Spacer(minLength: 0) }.frame(height: 22)
                }
                .background(RoundedRectangle(cornerRadius: 7).fill(SketchColor.row))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(SketchColor.line, lineWidth: 1))
            }
        }
    }
}

// MARK: 27.3 未満の略図

/// macOS の確認(「システム設定を開く」/「拒否」)
private struct SketchPrompt: View {
    // macOS の確認の窓(上に窓の名前、左に錠前、右に文、下に「?」「システム設定を開く」「拒否」)。形は本人のスクショに合わせる
    let title: String
    var windowTitle = L("画面収録")
    var badge = "record.circle"
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(windowTitle).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(SketchColor.sub)
                .padding(.horizontal, 14).frame(height: 24)
            Rectangle().fill(SketchColor.line).frame(height: 1)
            HStack(alignment: .top, spacing: 14) {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: "lock.fill").font(.system(size: 40)).foregroundStyle(Color(nsColor: Theme.rgb(0.86, 0.66, 0.22)))
                    Image(systemName: badge).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 20, height: 20).background(RoundedRectangle(cornerRadius: 5).fill(SketchColor.red))
                        .offset(x: 6, y: 4)
                }
                .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 11, weight: .bold)).foregroundStyle(SketchColor.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("システム設定の“プライバシーとセキュリティ”設定で、このアプリケーションへのアクセスを許可してください。")
                        .font(.system(size: 9.5)).foregroundStyle(SketchColor.text).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 14).padding(.top, 12)
            HStack(spacing: 8) {
                Text("?").font(.system(size: 11, weight: .semibold)).foregroundStyle(SketchColor.text)
                    .frame(width: 20, height: 20).background(Circle().fill(SketchColor.sub.opacity(0.14)))
                Spacer(minLength: 0)
                dialogButton(L("システム設定を開く")).ring(9)
                dialogButton(L("拒否"))
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
        .frame(width: 420)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(SketchColor.window))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(SketchColor.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
    }
}

/// 一覧の 1 行(スイッチ付き)
private struct SketchSwitchRow: View {
    let name: String
    var mark: AnyView = AnyView(RoundedRectangle(cornerRadius: 5).fill(SketchColor.sub.opacity(0.35)))
    let on: Bool
    var ringed = false

    var body: some View {
        HStack(spacing: 8) {
            mark.frame(width: 20, height: 20)
            Text(name).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(SketchColor.text)
            Spacer(minLength: 0)
            Group {
                if ringed { toggle.ring(9) } else { toggle }
            }
            .padding(.trailing, 4)
        }
        .padding(.horizontal, 8).frame(height: 30)
    }

    private var toggle: some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule().fill(on ? SketchColor.blue : SketchColor.sub.opacity(0.35))
            Circle().fill(.white).padding(1.5).shadow(color: .black.opacity(0.2), radius: 0.5, y: 0.5)
        }
        .frame(width: 26, height: 15)
    }
}

/// 一覧で Kotolumi のスイッチをオンにする所(granted ならオンになった所)
private struct SketchToggleList: View {
    let listName: String
    var detail = L("以下のアプリにコンピュータの制御を許可")
    let granted: Bool

    var body: some View {
        SketchSettingsWindow {
            VStack(alignment: .leading, spacing: 10) {
                SketchPaneTitle(title: listName, detail: detail)
                VStack(spacing: 0) {
                    SketchSwitchRow(name: "Raycast", on: true)
                    Rectangle().fill(SketchColor.line).frame(height: 1).padding(.leading, 36)
                    SketchSwitchRow(name: "Kotolumi", mark: AnyView(AppIconMark(size: 20)), on: granted, ringed: !granted)
                        .background(RoundedRectangle(cornerRadius: 6).fill(granted ? Theme.success.opacity(0.14) : .clear))
                        .overlay(alignment: .trailing) {
                            if granted {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(Theme.success).padding(.trailing, 44)
                            }
                        }
                    Rectangle().fill(SketchColor.line).frame(height: 1)
                    HStack(spacing: 0) { PlusMinus(); Spacer(minLength: 0) }.frame(height: 22)
                }
                .background(RoundedRectangle(cornerRadius: 7).fill(SketchColor.row))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(SketchColor.line, lineWidth: 1))
            }
        }
    }
}

// MARK: - 画像の翻訳

/// 画面収録の許可の小さな手順(図を 1 枚ずつ見せる)
enum ScreenHint: Int, CaseIterable, Identifiable {
    case ask, toggle, relaunch
    var id: Int { rawValue }

    var chip: String {
        switch self {
        case .ask: return L("確認")
        case .toggle: return L("スイッチをオン")
        case .relaunch: return L("開き直す")
        }
    }

    var caption: String {
        switch self {
        case .ask: return L("「許可する」(または下の「システム設定を開く」)を押すと、この「画面収録」の確認が出ます。左の「システム設定を開く」を押します。")
        case .toggle: return L("システム設定 › プライバシーとセキュリティ › 画面収録とシステムオーディオ録音 で、Kotolumi のスイッチをオンにします。")
        case .relaunch: return L("「終了して再度開く」を押してください。Kotolumi が開き直し、セットアップはこの画面から続きます。")
        }
    }
}

private struct ScreenStep: View {
    @EnvironmentObject var flow: SetupFlow
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(ScreenHint.allCases) { h in
                    if h.rawValue > 0 { ChipArrow() }
                    HintChip(title: h.chip, number: h.rawValue + 1,
                             current: !flow.screenGranted && flow.screenHint == h,
                             passed: flow.screenGranted || h.rawValue < flow.screenHint.rawValue) { flow.screenHint = h }
                }
                Spacer(minLength: 0)
            }
            ZStack {
                if flow.screenGranted {
                    SketchToggleList(listName: Self.listName, detail: Self.listDetail, granted: true)
                } else {
                    switch flow.screenHint {
                    case .ask: SketchPrompt(title: L("“Kotolumi” でこのコンピュータの画面とオーディオを記録しようとしています。"))
                    case .toggle: SketchToggleList(listName: Self.listName, detail: Self.listDetail, granted: false)
                    case .relaunch: SketchRelaunch()
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 182)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(SketchColor.backdrop))
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
            .modifier(SketchPager(index: flow.screenHint.rawValue, count: ScreenHint.allCases.count, enabled: !flow.screenGranted) {
                flow.screenHint = ScreenHint(rawValue: $0) ?? .ask
            })

            Text(flow.screenGranted ? L("一覧の Kotolumi のスイッチがオンになっていれば完了です。") : flow.screenHint.caption)
                .font(.system(size: 13))
                .foregroundStyle(Theme.text)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 38, alignment: .topLeading)

            StatusStrip(done: flow.screenGranted, text: screenStatus) {
                if !flow.screenGranted {
                    SetupButton(title: flow.screenRequested ? L("システム設定を開く") : L("許可する"), kind: .secondary,
                                symbol: flow.screenRequested ? "arrow.up.forward.app" : nil) { flow.requestScreen() }
                }
            }
            Text("画面の一部を囲んで、その文字を訳します(呼び出しは \((settings.imageHotKey ?? .imageDefault).display))。撮った画像は訳すときだけ AI に送ります。")
                .font(.system(size: 11.5)).foregroundStyle(Theme.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    static let listName = L("画面収録とシステムオーディオ録音")
    static let listDetail = L("ほかのアプリケーションの使用中でも、画面の内容の記録を許可")

    private var screenStatus: String {
        if flow.screenGranted { return L("許可されました。次へ進めます") }
        return flow.screenRequested ? L("許可を待っています(許可されたら自動で進みます)") : L("まだ許可されていません")
    }
}

/// 画面収録をオンにした後の確認(「終了して再度開く」/「あとで行う」)
private struct SketchRelaunch: View {
    var body: some View {
        SketchDialog(width: 250) {
            Text("“Kotolumi”は、終了するまで画面の内容を収録できない場合があります。")
                .font(.system(size: 10.5, weight: .bold)).foregroundStyle(SketchColor.text)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Text("“Kotolumi”を今すぐ終了するか、あとで自分で終了するかを選択できます。")
                .font(.system(size: 9)).foregroundStyle(SketchColor.sub)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Text("終了して再度開く").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 24)
                .background(Capsule().fill(SketchColor.blue))
                .ring(12)
            Text("あとで行う").font(.system(size: 10, weight: .medium)).foregroundStyle(SketchColor.text)
                .frame(maxWidth: .infinity).frame(height: 24)
                .background(Capsule().fill(SketchColor.sub.opacity(0.14)))
        }
    }
}

/// 札と札の間の矢印(順に進む手順だと分かるように)
struct ChipArrow: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.faint)
    }
}

/// 図のページ送り: 図の下に「‹ 前の図 ・ 図 2 / 4 ・ 次の図 ›」の帯を置く(図の上には重ねない)。図そのものを押しても次の図へ進む
struct SketchPager: ViewModifier {
    let index: Int
    let count: Int
    let enabled: Bool
    let set: (Int) -> Void

    func body(content: Content) -> some View {
        VStack(spacing: 6) {
            content
                .contentShape(Rectangle())
                .onTapGesture { if enabled, index < count - 1 { set(index + 1) } }
            HStack(spacing: 10) {
                step("chevron.left", L("前の図"), to: index - 1, leading: true)
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    ForEach(0..<count, id: \.self) { i in
                        Capsule().fill(enabled && i == index ? Theme.accent : Theme.faint.opacity(0.45))
                            .frame(width: enabled && i == index ? 16 : 6, height: 6)
                            .contentShape(Rectangle().inset(by: -6))
                            .onTapGesture { if enabled { set(i) } }
                    }
                    Text(enabled ? L("図 \(index + 1) / \(count)") : L("完了")).font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.subtext).padding(.leading, 4)
                }
                Spacer(minLength: 0)
                step("chevron.right", L("次の図"), to: index + 1, leading: false)
            }
            .frame(height: 26)
        }
    }

    @ViewBuilder private func step(_ symbol: String, _ title: String, to target: Int, leading: Bool) -> some View {
        let on = enabled && target >= 0 && target < count
        Button { if on { set(target) } } label: {
            HStack(spacing: 5) {
                if leading { Image(systemName: symbol).font(.system(size: 10.5, weight: .bold)) }
                Text(title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).fixedSize()
                if !leading { Image(systemName: symbol).font(.system(size: 10.5, weight: .bold)) }
            }
            .foregroundStyle(on ? (leading ? Theme.text : Theme.onAccent) : Theme.faint.opacity(0.6))
            .padding(.horizontal, 12).frame(height: 26)
            .background(Capsule().fill(on ? (leading ? Theme.chip : Theme.accent) : Theme.chip.opacity(0.5)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointerStyle(on ? .link : nil)
        .disabled(!on)
        // 左右を同じ幅にして真ん中の「図 n / N」をずらさない(英語の「Previous Step」が入る幅)
        .frame(width: 140, alignment: leading ? .leading : .trailing)
    }
}

/// 小さな手順の札(押すとその図を出す)
struct HintChip: View {
    let title: String
    let number: Int
    let current: Bool
    let passed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ZStack {
                    Circle().fill(current ? Theme.accent : (passed ? Theme.accent.opacity(0.22) : Theme.chip))
                    if passed && !current {
                        Image(systemName: "checkmark").font(.system(size: 8.5, weight: .heavy)).foregroundStyle(Theme.accent)
                    } else {
                        Text("\(number)").font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(current ? Theme.onAccent : Theme.subtext)
                    }
                }
                .frame(width: 18, height: 18)
                Text(title).font(.system(size: 12.5, weight: current ? .bold : .medium))
                    .foregroundStyle(current ? Theme.text : Theme.subtext)
            }
            .padding(.leading, 6).padding(.trailing, 11)
            .frame(height: 30)
            .background(Capsule().fill(current ? Theme.rowFill(selected: true, hover: false) : .clear))
            .overlay(Capsule().strokeBorder(current ? Theme.accent.opacity(0.5) : Theme.stroke, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .fixedSize()
    }
}

// MARK: - 翻訳に使う AI

private struct AIStep: View {
    @EnvironmentObject var flow: SetupFlow
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                card(title: "Claude", symbol: "sparkle", status: flow.claude, note: L("サブスクのまま使えます"), installHint: L("claude を入れる"),
                     installURL: "https://docs.anthropic.com/en/docs/claude-code/setup")
                card(title: "Codex", symbol: "chevron.left.forwardslash.chevron.right", status: flow.codex, note: L("ChatGPT のサブスクで使えます"), installHint: L("codex を入れる"),
                     installURL: "https://github.com/openai/codex")
                VStack(alignment: .leading, spacing: 8) {
                    providerHead(L("ローカル"), "cpu")
                    Text("手元で動くモデルを、あとで設定から登録できます").font(.system(size: 12)).foregroundStyle(Theme.subtext)
                        .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Label("あとで", systemImage: "clock").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.faint)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 150)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
            }
            Panel {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("ふだん使うモデル").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text)
                        Text("速さ重視なら Haiku。訳ごとに左下でも切り替えられます").font(.system(size: 12.5)).foregroundStyle(Theme.subtext)
                    }
                    Spacer(minLength: 0)
                    PillMenu(label: settings.model.name, symbol: settings.model.symbol, items: model.pickerModels.map { choice in
                        .item(choice.name, id: choice.id, symbol: choice.symbol, checked: choice.id == settings.modelID) {
                            settings.modelID = choice.id
                            model.prepareLocalModelIfNeeded()
                        }
                    })
                }
            }
            Text("ここに無いモデル(手元で動かすローカルのモデルなど)は、あとで 設定 › モデル から足せます。ログインできているかは、あとの「試してみる」で 1 回訳して確かめます。")
                .fixedSize(horizontal: false, vertical: true)
                .font(.system(size: 12)).foregroundStyle(Theme.faint)
        }
    }

    private func providerHead(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.accent)
                .frame(width: 26, height: 26).background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.rowFill(selected: true, hover: false)))
            Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
        }
    }

    private func card(title: String, symbol: String, status: ProviderStatus, note: String, installHint: String, installURL: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            providerHead(title, symbol)
            Text(note).font(.system(size: 12)).foregroundStyle(Theme.subtext)
            Spacer(minLength: 0)
            if status.found {
                Label("見つかりました", systemImage: "checkmark.circle.fill").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.success)
                FadeText(status.path ?? "", font: .system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.faint)
            } else {
                Label("見つかりません", systemImage: "minus.circle").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.faint)
                Button {
                    if let url = URL(string: installURL) { NSWorkspace.shared.open(url) }
                } label: {
                    HStack(spacing: 3) {
                        Text(installHint).font(.system(size: 11.5, weight: .semibold))
                        Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: 150)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(status.found ? Theme.success.opacity(0.45) : Theme.stroke, lineWidth: status.found ? 1.4 : 1))
    }
}

// MARK: - 言語

private struct LanguageStep: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Panel(padding: 0) {
                VStack(spacing: 0) {
                    row(L("訳す先"), L("選んだ文字をこの言語に訳します")) {
                        PillMenu(label: settings.target.name, items: Language.all.map { lang in
                            .item(lang.name, id: lang.code, checked: lang.code == settings.targetCode) { settings.targetCode = lang.code }
                        })
                    }
                    Rectangle().fill(Theme.stroke).frame(height: 1)
                    row(L("原文が同じ言語のとき"), L("原文が訳す先と同じなら、代わりにこの言語へ")) {
                        PillMenu(label: settings.fallback.name, items: Language.all.map { lang in
                            .item(lang.name, id: lang.code, checked: lang.code == settings.fallbackCode) { settings.fallbackCode = lang.code }
                        })
                    }
                }
                .padding(.horizontal, 18)
            }
            Text("たとえば").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.subtext)
            HStack(spacing: 12) {
                let source = SetupSample.sourceCode(target: settings.targetCode)
                example(from: SetupSample.short(source), fromLang: Language.named(source).name,
                        to: SetupSample.short(settings.targetCode), toLang: settings.target.name)
                example(from: SetupSample.short(settings.targetCode), fromLang: settings.target.name,
                        to: SetupSample.short(settings.fallbackCode), toLang: Language.named(settings.fallbackCode).name)
            }
        }
    }

    private func row<A: View>(_ title: String, _ detail: String, @ViewBuilder _ a: () -> A) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.subtext)
            }
            Spacer(minLength: 0)
            a()
        }
        .padding(.vertical, 15)
    }

    private func example(from: String, fromLang: String, to: String, toLang: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            bubble(from, lang: fromLang, filled: false)
            Image(systemName: "arrow.down").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.faint).padding(.leading, 14)
            bubble(to, lang: toLang, filled: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.sidebar))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
    }

    private func bubble(_ text: String, lang: String, filled: Bool) -> some View {
        HStack(spacing: 8) {
            Text(lang).font(.system(size: 10.5, weight: .bold)).foregroundStyle(filled ? Theme.onAccent : Theme.subtext)
                .padding(.horizontal, 7).frame(height: 18)
                .background(Capsule().fill(filled ? Theme.accent : Theme.chip))
            Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
        }
        .padding(.horizontal, 10).frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
    }
}

// MARK: - ショートカット

private struct ShortcutStep: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ForEach(QuickTrigger.allCases) { t in
                    option(t)
                }
            }
            Panel(padding: 0) {
                VStack(spacing: 0) {
                    row(L("ショートカット"), settings.quickTrigger.usesShortcut ? L("押すと、選んでいる文字を訳します") : L("⌘C 連打だけで呼ぶので使いません")) {
                        ShortcutRecorder(combo: Binding(get: { settings.hotKey }, set: { settings.hotKey = $0 ?? .default }),
                                         defaultCombo: .default, clearable: false)
                            .opacity(settings.quickTrigger.usesShortcut ? 1 : 0.4)
                            .disabled(!settings.quickTrigger.usesShortcut)
                    }
                    if !model.hotKeyRegistered && settings.quickTrigger.usesShortcut {
                        Label("ほかのアプリが使っていて登録できませんでした。別のキーにしてください", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 12)).foregroundStyle(Theme.danger)
                            .padding(.bottom, 10)
                    }
                    Rectangle().fill(Theme.stroke).frame(height: 1)
                    row(L("画像を切り抜いて翻訳"), L("押すとすぐ範囲選びになります")) {
                        ShortcutRecorder(combo: $settings.imageHotKey, defaultCombo: .imageDefault, clearable: true)
                    }
                }
                .padding(.horizontal, 18)
            }
            Text("キーを押して変えられます。ほかのアプリとぶつかったら、ここで別のキーにしてください。")
                .font(.system(size: 12)).foregroundStyle(Theme.faint)
        }
    }

    private func option(_ t: QuickTrigger) -> some View {
        let on = settings.quickTrigger == t
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(t.title).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                ZStack {
                    Circle().strokeBorder(on ? Theme.accent : Theme.faint.opacity(0.7), lineWidth: on ? 5 : 1.5)
                }
                .frame(width: 17, height: 17)
            }
            Group {
                switch t {
                case .shortcut:
                    KeyCaps(combo: settings.hotKey).scaleEffect(0.85, anchor: .leading)
                case .doubleCopy:
                    HStack(spacing: 4) { mini("⌘C"); mini("⌘C") }
                case .both:
                    HStack(spacing: 4) { mini(settings.hotKey.display); Text("か").font(.system(size: 11)).foregroundStyle(Theme.subtext); mini("⌘C ×2") }
                }
            }
            .frame(height: 34, alignment: .leading)
            Text(detail(t)).font(.system(size: 11.5)).foregroundStyle(Theme.subtext).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: 140, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? Theme.rowFill(selected: true, hover: false) : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? Theme.accent.opacity(0.7) : Theme.stroke, lineWidth: on ? 1.5 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .pointerStyle(.link)
        .onTapGesture {
            settings.quickTrigger = t
            model.registerHotKeys()
        }
    }

    private func detail(_ t: QuickTrigger) -> String {
        switch t {
        case .shortcut: return L("決まったキーで呼ぶ。ほかのアプリの操作とぶつかりにくい")
        case .doubleCopy: return L("⌘C をすばやく 2 回。いつものコピーの延長で使える")
        case .both: return L("どちらでも呼べる")
        }
    }

    private func mini(_ s: String) -> some View {
        Text(s).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
            .padding(.horizontal, 7).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.chip))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.stroke.opacity(1.4), lineWidth: 1))
    }

    private func row<A: View>(_ title: String, _ detail: String, @ViewBuilder _ a: () -> A) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.subtext)
            }
            Spacer(minLength: 0)
            a()
        }
        .padding(.vertical, 14)
    }
}

// MARK: - 試してみる

struct TryStep: View {
    @EnvironmentObject var flow: SetupFlow
    @EnvironmentObject var settings: AppSettings
    /// 見本の文は訳す先と違う言語にする(ふだんは英語、訳す先が英語なら日本語)
    var sample: String { SetupSample.long(SetupSample.sourceCode(target: settings.targetCode)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Panel {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("見本の文").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.subtext)
                        Spacer(minLength: 0)
                        HStack(spacing: 5) {
                            Text("なぞって選んで").font(.system(size: 11.5)).foregroundStyle(Theme.subtext)
                            if settings.quickTrigger.usesShortcut {
                                KeyCaps(combo: settings.hotKey).scaleEffect(0.75, anchor: .trailing).frame(width: 70, alignment: .trailing)
                            } else {
                                Text("⌘C ×2").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
                            }
                        }
                    }
                    SampleText(text: sample)
                        .frame(height: 58)
                    Rectangle().fill(Theme.stroke).frame(height: 1)
                    HStack(spacing: 8) {
                        Image(systemName: "viewfinder").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                        Text(flow.screenGranted || flow.preview ? L("画像でも試せます。押してから上の文を囲んでください") : L("画像で試すには、画像の翻訳の許可が要ります"))
                            .font(.system(size: 12)).foregroundStyle(Theme.subtext)
                        Spacer(minLength: 0)
                        if let combo = settings.imageHotKey {
                            KeyCaps(combo: combo).scaleEffect(0.75, anchor: .trailing).frame(width: 64, alignment: .trailing)
                        }
                        if flow.screenGranted || flow.preview {
                            SetupButton(title: L("画像で試す"), kind: .secondary, symbol: "viewfinder") { flow.startImageTry() }
                                .scaleEffect(0.85, anchor: .trailing)
                        } else {
                            SetupButton(title: L("許可の手順へ"), kind: .plain) { flow.go(.screen) }
                        }
                    }
                    .frame(height: 30)
                }
            }
            // 結果の場所(高さは固定)
            ZStack(alignment: .topLeading) {
                switch flow.tryState {
                case .waiting:
                    hint("text.cursor", L("ここに訳が出ます。ほかのアプリの文で試しても構いません"))
                case .noSelection:
                    hint("hand.point.up.left", L("文字が選ばれていませんでした。上の文をなぞってから押してください"))
                case .running(let text):
                    result(text) {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("訳しています").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.subtext)
                        }
                    }
                case .success(let text):
                    result(text) {
                        Label("うまく動きました", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.success)
                    }
                case .cannotRead:
                    trouble(L("選んだ文字を読めませんでした"), L("許可が済んでいないか、外れています。"), button: L("許可の手順に戻る")) { flow.go(.access) }
                case .aiFailed(let why):
                    trouble(L("AI に届きませんでした"), why, button: L("AI の手順に戻る")) { flow.go(.ai) }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 176)
            .clipped()
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(isSuccess ? Theme.success.opacity(0.07) : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.3, dash: isSuccess ? [] : [6, 4]))
                .foregroundStyle(isSuccess ? Theme.success.opacity(0.5) : Theme.faint.opacity(0.6)))
        }
    }

    private var isSuccess: Bool { if case .success = flow.tryState { return true } else { return false } }

    /// 訳の枠: 見出しは上に固定し、訳は枠の中でスクロールする(長い訳でも枠からはみ出さない)
    private func result<H: View>(_ text: String, @ViewBuilder head: () -> H) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            head()
            ScrollView {
                Text(text).font(.system(size: 14)).foregroundStyle(Theme.text).lineSpacing(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.automatic)
        }
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func hint(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 22, weight: .light)).foregroundStyle(Theme.faint)
            Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.faint)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func trouble(_ title: String, _ detail: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "exclamationmark.triangle.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.danger)
            Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.subtext).lineLimit(3)
            SetupButton(title: button, kind: .secondary, action: action)
        }
        .padding(18)
    }
}

/// 見本の文。選べるだけの文字で、選んだ所を SetupFlow が読む(自分の窓の文字なので、ほかのアプリの許可に頼らずに読める)
private struct SampleText: NSViewRepresentable {
    let text: String
    @EnvironmentObject var flow: SetupFlow

    func makeNSView(context: Context) -> NSTextView {
        let tv = NSTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isVerticallyResizable = false
        tv.isHorizontallyResizable = false
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 16, weight: .medium),
            .foregroundColor: NSColor(Theme.text),
            .paragraphStyle: style,
        ]))
        tv.selectedTextAttributes = [.backgroundColor: NSColor(Theme.accent).withAlphaComponent(0.30)]
        flow.sampleTextView = tv
        return tv
    }

    func updateNSView(_ tv: NSTextView, context: Context) {
        flow.sampleTextView = tv
    }
}

// MARK: - 完了

private struct DoneStep: View {
    @EnvironmentObject var flow: SetupFlow
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Panel(padding: 0) {
                VStack(spacing: 0) {
                    summary(L("文字を読む許可"), flow.accessGranted ? L("許可済み") : L("あとで"), ok: flow.accessGranted)
                    divider
                    summary(L("画像の翻訳"), flow.screenGranted ? L("許可済み") : L("使わない・あとで"), ok: flow.screenGranted)
                    divider
                    summary(L("モデル"), settings.model.name, ok: true)
                    divider
                    summary(L("訳す先"), settings.target.name, ok: true)
                    divider
                    summary(L("呼び出し"), settings.quickTrigger == .doubleCopy ? L("⌘C 連打") : settings.hotKey.display, ok: true)
                }
                .padding(.horizontal, 18)
            }
            Panel(padding: 0) {
                VStack(spacing: 0) {
                    toggleRow(L("ログイン時に起動"), L("Mac にログインしたら裏で起動して、ショートカットを待ちます"), on: $flow.launchAtLogin)
                    divider
                    toggleRow(L("メニューバーに表示"), L("オフでも、ショートカットで窓を出せます"), on: $settings.showInMenuBar)
                    divider
                    toggleRow(L("Dock に表示"), L("ふつうのアプリのように Dock にアイコンを出します"), on: $settings.showInDock)
                }
                .padding(.horizontal, 18)
            }
        }
    }

    private var divider: some View { Rectangle().fill(Theme.stroke).frame(height: 1) }

    private func summary(_ title: String, _ value: String, ok: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "minus.circle")
                .font(.system(size: 14)).foregroundStyle(ok ? Theme.success : Theme.faint)
            Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.text)
            Spacer(minLength: 0)
            Text(value).font(.system(size: 13.5)).foregroundStyle(Theme.subtext)
        }
        .frame(height: 33)
    }

    private func toggleRow(_ title: String, _ detail: String, on: Binding<Bool>) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(Theme.text)
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.subtext)
            }
            Spacer(minLength: 0)
            Toggle("", isOn: on).toggleStyle(.switch).labelsHidden().tint(Theme.accent)
        }
        .padding(.vertical, 9)
    }
}

// MARK: - 見本の描画

extension PreviewRenderer {
    /// 開発用: 試す画面で本物の翻訳を 1 回流し、状態の移り変わりと最後の画面を書き出す(窓は画面に出さない)
    static func setupTryTest(to dir: URL, image: URL? = nil) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dark = false
        let settings = previewSettings()
        let model = AppModel(settings: settings, store: nil)
        let flow = SetupFlow()
        flow.model = model
        flow.settings = settings
        flow.step = .tryIt
        var log: [String] = ["model: \(settings.modelID)"]
        let started = Date()
        if let image { flow.tryTranslateImage(image) } else { flow.tryTranslate(SetupSample.long(SetupSample.sourceCode(target: settings.targetCode))) }
        var last = ""
        while Date().timeIntervalSince(started) < 90 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            let now = String(describing: flow.tryState)
            let kind = now.prefix(while: { $0 != "(" })
            if kind != last.prefix(while: { $0 != "(" }) {
                log.append(String(format: "%.1fs %@", Date().timeIntervalSince(started), String(now.prefix(120))))
            }
            last = now
            if case .success = flow.tryState { break }
            if case .aiFailed = flow.tryState { break }
        }
        log.append("final: \(flow.tryState)")
        try? log.joined(separator: "\n").write(to: dir.appendingPathComponent("try.log"), atomically: true, encoding: .utf8)
        flow.preview = true
        let view = SetupView().environmentObject(flow).environmentObject(settings).environmentObject(model)
        render(view, size: SetupView.size, to: dir.appendingPathComponent("try-real.png"))
    }

    /// セットアップの各画面を PNG に書き出す(ライト・ダーク)。許可の画面は OS の版を差し替えて 3 通り描く
    static func renderSetup(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let os273 = AccessStyle.forOS(OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))
        let os271 = AccessStyle.forOS(OperatingSystemVersion(majorVersion: 27, minorVersion: 1, patchVersion: 0))
        let os15 = AccessStyle.forOS(OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0))
        for d in [true, false] {
            dark = d
            let sfx = d ? "-dark" : "-light"
            var n = 0
            func shot(_ name: String, style: AccessStyle = os273, _ configure: (SetupFlow) -> Void) {
                let settings = previewSettings()
                let model = AppModel(settings: settings, store: nil)
                let flow = SetupFlow(style: style)
                flow.preview = true
                flow.claude = ProviderStatus(found: true, path: "~/.local/bin/claude")
                flow.codex = ProviderStatus(found: false)
                configure(flow)
                n += 1
                let view = SetupView().environmentObject(flow).environmentObject(settings).environmentObject(model)
                render(view, size: flow.regrantOnly ? SetupView.regrantSize : SetupView.size, to: dir.appendingPathComponent(String(format: "%02d-%@%@.png", n, name, sfx)))
            }
            shot("welcome") { $0.step = .welcome }
            for (i, h) in os273.hints.enumerated() {
                shot("access-\(i + 1)") { $0.step = .access; $0.hint = h }
            }
            shot("access-granted") { $0.step = .access; $0.accessGranted = true }
            // 27.3 未満(27.0〜27.2 と 15〜26)は、確認→スイッチをオンの札 2 つ
            for (i, h) in os271.hints.enumerated() {
                shot("os27.1-access-\(i + 1)", style: os271) { $0.step = .access; $0.hint = h }
            }
            shot("os27.1-access-granted", style: os271) { $0.step = .access; $0.accessGranted = true }
            for (i, h) in os15.hints.enumerated() {
                shot("os15-access-\(i + 1)", style: os15) { $0.step = .access; $0.hint = h }
            }
            shot("os15-access-granted", style: os15) { $0.step = .access; $0.accessGranted = true }
            shot("screen-1") { $0.step = .screen; $0.accessGranted = true }
            shot("screen-2") { $0.step = .screen; $0.accessGranted = true; $0.screenRequested = true; $0.screenHint = .toggle }
            shot("screen-3") { $0.step = .screen; $0.accessGranted = true; $0.screenRequested = true; $0.screenHint = .relaunch }
            shot("access-revoked") { $0.step = .access; $0.revoked = .access; $0.hint = .open }
            shot("screen-granted") { $0.step = .screen; $0.accessGranted = true; $0.screenGranted = true }
            shot("ai") { $0.step = .ai; $0.accessGranted = true }
            shot("language") { $0.step = .language; $0.accessGranted = true; $0.skipped = [.screen] }
            shot("shortcut") { $0.step = .shortcut; $0.accessGranted = true; $0.skipped = [.screen] }
            shot("try") { $0.step = .tryIt; $0.accessGranted = true; $0.skipped = [.screen] }
            shot("try-running") {
                $0.step = .tryIt; $0.accessGranted = true; $0.skipped = [.screen]
                $0.tryState = .running(SetupSample.short(appLanguageCode, period: false))
            }
            shot("try-success") {
                $0.step = .tryIt; $0.accessGranted = true; $0.skipped = [.screen]
                $0.tryState = .success(SetupSample.long(appLanguageCode))
            }
            shot("try-long") {
                $0.step = .tryIt; $0.accessGranted = true; $0.skipped = [.screen]
                $0.tryState = .success(String(repeating: SetupSample.long(appLanguageCode) + "\n\n", count: 4))
            }
            shot("try-cannot-read") { $0.step = .tryIt; $0.skipped = [.access, .screen]; $0.tryState = .cannotRead }
            shot("done") { $0.step = .done; $0.accessGranted = true; $0.skipped = [.screen] }
            shot("regrant") { $0.step = .access; $0.regrantOnly = true; $0.hint = .add }
            shot("os27.1-regrant", style: os271) { $0.step = .access; $0.regrantOnly = true; $0.hint = .toggle }
        }
    }
}

// MARK: - 見本の文(言語ごと)

/// セットアップの図と試す画面に出す見本の文。訳の見本なので、画面の言語ではなく「訳す先」などの言語で引く。
enum SetupSample {
    /// 見本の原文の言語: ふだんは英語、訳す先が英語なら日本語
    static func sourceCode(target: String) -> String { target == "en" ? "ja" : "en" }

    /// 短い文(言語の画面のたとえ・ようこそのコマ)。一覧に無い言語は英語
    static func short(_ code: String, period: Bool = true) -> String {
        let s = shortTable[code] ?? shortTable["en"]!
        guard !period else { return s }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: ".。!"))
    }

    /// ようこそのコマで選んでいる所(文の一部)
    static func snippet(_ code: String) -> String {
        code == "ja" ? "メモが同期" : "notes now sync"
    }

    /// 試す画面の見本の文。ここに無い言語は英語
    static func long(_ code: String) -> String { longTable[code] ?? longTable["en"]! }

    private static let shortTable: [String: String] = [
        "ja": "メモが同期されます。",
        "en": "Your notes now sync.",
        "zh-Hans": "你的备忘录现在会同步。",
        "zh-Hant": "你的備忘錄現在會同步。",
        "ko": "이제 메모가 동기화됩니다.",
        "fr": "Vos notes sont désormais synchronisées.",
        "de": "Deine Notizen werden jetzt synchronisiert.",
        "es": "Tus notas ahora se sincronizan.",
        "it": "Ora le tue note si sincronizzano.",
        "pt": "Suas notas agora são sincronizadas.",
        "ru": "Теперь ваши заметки синхронизируются.",
        "vi": "Ghi chú của bạn giờ đã được đồng bộ.",
        "th": "ตอนนี้โน้ตของคุณซิงค์แล้ว",
        "id": "Catatan Anda kini tersinkron.",
    ]

    private static let longTable: [String: String] = [
        "en": "Your notes now sync across devices. Changes you make on one Mac appear on the others within a few seconds.",
        "ja": "メモがデバイス間で同期されるようになりました。ある Mac で加えた変更は、数秒以内にほかの Mac にも反映されます。",
        "zh-Hans": "你的备忘录现在可以在设备之间同步。在一台 Mac 上所做的更改，几秒钟内就会出现在其他 Mac 上。",
        "zh-Hant": "你的備忘錄現在可以在裝置之間同步。在一台 Mac 上所做的變更，幾秒內就會出現在其他 Mac 上。",
        "ko": "이제 메모가 기기 간에 동기화됩니다. 한 Mac에서 변경한 내용이 몇 초 안에 다른 Mac에도 반영됩니다.",
    ]
}
