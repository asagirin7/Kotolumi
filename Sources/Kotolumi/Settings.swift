import AppKit
import Carbon.HIToolbox
import SwiftUI
import TranslateCore

/// 全体ショートカット。keyCode と Carbon の修飾キーで持つ。
struct HotKeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32
    var keyLabel: String

    static let `default` = HotKeyCombo(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: UInt32(controlKey | optionKey), keyLabel: "T")
    /// 画像を切り抜いて翻訳の既定(⌃⌥T と並べて覚えやすく。S は Screenshot)
    static let imageDefault = HotKeyCombo(keyCode: UInt32(kVK_ANSI_S), carbonModifiers: UInt32(controlKey | optionKey), keyLabel: "S")

    var display: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + keyLabel
    }

    /// NSEvent から作る。⌘・⌃・⌥ のどれも無ければ nil(文字の入力とぶつかるため)
    static func from(event: NSEvent) -> HotKeyCombo? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.intersection([.command, .control, .option]).isEmpty else { return nil }
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        return HotKeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: mods, keyLabel: label(for: event))
    }

    private static func label(for event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Escape: return "⎋"
        case kVK_Delete: return "⌫"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        default:
            let chars = event.charactersIgnoringModifiers?.uppercased() ?? "?"
            return chars.isEmpty ? "#\(event.keyCode)" : chars
        }
    }
}

/// クイック翻訳をどう呼ぶか
enum QuickTrigger: String, CaseIterable, Identifiable {
    case shortcut
    case doubleCopy
    case both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shortcut: return L("ショートカット")
        case .doubleCopy: return L("⌘C 連打")
        case .both: return L("両方")
        }
    }

    var usesShortcut: Bool { self != .doubleCopy }
    var usesDoubleCopy: Bool { self != .shortcut }
}

/// 外観。自動なら mac の設定に合わせる
enum AppearanceMode: String, CaseIterable, Identifiable {
    case auto
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return L("自動")
        case .light: return L("ライト")
        case .dark: return L("ダーク")
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .auto: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    private let defaults: UserDefaults

