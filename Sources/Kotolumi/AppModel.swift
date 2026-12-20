import AppKit
import ImageIO
import SwiftUI
import TranslateCore
import UniformTypeIdentifiers

/// 1 つの訳(翻訳 / わかりやすく)の進み具合
struct ModeState: Equatable {
    enum Phase: Equatable {
        case waiting
        case streaming
        case done
        case failed(String)
    }

    var phase: Phase = .waiting
    var startedAt = Date()
    var firstTokenAfter: TimeInterval?
    var elapsed: TimeInterval?
}

@MainActor
final class AppModel: ObservableObject {
    let settings: AppSettings
    private let store: HistoryStore?

    @Published var entries: [HistoryEntry] = []
    @Published var selectedID: UUID?
    @Published var states: [UUID: [TranslationMode: ModeState]] = [:]
    @Published var tab: TranslationMode = .literal
    @Published var input = ""
    @Published var sourceExpanded = false
    @Published var notice: String?
    @Published var accessibilityTrusted = SelectionReader.isTrusted
    @Published var hotKeyRegistered = true
    @Published var openHotKeyRegistered = true
    @Published var imageHotKeyRegistered = true
    /// 画像を撮る(窓を隠して範囲を選ばせる)。AppDelegate が入れる
    var requestImageCapture: (() -> Void)?
    /// セットアップの窓を出す(true なら許可の手順だけ)。AppDelegate が入れる
    var requestSetup: ((Bool) -> Void)?
    @Published var showingSettings = false
    /// 画像の拡大表示(開いていれば中身)
    @Published var viewer: ImageViewerState?
    let viewerZoom = ViewerZoom()

    func openViewer(_ entry: HistoryEntry, index: Int, translated: Bool) {
        withAnimation(.easeOut(duration: 0.18)) { viewer = ImageViewerState(entryID: entry.id, index: index, translated: translated) }
    }

    func closeViewer() {
        withAnimation(.easeOut(duration: 0.16)) { viewer = nil }
    }

    /// 拡大表示に「画像のまま」の訳があり、原文 / 訳 を切り替えられるか
    var viewerCanToggle: Bool {
        guard let v = viewer, let e = entries.first(where: { $0.id == v.entryID }) else { return false }
        return !(e.output(.overlay) ?? "").isEmpty
    }

    /// 拡大表示の 原文 / 訳 を切り替える(キーの ← → から。切り替えられないときは何もしない)
    func setViewerTranslated(_ translated: Bool) {
        guard viewerCanToggle, viewer?.translated != translated else { return }
        viewer?.translated = translated
    }

    /// 前後の画像へ(何枚か添えた画像のとき)
    func moveViewer(by step: Int) {
        guard let v = viewer, let e = entries.first(where: { $0.id == v.entryID }) else { return }
        let n = e.imageFiles.count
        let next = min(max(v.index + step, 0), max(n - 1, 0))
        if next != v.index { viewer?.index = next }
    }
    /// 設定を開いたときに見せる所(「モデルを選ぶ…」から開いたらモデルの所までスクロールする)
    enum SettingsFocus { case models }
    @Published var settingsFocus: SettingsFocus?
    /// 設定のショートカットを記録している途中(外のクリック・esc はまず記録だけやめる)
    @Published var recordingShortcut = false

    func openSettings(focus: SettingsFocus? = nil) {
        settingsFocus = focus
        withAnimation(.easeOut(duration: 0.18)) { showingSettings = true }
    }

    /// 外のクリック・esc・× で閉じる。ショートカットの記録中なら、まず記録だけやめる
    func closeSettings() {
        if recordingShortcut { recordingShortcut = false; return }
        withAnimation(.easeOut(duration: 0.16)) { showingSettings = false }
    }
    /// 見本の描画用: コピーボタンを押した後の見た目で描く
    @Published var previewCopied = false
    /// メインの窓の中身の高さ(設定の sheet の高さに使う)
    @Published var windowHeight: CGFloat = 680
    /// 見本の描画用: カードをこれだけ上へずらして描く(スクロールして入力欄の下にカードが来たところ)
    @Published var previewScrollY: CGFloat = 0
    /// 見本の描画用: この行にマウスが乗っている見た目で描く
    @Published var previewHoverID: UUID?
    /// 入力欄に移ってほしいときに増やす
    @Published var focusInputTick = 0
    /// 「追加で質問する」の欄
    @Published var followUpInput = ""
    @Published var followUpFocused = false
    @Published var focusFollowUpTick = 0
    /// 質問ごとの答えの進み具合(FollowUp.id → 状態)
    @Published var followUpStates: [UUID: ModeState] = [:]
    /// 書き直している質問
    @Published var editingFollowUpID: UUID?
    var followUpBoxFrame: CGRect = .zero
    private var followUpTasks: [UUID: Task<Void, Never>] = [:]
    /// 入力欄にフォーカスがあるか(外れていて空なら 1 行に縮める)
    @Published var inputFocused = false
    /// 入力欄の枠の位置(窓の中身の左上から)。外をクリックしたかを見るだけなので画面は描き直さない
    var inputBoxFrame: CGRect = .zero
    /// 入力欄に添えた画像(送るまで一時フォルダに置く。縮めたもの)
    @Published var attachments: [Attachment] = []
    /// 窓に画像を引きずってきている間
    @Published var dropTargeted = false