    @Published var targetCode: String { didSet { defaults.set(targetCode, forKey: "targetCode") } }
    @Published var fallbackCode: String { didSet { defaults.set(fallbackCode, forKey: "fallbackCode") } }
    @Published var modelID: String { didSet { defaults.set(modelID, forKey: "modelID") } }
    /// 選んだモデルが画像を読めないときに使うモデル(空なら自動)
    @Published var imageModelID: String { didSet { defaults.set(imageModelID, forKey: "imageModelID") } }
    /// 画像を訳したときに最初に出すタブ(左端に並ぶ)。文字だけ / 画像のまま / やさしく
    @Published var imageDefaultModeRaw: String { didSet { defaults.set(imageDefaultModeRaw, forKey: "imageDefaultMode") } }
    var imageDefaultMode: TranslationMode {
        get { TranslationMode(rawValue: imageDefaultModeRaw).flatMap { TranslationMode.imageOrder.contains($0) ? $0 : nil } ?? .literal }
        set { imageDefaultModeRaw = newValue.rawValue }
    }
    /// モデルをまだ一度も選んでいない(初めて起動したとき。使える CLI に合わせて既定を決める)
    let modelIDWasStored: Bool
    @Published var claudePath: String { didSet { defaults.set(claudePath, forKey: "claudePath") } }
    @Published var mlxServerPath: String { didSet { defaults.set(mlxServerPath, forKey: "mlxServerPath") } }
    /// 利用者が登録したローカルのモデル(製品には入っていない。何も無ければローカルは選択肢に出ない)
    @Published var localModels: [LocalModel] {
        didSet { defaults.set(try? JSONEncoder().encode(localModels), forKey: "localModels") }
    }
    @Published var hotKey: HotKeyCombo {
        didSet { if let data = try? JSONEncoder().encode(hotKey) { defaults.set(data, forKey: "hotKey") } }
    }
    /// 窓を開く / 閉じるショートカット(未設定なら nil)
    @Published var openHotKey: HotKeyCombo? {
        didSet {
            if let openHotKey, let data = try? JSONEncoder().encode(openHotKey) {
                defaults.set(data, forKey: "openHotKey")
            } else {
                defaults.removeObject(forKey: "openHotKey")
            }
        }
    }
    @Published var quickTriggerRaw: String { didSet { defaults.set(quickTriggerRaw, forKey: "quickTrigger") } }
    /// 画像を切り抜いて翻訳するショートカット(既定は ⌃⌥S。外したら nil のまま覚えておく)
    @Published var imageHotKey: HotKeyCombo? {
        didSet {
            if let imageHotKey, let data = try? JSONEncoder().encode(imageHotKey) {
                defaults.set(data, forKey: "imageHotKey")
                defaults.removeObject(forKey: "imageHotKeyCleared")
            } else {
                defaults.removeObject(forKey: "imageHotKey")
                defaults.set(true, forKey: "imageHotKeyCleared")
            }
        }
    }
    /// メニューバーにアイコンを出すか(既定はオフ。窓はショートカットか、アプリを開き直して出す)
    @Published var showInMenuBar: Bool { didSet { defaults.set(showInMenuBar, forKey: "showInMenuBar") } }
    @Published var codexPath: String { didSet { defaults.set(codexPath, forKey: "codexPath") } }
    /// 左下のモデルの選択肢に出すモデル(nil ならまだ選んでいない → 各種の新しいもの数個)
    @Published var enabledModelIDs: [String]? { didSet { defaults.set(enabledModelIDs, forKey: "enabledModelIDs") } }
    /// 設定で見たことのあるモデル(ここに無いものを「新しい」と出す)
    @Published var seenModelIDs: [String] { didSet { defaults.set(seenModelIDs, forKey: "seenModelIDs") } }
    /// CLI から前に取れた一覧(取れないときはこれを使う)
    var savedCatalog: ModelCatalogSnapshot? {
        get { defaults.data(forKey: "modelCatalog").flatMap { try? JSONDecoder().decode(ModelCatalogSnapshot.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "modelCatalog") }
    }
    @Published var appearanceRaw: String { didSet { defaults.set(appearanceRaw, forKey: "appearance") } }
    /// 入力欄で送るキー(既定は ⌘↩)
    @Published var sendKeyRaw: String { didSet { defaults.set(sendKeyRaw, forKey: "sendKey") } }
    var sendKey: SendKeyStyle {
        get { SendKeyStyle(rawValue: sendKeyRaw) ?? .commandReturn }
        set { sendKeyRaw = newValue.rawValue }
    }

    /// 初回のセットアップを終えた(または要らなかった)。以後は許可が外れても許可の手順だけを出す
    @Published var setupDone: Bool { didSet { defaults.set(setupDone, forKey: "setupDone") } }
    /// セットアップの途中の手順(開き直したらここから続ける。終えたら nil)
    var setupStep: Int? {
        get { defaults.object(forKey: "setupStep") as? Int }
        set { if let newValue { defaults.set(newValue, forKey: "setupStep") } else { defaults.removeObject(forKey: "setupStep") } }
    }
    // MARK: 感謝と Star の案内(累計 5 回訳したら一生に 1 回だけ)

    /// 訳せた回数(新しく訳した 1 件 = 1 回。セットアップの試しは数えない)。nil はまだ数え始めていない
    var translationCount: Int? {
        get { defaults.object(forKey: "translationCount") as? Int }
        set { if let newValue { defaults.set(newValue, forKey: "translationCount") } else { defaults.removeObject(forKey: "translationCount") } }
    }
    /// 案内を出した(閉じても Star しても、二度と出さない)
    var starPromptShown: Bool {
        get { defaults.bool(forKey: "starPromptShown") }
        set { defaults.set(newValue, forKey: "starPromptShown") }
    }
    /// 5 回に届いたが、まだ出せていない(窓をしまっていた・訳している最中など)。次に出せるときに出す
    var starPromptDue: Bool {
        get { defaults.bool(forKey: "starPromptDue") }
        set { defaults.set(newValue, forKey: "starPromptDue") }
    }

    /// Dock にアイコンを出す(既定はオフ。セットアップの間はいつも出す)
    @Published var showInDock: Bool { didSet { defaults.set(showInDock, forKey: "showInDock") } }

    /// 画面の言語(nil なら Mac に合わせる)。値は macOS の「アプリごとの言語」と同じ AppleLanguages に書く。
    /// 見本の描画(別の defaults)では書かない
    /// 本物の設定(見本の描画の別の defaults ではない)
    var isLive: Bool { defaults === UserDefaults.standard }

    @Published var displayLanguage: String? {
        didSet { if defaults === UserDefaults.standard { DisplayLanguage.save(displayLanguage) } }
    }

    /// 履歴を残す期間(既定は 7 日)
    @Published var historyRetentionRaw: String { didSet { defaults.set(historyRetentionRaw, forKey: "historyRetention") } }
    var historyRetention: HistoryRetention {
        get { HistoryRetention(rawValue: historyRetentionRaw) ?? .default }
        set { historyRetentionRaw = newValue.rawValue }
    }

    /// 訳す先と、原文が同じ言語のときの言語の既定。
    /// 前から使っている人(このアプリの設定がもう残っている人)は、前の既定(日本語へ・同じなら英語へ)のまま変えない。
    /// 初めての人は mac の言語の並びから選ぶ: 一番上の言語(一覧に無ければ英語)へ訳し、同じなら次の言語
    /// (無ければ英語。一番上が英語なら日本語)へ。
    static func defaultLanguages(defaults: UserDefaults,
                                 preferred: [String] = Locale.preferredLanguages) -> (target: String, fallback: String) {
        let usedBefore = ["modelID", "modelCatalog", "seenModelIDs", "hotKey", "setupDone", "setupStep", "historyRetention"]
            .contains { defaults.object(forKey: $0) != nil }
        if usedBefore { return ("ja", "en") }
        var codes: [String] = []
        for c in preferred.compactMap(supportedCode) where !codes.contains(c) { codes.append(c) }
        let target = codes.first ?? "en"
        let fallback = codes.dropFirst().first ?? (target == "en" ? "ja" : "en")
        return (target, fallback)
    }

    /// mac の言語の名前(ja-JP・zh-Hant-TW・en-GB など)を、訳す先の一覧の code にする。一覧に無ければ nil
    static func supportedCode(_ identifier: String) -> String? {
        let locale = Locale(identifier: identifier)
        guard let lang = locale.language.languageCode?.identifier else { return nil }
        if lang == "zh" {
            let script = locale.language.script?.identifier
            let region = locale.language.region?.identifier ?? ""
            if script == "Hant" || ["TW", "HK", "MO"].contains(region) { return "zh-Hant" }
            return "zh-Hans"
        }
        return Language.all.contains { $0.code == lang } ? lang : nil
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // 訳す先の既定は初めて開いたときに決めて残す(後で mac の言語を変えても、黙って訳す先が変わらないように)
        let defaultLanguages = Self.defaultLanguages(defaults: defaults)
        if defaults.string(forKey: "targetCode") == nil { defaults.set(defaultLanguages.target, forKey: "targetCode") }
        if defaults.string(forKey: "fallbackCode") == nil { defaults.set(defaultLanguages.fallback, forKey: "fallbackCode") }
        targetCode = defaults.string(forKey: "targetCode") ?? defaultLanguages.target
        fallbackCode = defaults.string(forKey: "fallbackCode") ?? defaultLanguages.fallback
        modelID = defaults.string(forKey: "modelID") ?? ModelChoice.defaultID
        modelIDWasStored = defaults.string(forKey: "modelID") != nil
        imageModelID = defaults.string(forKey: "imageModelID") ?? ""
        imageDefaultModeRaw = defaults.string(forKey: "imageDefaultMode") ?? TranslationMode.literal.rawValue
        claudePath = defaults.string(forKey: "claudePath") ?? ""
        mlxServerPath = defaults.string(forKey: "mlxServerPath") ?? MLXServer.defaultExecutable
        localModels = defaults.data(forKey: "localModels").flatMap { try? JSONDecoder().decode([LocalModel].self, from: $0) } ?? []
        if let data = defaults.data(forKey: "hotKey"), let combo = try? JSONDecoder().decode(HotKeyCombo.self, from: data) {
            hotKey = combo
        } else {
            hotKey = .default
        }
        if let data = defaults.data(forKey: "openHotKey"), let combo = try? JSONDecoder().decode(HotKeyCombo.self, from: data) {
            openHotKey = combo
        } else {
            openHotKey = nil
        }
        quickTriggerRaw = defaults.string(forKey: "quickTrigger") ?? QuickTrigger.shortcut.rawValue
        if let data = defaults.data(forKey: "imageHotKey"), let combo = try? JSONDecoder().decode(HotKeyCombo.self, from: data) {
            imageHotKey = combo
        } else {
            imageHotKey = defaults.bool(forKey: "imageHotKeyCleared") ? nil : .imageDefault
        }
        showInMenuBar = defaults.bool(forKey: "showInMenuBar")
        codexPath = defaults.string(forKey: "codexPath") ?? ""
        enabledModelIDs = defaults.stringArray(forKey: "enabledModelIDs")
        seenModelIDs = defaults.stringArray(forKey: "seenModelIDs") ?? []
        appearanceRaw = defaults.string(forKey: "appearance") ?? AppearanceMode.auto.rawValue
        sendKeyRaw = defaults.string(forKey: "sendKey") ?? SendKeyStyle.commandReturn.rawValue
        historyRetentionRaw = defaults.string(forKey: "historyRetention") ?? HistoryRetention.default.rawValue
        setupDone = defaults.bool(forKey: "setupDone")
        showInDock = defaults.bool(forKey: "showInDock")
        displayLanguage = defaults === UserDefaults.standard ? DisplayLanguage.saved : nil
    }

    var appearance: AppearanceMode {
        get { AppearanceMode(rawValue: appearanceRaw) ?? .auto }
        set { appearanceRaw = newValue.rawValue }
    }

    var quickTrigger: QuickTrigger {
        get { QuickTrigger(rawValue: quickTriggerRaw) ?? .shortcut }
        set { quickTriggerRaw = newValue.rawValue }
    }

    var target: Language { .named(targetCode) }
    var fallback: Language { .named(fallbackCode) }
    var model: ModelChoice { localModels.first { $0.choiceID == modelID }?.choice ?? .find(modelID) }
}

/// CLI から取ったモデルの一覧と、取った時刻・CLI の版
struct ModelCatalogSnapshot: Codable, Equatable {
    struct Source: Codable, Equatable {
        var fetchedAt: Date?
        var error: String?
    }
    var models: [ModelChoice]
    var claude = Source()
    var codex = Source()
}