    /// 感謝と Star の案内を出している(StarPrompt.swift)
    @Published var showingStarPrompt = false
    /// 新しく訳した件のうち、まだ訳が出ていないもの(最初に訳が出たら 1 回に数える)
    var countPending: Set<UUID> = []
    /// 案内を出せるか(窓が出ていて一番前にある)。AppDelegate が入れる。見本・試しでは常に出せる
    var starPromptPresentable: () -> Bool = { true }
    /// 案内を出すまでの待ち・出せなかったときの見直し
    var starPromptTimer: Timer?
    /// 試し用: Star のボタンで開いた URL をここに残す(nil なら本当に開く)
    var openedURLs: [URL]?
    /// 試し用: 本物の CLI の代わりに使う翻訳
    var translatorOverride: ((String) throws -> Translator)?

    private var tasks: [UUID: [TranslationMode: Task<Void, Never>]] = [:]
    private var purgeTimer: Timer?
    private lazy var claudeWorkDir: URL = {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Kotolumi/claude-work", isDirectory: true)
    }()
    private lazy var codexWorkDir: URL = {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Kotolumi/codex-work", isDirectory: true)
    }()
    private var mlxServer: MLXServer?
    /// 履歴のない見本の描画では一時フォルダに置く
    private lazy var fallbackImagesDir = FileManager.default.temporaryDirectory.appendingPathComponent("Kotolumi-images", isDirectory: true)

    var imagesDirectory: URL { store?.imagesDirectory ?? fallbackImagesDir }

    func imageURLs(_ entry: HistoryEntry) -> [URL] {
        entry.imageFiles.map { imagesDirectory.appendingPathComponent($0) }
    }

    /// CLI から取ったモデルの一覧(claude・codex。ローカルは設定の登録から)
    @Published var catalog: ModelCatalogSnapshot { didSet { registerModels() } }
    @Published var refreshingModels = false
    private var refreshGeneration = 0

    init(settings: AppSettings, store: HistoryStore?) {
        self.settings = settings
        self.store = store
        var saved = settings.savedCatalog ?? ModelCatalogSnapshot(models: ModelChoice.builtIn)
        saved.models.removeAll(where: \.isLocal)  // ローカルは設定の登録から足す(前の版の一覧に残っていても使わない)
        catalog = saved
        registerModels()
        chooseInitialModel()
        if let store {
            entries = store.load(retention: settings.historyRetention)
            selectedID = entries.first?.id
        }
        seedTranslationCount()
    }

    /// その履歴のタブの並び。画像なら設定の既定が左端で、残りは 文字だけ → 画像のまま → やさしく の順
    func tabs(for entry: HistoryEntry) -> [TranslationMode] {
        guard entry.isImage else { return TranslationMode.textOrder }
        let first = settings.imageDefaultMode
        return [first] + TranslationMode.imageOrder.filter { $0 != first }
    }

    /// 最初に開いて訳すタブ。ふつうは並びの左端。長い文(InputLimits.plainFirstCharacters を超える)は
    /// 要点から読めるよう「やさしく」で開く(タブの並びはそのまま。「そのまま」は押したときに訳す)
    func firstTab(for entry: HistoryEntry) -> TranslationMode {
        if !entry.isImage, InputLimits.opensPlainFirst(entry.sourceText) {
            // 前の版で「そのまま」だけ訳した長い履歴は、そのまま「そのまま」で開く(開き直しで訳し直さない)
            let hasLiteral = !(entry.output(.literal) ?? "").isEmpty
            let hasPlain = !(entry.output(.plain) ?? "").isEmpty
            if hasPlain || !hasLiteral { return .plain }
        }
        return tabs(for: entry)[0]
    }

    var selectedEntry: HistoryEntry? {
        guard let id = selectedID else { return nil }
        return entries.first { $0.id == id }
    }

    func state(_ id: UUID, _ mode: TranslationMode) -> ModeState? { states[id]?[mode] }

    // MARK: 履歴

    func startPurgeTimer() {
        purge()
        purgeTimer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.purge() }
        }
    }

    @discardableResult
    func purge() -> Int {
        let kept = HistoryStore.purge(entries, retention: settings.historyRetention)
        let removed = entries.count - kept.count
        if removed > 0 {
            removeEntries(Set(entries.map(\.id)).subtracting(kept.map(\.id)))
        }
        return removed
    }

    /// 履歴を残す期間を変えた。短くしたら古い履歴をその場で消し、消した数を返す
    @discardableResult
    func applyRetention() -> Int {
        let removed = purge()
        persist()  // 「残さない」に変えたらファイルからもすぐ外す
        return removed
    }

    /// ピン留め以外をすべて消す
    func clearHistory() {
        removeEntries(Set(entries.filter { !$0.pinned }.map(\.id)))
    }

    /// 「残さない」のときは、窓を閉じたらピン留め以外を消す
    func windowClosed() {
        guard settings.historyRetention == .session else { return }
        clearHistory()
    }

    private func removeEntries(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            tasks[id]?.values.forEach { $0.cancel() }
            tasks[id] = nil
            if let e = entries.first(where: { $0.id == id }) { cancelFollowUps(e.followUps.map(\.id)) }
            states[id] = nil
        }
        entries.removeAll { ids.contains($0.id) }
        if let id = selectedID, ids.contains(id) { selectedID = nil }
        persist()
    }

    func persist() {
        guard let store else { return }
        try? store.save(HistoryStore.persisted(entries, retention: settings.historyRetention))
        // 履歴から外れた画像も一緒に消す(「残さない」でも窓を開いている間は手元の画像を使う)
        store.removeOrphanImages(keeping: entries)
    }

    func select(_ id: UUID) {
        selectedID = id
        editingFollowUpID = nil
        sourceExpanded = false
        // その履歴に無いタブ・まだ訳していないタブを見ていたら、左端のタブに戻す
        if let e = selectedEntry, !tabs(for: e).contains(tab) || ((e.output(tab) ?? "").isEmpty && !isRunning(id, tab)) {
            tab = firstTab(for: e)
        }
    }

    /// 履歴の列に並べる順(ピン留めが上)
    var sidebarEntries: [HistoryEntry] { HistoryStore.displayOrder(entries) }
    /// 履歴の見出し(今日・昨日)の基準。日をまたいだら更新して描き直す
    @Published var today = Date()
    private var dayChangeObserver: NSObjectProtocol?
    func watchDayChange() {
        guard dayChangeObserver == nil else { return }
        dayChangeObserver = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.today = Date() }
        }
    }

    func togglePin(_ id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].pinned.toggle()
        persist()
    }

    /// 確認なしで消す。ピン留めは消さない
    func delete(_ id: UUID) {
        guard let e = entries.first(where: { $0.id == id }), !e.pinned else { return }
        tasks[id]?.values.forEach { $0.cancel() }
        tasks[id] = nil
        cancelFollowUps(e.followUps.map(\.id))
        states[id] = nil
        entries.removeAll { $0.id == id }
        if selectedID == id { selectedID = sidebarEntries.first?.id }
        persist()
    }

    func newTranslation() {
        selectedID = nil
        input = ""
        notice = nil
    }

    // MARK: 翻訳

    /// ショートカットから: 選ばれた文字を読んで訳す
    func translateSelection() async {
        accessibilityTrusted = SelectionReader.isTrusted
        guard accessibilityTrusted else {
            notice = nil
            return
        }
        guard let text = await SelectionReader.readSelectedText(),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            // 欄には移らない(入力欄は本人が押したときだけ。⌘V はフォーカスが無くても上の欄に貼れる)
            notice = L("選ばれた文字を読めませんでした。上の欄に貼り付けても訳せます。")
            return
        }
        translate(text)
    }

    /// 撮った画像を小さくして履歴の場所に置き、訳す
    @discardableResult
    func translateImage(at url: URL) -> UUID? {
        translateImages(at: [url], note: "")
    }

    /// 画像(何枚でも)を小さくして履歴の場所に置き、訳す。note は添えた補足
    @discardableResult
    func translateImages(at urls: [URL], note: String) -> UUID? {
        notice = nil
        // 同じ画像(中身が同じ)と同じ補足なら、訳さずにその履歴を出す
        let hash = HistoryStore.imageHash(of: urls)
        if let hash, let same = HistoryStore.findSameImage(entries, hash: hash, note: note, target: settings.targetCode) {
            reopen(same.id)
            return same.id
        }
        let id = UUID()
        var names: [String] = []
        for (i, url) in urls.enumerated() {
            let name = urls.count == 1 ? "\(id.uuidString).jpg" : "\(id.uuidString)-\(i + 1).jpg"
            guard Self.writeDownscaled(from: url, to: imagesDirectory.appendingPathComponent(name), maxPixel: 1600) else {
                notice = L("画像を読めませんでした")
                for n in names { try? FileManager.default.removeItem(at: imagesDirectory.appendingPathComponent(n)) }
                return nil
            }
            names.append(name)
        }
        guard !names.isEmpty else { return nil }
        let model = imageModel
        var entry = HistoryEntry(id: id, sourceText: note.trimmingCharacters(in: .whitespacesAndNewlines), sourceLanguage: nil,
                                 targetLanguage: settings.targetCode, model: model.id, imageFiles: names)
        entry.imageHash = hash
        countPending.insert(entry.id)
        entries.insert(entry, at: 0)
        selectedID = entry.id
        sourceExpanded = false
        tab = firstTab(for: entry)
        run(entry, modes: [tab])
        persist()
        return entry.id
    }

    /// 長い辺を maxPixel までに縮めて JPEG で書く(小さければそのまま)。
    /// 撮ったときの pt の大きさ(Retina なら pixel / 2)を保つよう、縮めた分だけ DPI を書き直す
    nonisolated static func writeDownscaled(from src: URL, to dest: URL, maxPixel: Int) -> Bool {
        guard let source = CGImageSourceCreateWithURL(src as CFURL, nil) else { return false }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let pxW = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
        let dpi = (props[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else { return false }
        // 元の pt の幅 = pixel × 72 / DPI。縮めた画像でも同じ pt になる DPI を書く
        let ptW = pxW > 0 ? pxW * 72 / max(dpi, 1) : Double(image.width)
        let newDPI = Double(image.width) * 72 / max(ptW, 1)
        try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let out = CGImageDestinationCreateWithURL(dest as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(out, image, [
            kCGImageDestinationLossyCompressionQuality: 0.88,
            kCGImagePropertyDPIWidth: newDPI,
            kCGImagePropertyDPIHeight: newDPI,
        ] as CFDictionary)
        return CGImageDestinationFinalize(out)
    }

    /// 入力欄の文が上限(InputLimits.maxCharacters)を超えているか。超えていれば送るボタンを押せない
    var inputTooLong: Bool { InputLimits.isTooLong(input) }

    func submitInput() {
        // 長すぎるときは送らない(欄の文はそのまま残す。勝手に切って訳さない)
        guard !inputTooLong else { return }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !attachments.isEmpty {
            // 画像を添えていれば画像を訳す(文字は補足として渡す)
            let staged = attachments.map(\.url)
            input = ""
            attachments = []
            translateImages(at: staged, note: text)
            for url in staged { try? FileManager.default.removeItem(at: url) }
            return
        }
        guard !text.isEmpty else { return }
        input = ""
        translate(text)
    }

    // MARK: 添える画像

    private lazy var attachDir = FileManager.default.temporaryDirectory.appendingPathComponent("Kotolumi-attach", isDirectory: true)

    /// 画像ファイルを入力欄に添える(縮めて一時フォルダに写す)。添えるのは 1 枚だけ:
    /// 何枚か渡されたら読めた最後の 1 枚、すでに添えていればそれと差し替える。添えられた数(0 か 1)を返す
    @discardableResult
    func addAttachments(_ urls: [URL]) -> Int {
        for url in urls.reversed() {
            let dest = attachDir.appendingPathComponent("\(UUID().uuidString).jpg")
            guard Self.writeDownscaled(from: url, to: dest, maxPixel: 1600), let thumb = NSImage(contentsOf: dest) else {
                try? FileManager.default.removeItem(at: dest)
                continue
            }
            // 1 回の代入で差し替える(空になる瞬間を作らない。欄の高さがバタつかない)
            let old = attachments
            attachments = [Attachment(url: dest, thumbnail: thumb)]
            for a in old { try? FileManager.default.removeItem(at: a.url) }
            focusInputTick += 1
            return 1
        }
        if let last = urls.last { notice = L("画像を読めませんでした: \(last.lastPathComponent)") }
        return 0
    }

    /// 貼り付け・ドロップの中身に画像があれば添える。画像として扱ったら true(文字の貼り付けはしない)
    func addAttachments(from pasteboard: NSPasteboard) -> Bool {
        guard let urls = PasteboardImages.read(pasteboard, scratch: attachDir) else { return false }
        addAttachments(urls.files)
        for t in urls.temporary { try? FileManager.default.removeItem(at: t) }
        return true
    }

    func removeAttachment(_ id: UUID) {
        guard let i = attachments.firstIndex(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: attachments[i].url)
        attachments.remove(at: i)
    }

    /// 窓に落とされたもの。画像のファイル・画像のデータを添える。何枚か落とされたら最後の 1 枚だけ
    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let usable = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) || $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }
        guard !usable.isEmpty else { return false }
        let scratch = attachDir
        // 読み込みは別々に終わるので、落とした順に並べてから 1 回だけ添える(終わった順で決まらないように)
        let box = DropCollector(count: usable.count)
        let group = DispatchGroup()
        for (k, p) in usable.enumerated() {
            group.enter()
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    defer { group.leave() }
                    guard let url, PasteboardImages.isImageFile(url) else { return }
                    box.set(k, url)
                }
            } else {
                p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    defer { group.leave() }
                    guard let data, !data.isEmpty else { return }
                    try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
                    let tmp = scratch.appendingPathComponent("dropped-\(UUID().uuidString)")
                    guard (try? data.write(to: tmp)) != nil else { return }
                    box.set(k, tmp, temporary: true)
                }
            }
        }
        group.notify(queue: .main) { [weak self] in
            let (urls, temps) = box.result()
            MainActor.assumeIsolated {
                if !urls.isEmpty { self?.addAttachments(urls) }
            }
            for t in temps { try? FileManager.default.removeItem(at: t) }
        }
        return true
    }

    /// クリップのボタン: 画像ファイルを選ぶ
    func pickAttachments() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = L("添える")
        let done: (NSApplication.ModalResponse) -> Void = { [weak self] resp in
            guard resp == .OK, let self else { return }
            self.addAttachments(panel.urls)
        }
        if let win = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeKey }) {
            panel.beginSheetModal(for: win, completionHandler: done)
        } else {
            panel.begin(completionHandler: done)
        }
    }

    /// 訳す。訳を入れた履歴の id を返す(前に同じ文を訳していれば、その履歴の id)
    @discardableResult
    func translate(_ raw: String, target forced: Language? = nil) -> UUID? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // 長すぎる文は訳さずに知らせる(勝手に切って訳さない)
        if InputLimits.isTooLong(text) {
            notice = InputLimits.tooLongNotice
            return nil
        }
        notice = nil
        let source = Language.detect(text)
        let target = forced ?? Language.resolveTarget(source: source, preferred: settings.target, fallback: settings.fallback)
        // 全く同じ原文を同じ言語へ訳したことがあれば、訳さずにその履歴を出す
        if forced == nil, let same = HistoryStore.findSame(entries, text: text, target: target.code) {
            reopen(same.id)
            return same.id
        }
        let entry = HistoryEntry(sourceText: text, sourceLanguage: source?.code, targetLanguage: target.code, model: settings.modelID)
        countPending.insert(entry.id)
        entries.insert(entry, at: 0)
        selectedID = entry.id
        sourceExpanded = false
        // 長い文は「やさしく」から(firstTab)
        tab = firstTab(for: entry)
        run(entry, modes: [tab])
        persist()
        return entry.id
    }

    /// 前に訳した履歴をもう一度出す。列の一番上(ピン留めの下)に上げ、日時を今にして残す期間を数え直す。
    /// わかりやすく・質問のやり取りもそのまま。前に訳せていなければ訳し直す
    func reopen(_ id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].createdAt = Date()
        let entry = entries.remove(at: i)
        entries.insert(entry, at: 0)
        selectedID = id
        editingFollowUpID = nil
        sourceExpanded = false
        let first = firstTab(for: entry)
        tab = first
        if (entry.output(first) ?? "").isEmpty, !isRunning(id, first) {
            run(entry, modes: [first])
        }
        persist()
    }

    /// 訳す先を変えて訳し直す(同じ履歴の行を書き換える)
    func retranslate(_ id: UUID, to target: Language? = nil) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].createdAt = Date()
        if let target { entries[i].targetLanguage = target.code }
        // 選んだモデルが画像を読めなければ、画像を訳すモデルで
        entries[i].model = entries[i].isImage ? imageModel.id : settings.modelID
        entries[i].outputs = [:]
        // 訳し直したら、下の追加の質問のやり取りも消す(前の訳についての話なので)
        cancelFollowUps(entries[i].followUps.map(\.id))
        entries[i].followUps = []
        editingFollowUpID = nil
        followUpInput = ""
        // 左端のタブと、いま見ているタブだけ訳し直す(ほかは押されたときに)
        let first = firstTab(for: entries[i])
        let current = tabs(for: entries[i]).contains(tab) ? tab : first
        run(entries[i], modes: current == first ? [first] : [first, current])
        persist()
    }

    /// タブを切り替える。まだ訳していないタブ(やさしく・画像のまま など)は、ここで初めて訳す(一度作ったら履歴に残る)
    func selectTab(_ mode: TranslationMode) {
        tab = mode
        guard let entry = selectedEntry, (entry.output(mode) ?? "").isEmpty else { return }
        switch state(entry.id, mode)?.phase {
        case .waiting?, .streaming?: return
        default: run(entry, modes: [mode])
        }
    }

    func isRunning(_ id: UUID, _ mode: TranslationMode) -> Bool {
        switch state(id, mode)?.phase {
        case .waiting?, .streaming?: return true
        default: return false
        }
    }

    private func run(_ entry: HistoryEntry, modes: [TranslationMode]) {
        for mode in modes {
            tasks[entry.id]?[mode]?.cancel()
            tasks[entry.id]?[mode] = nil
            states[entry.id]?[mode] = nil
        }
        let translator: Translator
        do {
            translator = try makeTranslator(for: entry.model)
        } catch {
            for mode in modes {
                states[entry.id, default: [:]][mode] = ModeState(phase: .failed(error.localizedDescription))
            }
            return
        }
        let source = entry.sourceLanguage.map(Language.named)
        for mode in modes {
            if mode == .overlay {
                runOverlay(entry, translator: translator)
                continue
            }
            let request = TranslationRequest(text: entry.sourceText, source: source, target: .named(entry.targetLanguage), mode: mode, model: entry.model,
                                             imagePaths: imageURLs(entry).map(\.path), fallback: entry.isImage ? settings.fallback : nil)
            states[entry.id, default: [:]][mode] = ModeState()
            let id = entry.id
            tasks[id, default: [:]][mode] = Task { [weak self] in
                do {
                    for try await event in translator.translate(request) {
                        guard let self, !Task.isCancelled else { return }
                        self.apply(event, id: id, mode: mode)
                    }
                } catch {
                    guard let self, !Task.isCancelled else { return }
                    self.fail(error, id: id, mode: mode)
                }
            }
        }
    }

    /// 画像のまま: 文字認識(裏で)→ 行をまとめて訳す(画像は渡さない)→ 行の訳を JSON で履歴に置く。描くのは画面に出すとき
    private func runOverlay(_ entry: HistoryEntry, translator: Translator) {
        let id = entry.id
        let urls = imageURLs(entry)
        let target = Language.named(entry.targetLanguage)
        let model = entry.model
        let fallback = settings.fallback
        states[id, default: [:]][.overlay] = ModeState()
        tasks[id, default: [:]][.overlay] = Task { [weak self] in
            let analyzed: ImageOverlayData = await Task.detached(priority: .userInitiated) {
                ImageOverlayData(images: urls.enumerated().compactMap { ImageOverlay.analyze(url: $0.element, imageIndex: $0.offset) })
            }.value
            guard let self, !Task.isCancelled else { return }
            if analyzed.isEmpty {
                self.fail(TranslatorError.failed(L("画像に文字が見つかりませんでした")), id: id, mode: .overlay)
                return
            }
            let request = TranslationRequest(text: analyzed.promptPayload(), source: nil, target: target, mode: .overlay, model: model, fallback: fallback)
            var response = ""
            do {
                for try await event in translator.translate(request) {
                    guard !Task.isCancelled else { return }
                    switch event {
                    case .delta(let s):
                        response += s
                        if var st = self.states[id]?[.overlay], st.firstTokenAfter == nil {
                            st.firstTokenAfter = Date().timeIntervalSince(st.startedAt)
                            self.states[id, default: [:]][.overlay] = st
                        }
                    case .completed(let s):
                        response = s
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.fail(error, id: id, mode: .overlay)
                return
            }
            guard let done = analyzed.applying(response: response) else {
                self.fail(TranslatorError.failed(L("訳を画像に描けませんでした(モデルの返事を読めませんでした)")), id: id, mode: .overlay)
                return
            }
            self.apply(.completed(done.encoded()), id: id, mode: .overlay)
        }
    }

    private func apply(_ event: TranslationEvent, id: UUID, mode: TranslationMode) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        var st = states[id]?[mode] ?? ModeState()
        switch event {
        case .delta(let s):
            if st.firstTokenAfter == nil { st.firstTokenAfter = Date().timeIntervalSince(st.startedAt) }
            st.phase = .streaming
            entries[i].outputs[mode.rawValue, default: ""] += s
        case .completed(let s):
            st.phase = .done
            st.elapsed = Date().timeIntervalSince(st.startedAt)
            entries[i].outputs[mode.rawValue] = s
            persist()
            states[id, default: [:]][mode] = st
            translationCompleted(id)
            return
        }
        states[id, default: [:]][mode] = st
    }

    private func fail(_ error: Error, id: UUID, mode: TranslationMode) {
        var st = states[id]?[mode] ?? ModeState()
        st.phase = .failed(error.localizedDescription)
        states[id, default: [:]][mode] = st
    }

    private func makeTranslator(for modelID: String) throws -> Translator {
        if let translatorOverride { return try translatorOverride(modelID) }
        let choice = settings.localModels.first { $0.choiceID == modelID }?.choice ?? ModelChoice.find(modelID)
        if choice.isLocal {
            guard let local = choice.local else {
                throw TranslatorError.failed(L("このローカルモデルは登録されていません。設定の「モデル」で登録し直してください"))
            }
            return try LocalTranslator.make(for: local, mlxServer: mlxServerInstance())
        }
        if choice.provider == .codex {
            guard let exe = CodexCLITranslator.locateExecutable(override: settings.codexPath) else {
                throw TranslatorError.executableNotFound(settings.codexPath.isEmpty ? "/opt/homebrew/bin/codex" : settings.codexPath)
            }
            return CodexCLITranslator(executable: exe, workingDirectory: codexWorkDir)
        }
        guard let exe = ClaudeCLITranslator.locateExecutable(override: settings.claudePath) else {
            let path = settings.claudePath.isEmpty ? "~/.local/bin/claude" : settings.claudePath
            throw TranslatorError.executableNotFound(path)
        }
        return ClaudeCLITranslator(executable: exe, workingDirectory: claudeWorkDir)
    }

    // MARK: ローカル LLM

    private func mlxServerInstance() -> MLXServer {
        let path = (settings.mlxServerPath as NSString).expandingTildeInPath
        if let s = mlxServer, s.executable.path == path { return s }
        mlxServer?.stop()
        let logURL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/Kotolumi/mlx-server.log")
        let server = MLXServer(executable: URL(fileURLWithPath: path), logURL: logURL)
        mlxServer = server
        return server
    }

    /// ローカルのモデルが選ばれていれば、サーバーを起こしてモデルを読み込ませておく
    func prepareLocalModelIfNeeded() {
        guard let local = settings.model.local, local.kind == .mlx else { return }
        let server = mlxServerInstance()
        let name = local.model
        Task.detached { await server.warmUp(model: name) }
    }

    /// 登録したローカルのモデルを足す(左下の選択肢にも出す)
    func addLocalModel(_ local: LocalModel) {
        settings.localModels.append(local)
        if var ids = settings.enabledModelIDs, !ids.contains(local.choiceID) {
            ids.append(local.choiceID)
            settings.enabledModelIDs = ids
        }
        registerModels()
    }

    /// 登録を消す。選んでいたら既定のモデルに戻す
    func removeLocalModel(_ id: String) {
        guard let local = settings.localModels.first(where: { $0.id == id }) else { return }
        settings.localModels.removeAll { $0.id == id }
        if let ids = settings.enabledModelIDs { settings.enabledModelIDs = ids.filter { $0 != local.choiceID } }
        if settings.modelID == local.choiceID { settings.modelID = ModelChoice.defaultID }
        registerModels()
    }

    /// CLI から取った一覧と登録したローカルを、find が引けるように覚えさせる
    private func registerModels() {
        ModelChoice.register(allModels)
    }

    /// 画像を訳すときのモデル(選んだモデルが画像を読めなければ imageFallback)
    var imageModel: ModelChoice { ModelChoice.forImage(selected: settings.model, fallback: imageFallback) }

    /// 選んだモデルが画像を読めないときに使うモデル。設定で決めていればそれ、自動なら使える CLI のうち左下の並びで上のもの
    var imageFallback: ModelChoice {
        ModelChoice.imageFallback(preferred: settings.imageModelID, ordered: orderedModels, available: isAvailable)
            ?? ModelChoice.find(ModelChoice.defaultID)
    }

    /// 左下の選択肢の並び → 残り
    private var orderedModels: [ModelChoice] {
        let enabled = enabledModelIDs
        let all = allModels
        return enabled.compactMap { id in all.first { $0.id == id } } + all.filter { !enabled.contains($0.id) }
    }

    /// そのモデルを呼べるか(CLI が入っているか。ファイルを見るだけ)
    func isAvailable(_ m: ModelChoice) -> Bool {
        switch m.provider {
        case .claude: return ClaudeCLITranslator.locateExecutable(override: settings.claudePath) != nil
        case .codex: return CodexCLITranslator.locateExecutable(override: settings.codexPath) != nil
        case .local: return m.local != nil
        }
    }

    /// 初めて起動したとき: claude が無く codex だけ入っていれば、既定のモデルを codex にする
    /// (CLI から一覧が取れたら、自動で選んだものが一覧に無ければ選び直す)
    private func chooseInitialModel() {
        guard !settings.modelIDWasStored || autoPickedModel else { return }
        let current = settings.model
        let missing = autoPickedModel && !allModels.contains { $0.id == current.id }
        guard !isAvailable(current) || missing else { return }
        if let m = orderedModels.first(where: { $0.provider != .local && isAvailable($0) }) {
            settings.modelID = m.id
            autoPickedModel = true
        }
    }
    private var autoPickedModel = false

    /// 選べるモデルの全部(CLI から取ったもの + 登録したローカル)
    var allModels: [ModelChoice] { catalog.models + settings.localModels.map(\.choice) }

    // MARK: 追加の質問

    /// この訳で、いま答えを書いている質問があるか
    func isFollowUpRunning(_ entry: HistoryEntry) -> Bool {
        entry.followUps.contains { f in
            switch followUpStates[f.id]?.phase {
            case .waiting?, .streaming?: return true
            default: return false
            }
        }
    }

    /// この訳への質問のうち、数えるもの(答えが出たもの。答えが出ずに失敗したものは数えない)
    func countedFollowUps(_ entry: HistoryEntry) -> Int {
        entry.followUps.filter { f in
            if f.answer.isEmpty { return false }
            if case .failed? = followUpStates[f.id]?.phase { return false }
            return true
        }.count
    }

    /// あと何回質問できるか(前から上限を超えている履歴は 0)
    func remainingFollowUps(_ entry: HistoryEntry) -> Int {
        max(0, InputLimits.maxFollowUps - countedFollowUps(entry))
    }

    /// 質問が上限に達したか(達したら新しい質問は送れない。前のやり取りの表示・書き直しはそのまま)
    func followUpLimitReached(_ entry: HistoryEntry) -> Bool { remainingFollowUps(entry) == 0 }

    /// 「追加で質問する」の欄から送る(⌘↩)
    func submitFollowUp() {
        let q = followUpInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let entry = selectedEntry, !isFollowUpRunning(entry), !followUpLimitReached(entry),
              let i = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        let f = FollowUp(question: q, model: followUpModel(for: entries[i]))
        entries[i].followUps.append(f)
        followUpInput = ""
        runFollowUp(entryID: entry.id, followUpID: f.id)
        persist()
    }

    /// 答えを作り直す(この質問より後のやり取りは消す)
    func retryFollowUp(entryID: UUID, followUpID: UUID) {
        rewriteFollowUp(entryID: entryID, followUpID: followUpID, question: nil)
    }

    /// 質問を書き直してやり直す(この質問より後のやり取りは消す)
    func editFollowUp(entryID: UUID, followUpID: UUID, question: String) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        editingFollowUpID = nil
        guard !q.isEmpty else { return }
        rewriteFollowUp(entryID: entryID, followUpID: followUpID, question: q)
    }

    private func rewriteFollowUp(entryID: UUID, followUpID: UUID, question: String?) {
        guard let i = entries.firstIndex(where: { $0.id == entryID }),
              let k = entries[i].followUps.firstIndex(where: { $0.id == followUpID }) else { return }
        cancelFollowUps(entries[i].followUps[k...].map(\.id))
        entries[i].followUps.removeSubrange((k + 1)...)
        if let question { entries[i].followUps[k].question = question }
        entries[i].followUps[k].answer = ""
        entries[i].followUps[k].model = followUpModel(for: entries[i])
        runFollowUp(entryID: entryID, followUpID: followUpID)
        persist()
    }

    /// この質問から下を消す
    func deleteFollowUps(entryID: UUID, from followUpID: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == entryID }),
              let k = entries[i].followUps.firstIndex(where: { $0.id == followUpID }) else { return }
        cancelFollowUps(entries[i].followUps[k...].map(\.id))
        entries[i].followUps.removeSubrange(k...)
        if let e = editingFollowUpID, !entries[i].followUps.contains(where: { $0.id == e }) { editingFollowUpID = nil }
        persist()
    }

    private func cancelFollowUps(_ ids: [UUID]) {
        for id in ids {
            followUpTasks[id]?.cancel()
            followUpTasks[id] = nil
            followUpStates[id] = nil
        }
    }

    /// 左下で選んだモデル。画像の訳で、そのモデルが画像を読めなければ画像を訳すモデルで
    private func followUpModel(for entry: HistoryEntry) -> String {
        entry.isImage ? imageModel.id : settings.modelID
    }

    private func runFollowUp(entryID: UUID, followUpID: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == entryID }),
              let k = entries[i].followUps.firstIndex(where: { $0.id == followUpID }) else { return }
        let entry = entries[i]
        let f = entry.followUps[k]
        // これまでのやり取りは毎回全部渡す(CLI の会話は残さない)。答えの無いものは外す
        let turns = entry.followUps[..<k].filter { !$0.answer.isEmpty }.map { FollowUpContext.Turn(question: $0.question, answer: $0.answer) }
        var request = TranslationRequest(text: entry.sourceText, source: entry.sourceLanguage.map(Language.named),
                                         target: .named(entry.targetLanguage), mode: .literal, model: f.model,
                                         imagePaths: imageURLs(entry).map(\.path))
        request.followUp = FollowUpContext(outputs: entry.outputs, turns: turns, question: f.question)
        followUpStates[followUpID] = ModeState()
        let translator: Translator
        do {
            translator = try makeTranslator(for: f.model)
        } catch {
            followUpStates[followUpID] = ModeState(phase: .failed(error.localizedDescription))
            return
        }
        followUpTasks[followUpID] = Task { [weak self] in
            do {
                for try await event in translator.translate(request) {
                    guard let self, !Task.isCancelled else { return }
                    self.applyFollowUp(event, entryID: entryID, followUpID: followUpID)
                }
            } catch {
                guard let self, !Task.isCancelled else { return }
                var st = self.followUpStates[followUpID] ?? ModeState()
                st.phase = .failed(error.localizedDescription)
                self.followUpStates[followUpID] = st
            }
        }
    }

    private func applyFollowUp(_ event: TranslationEvent, entryID: UUID, followUpID: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == entryID }),
              let k = entries[i].followUps.firstIndex(where: { $0.id == followUpID }) else { return }
        var st = followUpStates[followUpID] ?? ModeState()
        switch event {
        case .delta(let s):
            if st.firstTokenAfter == nil { st.firstTokenAfter = Date().timeIntervalSince(st.startedAt) }
            st.phase = .streaming
            entries[i].followUps[k].answer += s
        case .completed(let s):
            st.phase = .done
            st.elapsed = Date().timeIntervalSince(st.startedAt)
            entries[i].followUps[k].answer = s
            persist()
        }
        followUpStates[followUpID] = st
        // 上限に達したら質問の欄は案内に替わるので、フォーカスを外しておく
        if case .done = st.phase, followUpLimitReached(entries[i]) { followUpFocused = false }
    }

    // MARK: モデルの一覧

    /// 左下の選択肢に出すモデル(設定でチェックしたもの。今選んでいるものは外していても出す)
    var pickerModels: [ModelChoice] {
        let enabled = Set(enabledModelIDs)
        var list = allModels.filter { enabled.contains($0.id) }
        if !list.contains(where: { $0.id == settings.modelID }) { list.insert(settings.model, at: 0) }
        return list
    }

    var enabledModelIDs: [String] { settings.enabledModelIDs ?? ModelCatalog.defaultEnabled(allModels) }

    func setModel(_ id: String, enabled: Bool) {
        var ids = enabledModelIDs.filter { id != $0 }
        if enabled { ids.append(id) }
        settings.enabledModelIDs = ids
    }

    /// まだ設定で見ていないモデル(新しく出たもの)。初めて取ったときは全部見たことにする
    var newModelIDs: [String] {
        guard !settings.seenModelIDs.isEmpty else { return [] }
        let seen = Set(settings.seenModelIDs)
        return catalog.models.map(\.id).filter { !seen.contains($0) }
    }

    func markModelsSeen() {
        settings.seenModelIDs = catalog.models.map(\.id)
    }

    /// claude と codex の CLI からモデルの一覧を取り直す(起動時と設定を開いたとき。裏で、モデルは呼ばない)。
    /// 取れなかった方は前回の一覧のまま
    func refreshModels() {
        guard !refreshingModels else { return }
        refreshingModels = true
        refreshGeneration += 1
        let generation = refreshGeneration
        let claudeExe = ClaudeCLITranslator.locateExecutable(override: settings.claudePath)
        let codexExe = CodexCLITranslator.locateExecutable(override: settings.codexPath)
        Task {
            async let claude = Self.fetch { guard let claudeExe else { throw TranslatorError.executableNotFound("claude") }; return try await ModelCatalog.fetchClaude(executable: claudeExe) }
            async let codex = Self.fetch { guard let codexExe else { throw TranslatorError.executableNotFound("codex") }; return try await ModelCatalog.fetchCodex(executable: codexExe) }
            let (c, x) = await (claude, codex)
            applyCatalog(claude: c, codex: x)
            refreshingModels = false
        }
        // 念のため: どんなことがあっても 15 秒でクルクルは止める(取得はそれぞれ 10 秒で時間切れ)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            if self?.refreshGeneration == generation { self?.refreshingModels = false }
        }
    }

    private nonisolated static func fetch(_ body: @Sendable () async throws -> [ModelChoice]) async -> Result<[ModelChoice], Error> {
        do { return .success(try await body()) } catch { return .failure(error) }
    }

    func applyCatalog(claude: Result<[ModelChoice], Error>, codex: Result<[ModelChoice], Error>) {
        var next = catalog
        func part(_ p: ModelChoice.Provider, _ r: Result<[ModelChoice], Error>, _ src: inout ModelCatalogSnapshot.Source) -> [ModelChoice] {
            switch r {
            case .success(let list) where !list.isEmpty:
                src = .init(fetchedAt: Date(), error: nil)
                return list
            case .success:
                src.error = L("一覧が空でした")
            case .failure(let e):
                src.error = (e as? LocalizedError)?.errorDescription ?? "\(e)"
            }
            let old = catalog.models.filter { $0.provider == p }
            return old.isEmpty ? ModelChoice.builtIn.filter { $0.provider == p } : old
        }
        let claudeList = part(.claude, claude, &next.claude)
        let codexList = part(.codex, codex, &next.codex)
        next.models = claudeList + codexList
        // 初めて取れたとき: そのときの一覧を「見たことがある」にする(全部に「新しい」が付かないように)
        if settings.seenModelIDs.isEmpty, next.claude.fetchedAt != nil || next.codex.fetchedAt != nil {
            settings.seenModelIDs = next.models.map(\.id)
        }
        if next != catalog {
            catalog = next
            settings.savedCatalog = next
            chooseInitialModel()
        }
    }

    // MARK: ショートカット

    /// 設定のショートカットを登録し直す
    func registerHotKeys() {
        let center = HotKeyCenter.shared
        hotKeyRegistered = center.register(settings.quickTrigger.usesShortcut ? settings.hotKey : nil, for: .translate)
        openHotKeyRegistered = center.register(settings.openHotKey, for: .openWindow)
        imageHotKeyRegistered = center.register(settings.imageHotKey, for: .imageTranslate)
    }

    func shutdown() {
        mlxServer?.stop()
    }
}

/// ドロップの読み込み結果を落とした順に集める(読み込みは別々のスレッドで終わる)
private final class DropCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var found: [URL?]
    private var temporary: [URL] = []
    init(count: Int) { found = Array(repeating: nil, count: count) }
    func set(_ k: Int, _ url: URL, temporary isTemp: Bool = false) {
        lock.lock(); defer { lock.unlock() }
        found[k] = url
        if isTemp { temporary.append(url) }
    }
    func result() -> ([URL], [URL]) {
        lock.lock(); defer { lock.unlock() }
        return (found.compactMap { $0 }, temporary)
    }
}
