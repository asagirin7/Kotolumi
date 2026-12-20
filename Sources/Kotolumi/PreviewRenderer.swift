import AppKit
import SwiftUI
import Combine
import UniformTypeIdentifiers
import TranslateCore

/// 見た目の確かめ用。見本のデータで画面を描き、PNG に書き出す(窓は画面に出さない)。
@MainActor
enum PreviewRenderer {
    static let sampleSource = """
    Your notes now sync across devices. Changes you make on one Mac appear on the others within a few seconds. If two devices edit the same note while offline, both versions are kept so nothing is lost.
    """
    static let sampleLiteral = """
    メモがデバイス間で同期されるようになりました。ある Mac で加えた変更は、数秒以内にほかの Mac にも反映されます。オフラインの間に 2 台のデバイスで同じメモを編集した場合は、両方の版が残るので、何も失われません。
    """
    static let samplePlain = """
    メモが、持っている Mac のあいだで自動でそろうようになった、というお知らせです。

    ### 変わったこと
    - **すぐ反映。** 1 台で書き換えると、数秒でほかの Mac にも出る。
    - **消えない。** ネットにつながっていない間に 2 台で同じメモを直しても、両方とも残る。

    ### 気をつけること
    - **あとで選ぶ。** 両方残ったときは、どちらを使うかを自分で決める。
    """

    /// いま描いている外観
    static var dark = true
    static var suffix = ""

    static func renderAll(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for d in [true, false] {
            dark = d
            suffix = d ? "" : "-light"
            renderSet(to: dir)
        }
    }

    static func renderSet(to dir: URL) {
        let size = CGSize(width: 1000, height: 680)

        // 1. 訳し終えたところ(翻訳タブ)
        let done = makeModel(trusted: true)
        render(main(done), size: size, to: dir.appendingPathComponent("main-literal\(suffix).png"))

        // 2. わかりやすくタブ(コピーを押した後)
        done.tab = .plain
        done.previewCopied = true
        render(main(done), size: CGSize(width: 1000, height: 900), to: dir.appendingPathComponent("main-plain\(suffix).png"))
        done.previewCopied = false

        // 2b. わかりやすくタブを流している途中(太字が閉じていない)
        let mid = makeModel(trusted: true)
        mid.tab = .plain
        if let id = mid.entries.first?.id {
            // 太字が閉じていない途中(見本の文が変わっても落ちないよう、無ければ半分で切る)
            let cut = samplePlain.range(of: "**消えない")?.upperBound
                ?? samplePlain.index(samplePlain.startIndex, offsetBy: samplePlain.count / 2)
            mid.entries[0].outputs["plain"] = String(samplePlain[..<cut])
            mid.states[id] = [.literal: ModeState(phase: .done, elapsed: 1.8), .plain: ModeState(phase: .streaming)]
        }
        render(main(mid), size: CGSize(width: 1000, height: 820), to: dir.appendingPathComponent("main-plain-streaming\(suffix).png"))

        // 2c. 原文を全部出したところ
        let expanded = makeModel(trusted: true)
        expanded.sourceExpanded = true
        render(main(expanded), size: size, to: dir.appendingPathComponent("main-expanded\(suffix).png"))

        // 3. 訳している途中
        let streaming = makeModel(trusted: true)
        if let id = streaming.entries.first?.id, let i = streaming.entries.firstIndex(where: { $0.id == id }) {
            streaming.entries[i].outputs = ["literal": String(sampleLiteral.prefix(46))]
            streaming.states[id] = [.literal: ModeState(phase: .streaming)]
        }
        render(main(streaming), size: size, to: dir.appendingPathComponent("main-streaming\(suffix).png"))

        // 3b. 訳の最初の文字を待っているところ(カードは出さない)
        let waiting = makeModel(trusted: true)
        if let id = waiting.entries.first?.id {
            waiting.entries[0].outputs = [:]
            waiting.states[id] = [.literal: ModeState(phase: .waiting)]
        }
        render(main(waiting), size: size, to: dir.appendingPathComponent("main-waiting\(suffix).png"))

        // 3c. わかりやすく を押した直後(まだ文字が無い)
        let asked = makeModel(trusted: true)
        asked.tab = .plain
        if let id = asked.entries.first?.id {
            asked.entries[0].outputs = ["literal": sampleLiteral]
            asked.states[id] = [.literal: ModeState(phase: .done, elapsed: 1.8), .plain: ModeState(phase: .waiting)]
        }
        render(main(asked), size: size, to: dir.appendingPathComponent("main-plain-asked\(suffix).png"))
        // 3d. 光が枠に沿って回るところを数コマ
        for (n, phase) in [0.0, 0.25, 0.5, 0.75].enumerated() {
            render(main(asked, glow: phase), size: size, to: dir.appendingPathComponent("glow-\(n)\(suffix).png"))
        }

        // 4. はじめて開いたとき(許可がまだ・履歴なし)
        let empty = AppModel(settings: previewSettings(), store: nil)
        empty.accessibilityTrusted = false
        render(main(empty), size: size, to: dir.appendingPathComponent("main-empty\(suffix).png"))

        // 4b. 履歴の行: ピン留めとマウスを乗せた行
        let pins = makeModel(trusted: true)
        pins.entries[3].pinned = true
        pins.entries[5].pinned = true
        pins.previewHoverID = pins.entries[2].id
        pins.input = "複数行の入力の例です。\nEnter で改行し、⌘↩ で翻訳します。"
        render(main(pins), size: size, to: dir.appendingPathComponent("main-pins\(suffix).png"))

        // 4c. 入力欄に何行も書いたところ(下のカードの上に重なって伸びる)
        let multi = makeModel(trusted: true)
        multi.input = "1 行目: Enter で改行できます。\n2 行目\n3 行目\n4 行目: ⌘↩ で翻訳します。\n5 行目"
        render(main(multi), size: size, to: dir.appendingPathComponent("main-input-multiline\(suffix).png"))

        // 4c'. 長い日本語を貼ったところ(欄の幅いっぱいで折り返し、左上から詰まる)。狭い窓と広い窓で
        let long = makeModel(trusted: true)
        long.input = String(repeating: "本日は晴天なり。来週から出張で大阪に行き、そのあと東京に戻って会議に出ます。資料は前日までに共有してください。", count: 3)
        render(main(long), size: size, to: dir.appendingPathComponent("main-input-long\(suffix).png"))
        render(main(long), size: CGSize(width: 800, height: 600), to: dir.appendingPathComponent("main-input-long-narrow\(suffix).png"))

        // 4d. 画像を訳したところ(小さい画像と、縦に長い画像のたたんだ / 広げた状態)
        for (kind, tall) in [("small", false), ("tall", true)] {
            let img = makeModel(trusted: true)
            guard let file = makeSampleImage(in: img.imagesDirectory, tall: tall) else { continue }
            let e = HistoryEntry(sourceText: "", sourceLanguage: nil, targetLanguage: "ja", model: "haiku",
                                 outputs: ["literal": "開発者向けの新機能\n\nこのアップデートでは、ビルドが速くなり、エラーの表示がわかりやすくなりました。設定から試せます。"],
                                 imageFile: file)
            img.entries.insert(e, at: 0)
            img.selectedID = e.id
            img.states[e.id] = [.literal: ModeState(phase: .done, firstTokenAfter: 4.2, elapsed: 5.5)]
            // 画像を読めないローカルを選んでいても、画像は既定のモデルで訳す
            let textOnly = LocalModel(id: "sample", name: "手元のモデル", kind: .mlx, model: "~/models/my-model")
            img.addLocalModel(textOnly)
            img.settings.modelID = textOnly.choiceID
            render(main(img), size: CGSize(width: 1000, height: 760), to: dir.appendingPathComponent("main-image-\(kind)\(suffix).png"))
            if tall {
                img.sourceExpanded = true
                render(main(img), size: CGSize(width: 1000, height: 1300), to: dir.appendingPathComponent("main-image-tall-expanded\(suffix).png"))
            }
        }

        // 4f. 入力欄に画像を 3 枚添え、補足を書いたところ
        do {
            let att = makeModel(trusted: true)
            let imgDir = att.imagesDirectory
            let files = [makeSampleImage(in: imgDir, tall: false), makeSampleImage(in: imgDir, tall: true), makeSampleImage(in: imgDir, tall: false, wide: true)].compactMap { $0 }
            att.addAttachments(files.map { imgDir.appendingPathComponent($0) })
            att.input = "表の見出しだけでいい"
            att.notice = nil
            render(main(att), size: CGSize(width: 1000, height: 560), to: dir.appendingPathComponent("main-input-attachments\(suffix).png"))
            // 2 枚と補足を送ったあとの原文のカード
            let multi = makeModel(trusted: true)
            let e = HistoryEntry(sourceText: "表の見出しだけでいい", sourceLanguage: nil, targetLanguage: "ja", model: "haiku",
                                 outputs: ["literal": "開発者向けの新機能\n\nビルドが速くなりました。"], imageFiles: [files[0], files[2]])
            multi.entries.insert(e, at: 0)
            multi.selectedID = e.id
            multi.states[e.id] = [.literal: ModeState(phase: .done, firstTokenAfter: 3.1, elapsed: 4.0)]
            render(main(multi), size: CGSize(width: 1000, height: 900), to: dir.appendingPathComponent("main-image-multi\(suffix).png"))
        }

        // 4e. 横に長い画像(元は幅 900pt)を、狭い窓と広い窓で。狭いと幅に合わせて縮み、広いと元の大きさに戻る
        do {
            let img = makeModel(trusted: true)
            if let file = makeSampleImage(in: img.imagesDirectory, tall: false, wide: true) {
                let e = HistoryEntry(sourceText: "", sourceLanguage: nil, targetLanguage: "ja", model: "haiku",
                                     outputs: ["literal": "このアップデートでは、ビルドが速くなり、エラーの表示がわかりやすくなりました。"],
                                     imageFile: file)
                img.entries.insert(e, at: 0)
                img.selectedID = e.id
                img.states[e.id] = [.literal: ModeState(phase: .done, firstTokenAfter: 2.7, elapsed: 3.8)]
                render(main(img), size: CGSize(width: 1000, height: 600), to: dir.appendingPathComponent("main-image-wide-narrow\(suffix).png"))
                render(main(img), size: CGSize(width: 1500, height: 600), to: dir.appendingPathComponent("main-image-wide-wide\(suffix).png"))
            }
        }
        // 4d. 入力欄: 書いていないとき(1 行)と、押して書いているとき(2 行)
        let focused = makeModel(trusted: true)
        focused.inputFocused = true
        render(main(focused), size: CGSize(width: 1000, height: 420), to: dir.appendingPathComponent("main-input-focused\(suffix).png"))
        let unfocused = makeModel(trusted: true)
        render(main(unfocused), size: CGSize(width: 1000, height: 420), to: dir.appendingPathComponent("main-input-compact\(suffix).png"))

        // 4e. スクロールして、入力欄の下にカードが来たところ(入力欄の後ろに箱が無く、角丸の外にカードが透けて見える)
        let over = makeModel(trusted: true)
        over.previewScrollY = 70
        render(main(over), size: CGSize(width: 1000, height: 420), to: dir.appendingPathComponent("main-input-overlap\(suffix).png"))
        over.inputFocused = true
        render(main(over), size: CGSize(width: 1000, height: 420), to: dir.appendingPathComponent("main-input-overlap-focused\(suffix).png"))

        // 4f. 訳の後の追加の質問(答え 1 つ目・2 つ目は書いている途中)。カードをずらして下の方を見せる
        let fu = makeModel(trusted: true)
        let fid1 = UUID(), fid2 = UUID()
        fu.entries[0].followUps = [
            FollowUp(id: fid1, question: "sync はここではどういう意味？", answer: "ここでの **sync** は、複数のデバイスの中身を同じにそろえることです。\n\n- **自動。** 自分で送らなくてもそろう\n- **双方向。** どの Mac で直しても、ほかに伝わる\n\n日本語では「同期」と訳すことが多いです。", model: "haiku"),
            FollowUp(id: fid2, question: "なるほどね。\nもっと短く言い換えると？", answer: "どの Mac でも同じメモが見られる、ということ", model: "haiku"),
        ]
        fu.followUpStates[fid1] = ModeState(phase: .done)
        fu.followUpStates[fid2] = ModeState(phase: .streaming)
        fu.previewHoverID = fid1
        fu.previewScrollY = 640
        render(main(fu), size: CGSize(width: 1000, height: 760), to: dir.appendingPathComponent("main-followup\(suffix).png"))
        // 質問の「その他」の一覧: 乗せて流し切った形(文字の頭が切れないか)。狭い窓・長い英語の項目でも
        DropdownPreview.openKey = "followUpMore"
        DropdownPreview.followUpTarget = fid1
        DropdownPreview.highlight = 0
        FadeMetrics.previewProgress = 1
        for (name, w, extra) in [("", 1000.0, false), ("-narrow", 560.0, false), ("-long", 1000.0, true), ("-long-narrow", 560.0, true)] {
            DropdownPreview.extraItems = extra
                ? [.divider("x"), .item("Delete this question and everything below it", destructive: true) {}, .item("Copy as Markdown with the original text") {}]
                : []
            render(main(fu), size: CGSize(width: w, height: 760), to: dir.appendingPathComponent("popup-followup\(name)\(suffix).png"))
        }
        DropdownPreview.openKey = nil; DropdownPreview.followUpTarget = nil; DropdownPreview.highlight = nil
        DropdownPreview.extraItems = []; FadeMetrics.previewProgress = nil
        // 左下のモデルのボタン: 右端に付く。長い名前は省略する(狭い窓と広い窓)
        let longName = makeModel(trusted: true)
        longName.settings.modelID = "codex:gpt-6.3-astra-extra-long-preview-model"
        render(main(longName), size: CGSize(width: 760, height: 460), to: dir.appendingPathComponent("main-model-long\(suffix).png"))
        let shortName = makeModel(trusted: true)
        render(main(shortName), size: CGSize(width: 1300, height: 460), to: dir.appendingPathComponent("main-model-wide\(suffix).png"))
        // 入れ替える前(言語が上・モデルが左下の右端)
        SidebarView.languageAtBottom = false
        render(main(shortName), size: CGSize(width: 1000, height: 460), to: dir.appendingPathComponent("main-sidebar-before\(suffix).png"))
        render(main(longName), size: CGSize(width: 760, height: 460), to: dir.appendingPathComponent("main-model-long-before\(suffix).png"))
        SidebarView.languageAtBottom = true
        render(main(shortName), size: CGSize(width: 1000, height: 460), to: dir.appendingPathComponent("main-sidebar-after\(suffix).png"))

        // 自分の質問にマウスを乗せたところ(コピー / 編集 / …)
        fu.previewScrollY = 470
        render(main(fu), size: CGSize(width: 1000, height: 560), to: dir.appendingPathComponent("main-followup-hover\(suffix).png"))
        fu.previewScrollY = 640
        // 答え終えたところ・書き直しているところ
        fu.followUpStates[fid2] = ModeState(phase: .done)
        fu.previewHoverID = nil
        fu.editingFollowUpID = fid2
        fu.followUpInput = ""
        render(main(fu), size: CGSize(width: 1000, height: 760), to: dir.appendingPathComponent("main-followup-edit\(suffix).png"))

        // 5. 設定
        let s = makeModel(trusted: true)
        // CLI から取れた一覧の見本(codex の一番上は前回に無かった=新しい)
        let claude = ModelCatalog.parseClaude([
            ["value": "opus", "resolvedModel": "claude-opus-5-5", "description": "Opus 5.5 · x"],
            ["value": "fable", "resolvedModel": "claude-fable-5-2", "description": "Fable 5.2 · x"],
            ["value": "sonnet", "resolvedModel": "claude-sonnet-5-5", "description": "Sonnet 5.5 · x"],
            ["value": "haiku", "resolvedModel": "claude-haiku-5-5", "description": "Haiku 5.5 · x"],
        ])
        let codex = ModelCatalog.parseCodex(["gpt-6.3-astra:GPT-6.3-Astra", "gpt-6.2-sol:GPT-6.2-Sol", "gpt-6.1-terra:GPT-6.1 Terra", "gpt-6-luna:GPT-6-Luna"].map {
            let p = $0.split(separator: ":"); return ["model": String(p[0]), "displayName": String(p[1])]
        })
        s.catalog = ModelCatalogSnapshot(models: claude + codex,
                                         claude: .init(fetchedAt: Date()), codex: .init(fetchedAt: Date()))
        s.settings.seenModelIDs = s.catalog.models.map(\.id).filter { $0 != "codex:gpt-6.3-astra" }
        let mine = LocalModel(id: "sample", name: "手元のモデル", kind: .mlx, model: "~/models/my-model")
        s.addLocalModel(mine)
        s.settings.modelID = mine.choiceID
        s.settings.openHotKey = nil
        render(SettingsView(scrolls: false).environmentObject(s.settings).environmentObject(s), size: CGSize(width: 660, height: 900), to: dir.appendingPathComponent("settings\(suffix).png"), fit: true)
        s.settings.quickTrigger = .both
        s.settings.modelID = "codex:gpt-6-luna"
        s.settings.openHotKey = HotKeyCombo(keyCode: 38, carbonModifiers: UInt32(1 << 8 | 1 << 12), keyLabel: "J")
        render(SettingsView(scrolls: false).environmentObject(s.settings).environmentObject(s), size: CGSize(width: 660, height: 900), to: dir.appendingPathComponent("settings-both\(suffix).png"), fit: true)
        // 狭くしても、ショートカットのキーが切れない
        s.settings.quickTrigger = .shortcut
        render(SettingsView(scrolls: false, width: 480).environmentObject(s.settings).environmentObject(s), size: CGSize(width: 480, height: 900), to: dir.appendingPathComponent("settings-narrow\(suffix).png"), fit: true)
        // モデルの一覧は、はじめはたたんである。Codex を広げた形も描く
        ModelListCard.initialExpanded = [.codex]
        render(SettingsView(scrolls: false).environmentObject(s.settings).environmentObject(s), size: CGSize(width: 660, height: 900), to: dir.appendingPathComponent("settings-models-open\(suffix).png"), fit: true)
        // ローカルモデルの登録: 2 つ登録済みで、3 つ目を書いているところ / 何も登録していないところ
        s.addLocalModel(LocalModel(id: "srv", name: "LM Studio", kind: .server, model: "", url: "http://127.0.0.1:1234/v1", images: true))
        ModelListCard.initialExpanded = [.local]
        ModelListCard.initialDraft = LocalModel(name: "翻訳用", kind: .mlx, model: "org/model-name")
        render(SettingsView(scrolls: false).environmentObject(s.settings).environmentObject(s), size: CGSize(width: 660, height: 900), to: dir.appendingPathComponent("settings-local-add\(suffix).png"), fit: true)
        ModelListCard.initialDraft = LocalModel(name: "", kind: .server, model: "", url: "")
        render(SettingsView(scrolls: false).environmentObject(s.settings).environmentObject(s), size: CGSize(width: 660, height: 900), to: dir.appendingPathComponent("settings-local-add-server\(suffix).png"), fit: true)
        // claude が入っていない人: 画像を訳すモデルの自動は codex になる
        s.settings.claudePath = "/nonexistent/claude"
        ModelListCard.initialDraft = LocalModel(name: "", kind: .mlx, model: "")
        render(SettingsView(scrolls: false).environmentObject(s.settings).environmentObject(s), size: CGSize(width: 660, height: 900), to: dir.appendingPathComponent("settings-image-codex-only\(suffix).png"), fit: true)
        s.settings.claudePath = ""
        ModelListCard.initialDraft = nil
        let fresh = AppModel(settings: previewSettings(), store: nil)
        fresh.catalog = s.catalog
        render(SettingsView(scrolls: false).environmentObject(fresh.settings).environmentObject(fresh), size: CGSize(width: 660, height: 900), to: dir.appendingPathComponent("settings-local-empty\(suffix).png"), fit: true)
        ModelListCard.initialExpanded = []

        // 独自のプルダウン(設定の外観・送るキー、左下のモデル・言語)と説明の吹き出し
        for key in ["appearance", "sendKey", "quickTrigger", "retention"] {
            DropdownPreview.openKey = key
            render(SettingsView(scrolls: false).environmentObject(s.settings).environmentObject(s).floatLayer(), size: CGSize(width: 660, height: 900),
                   to: dir.appendingPathComponent("popup-\(key)\(suffix).png"), fit: true)
        }
        DropdownPreview.openKey = nil
        LoginItem.previewStatus = .requiresApproval
        render(SettingsView(scrolls: false, width: 480).environmentObject(s.settings).environmentObject(s).floatLayer(), size: CGSize(width: 480, height: 900),
               to: dir.appendingPathComponent("settings-narrow-login\(suffix).png"), fit: true)
        LoginItem.previewStatus = nil
        // 設定の画面全体: 本人の窓と同じ幅(660)と狭い幅で、本人と同じ長いショートカット(⌃⌥⇧⌘H)にして描く
        let keep = s.settings.hotKey
        s.settings.hotKey = HotKeyCombo(keyCode: 4, carbonModifiers: UInt32(4096 | 2048 | 512 | 256), keyLabel: "H")
        for w in [660.0, 520.0] {
            render(SettingsView(scrolls: false, width: w).environmentObject(s.settings).environmentObject(s).floatLayer(), size: CGSize(width: w, height: 900),
                   to: dir.appendingPathComponent("settings-full-\(Int(w))\(suffix).png"), fit: true)
        }
        s.settings.hotKey = keep
        let side = makeModel(trusted: true)
        for key in ["model", "target"] {
            DropdownPreview.openKey = key
            render(main(side), size: CGSize(width: 1000, height: 680), to: dir.appendingPathComponent("popup-\(key)\(suffix).png"))
        }
        DropdownPreview.openKey = nil
        // 設定を窓の中に重ねて開いたところ(後ろは薄い幕)
        let settingsOpen = makeModel(trusted: true)
        settingsOpen.showingSettings = true
        render(main(settingsOpen), size: CGSize(width: 1000, height: 680), to: dir.appendingPathComponent("main-settings-overlay\(suffix).png"))
        for (name, text) in [("send", "翻訳"), ("copy", "訳をコピー"), ("retry", "訳し直す")] {
            TipPreview.text = text
            let tipModel = makeModel(trusted: true)
            tipModel.tab = .plain
            render(main(tipModel), size: CGSize(width: 1000, height: 900), to: dir.appendingPathComponent("tip-\(name)\(suffix).png"))
        }
        TipPreview.text = nil
        // 履歴の長い題: ホバーで出たピン・削除の手前でフェード、滑らせている途中、末尾で止まったところ
        let hov = makeModel(trusted: true)
        if let long = hov.sidebarEntries.first(where: { !$0.pinned && $0.title.count > 28 && $0.id != hov.selectedID }) {
            hov.previewHoverID = long.id
            for (name, p) in [("0", 0.0), ("50", 0.5), ("100", 1.0)] as [(String, CGFloat)] {
                FadeMetrics.previewProgress = p
                render(main(hov), size: CGSize(width: 1000, height: 680), to: dir.appendingPathComponent("history-hover-\(name)\(suffix).png"))
            }
            FadeMetrics.previewProgress = nil
        }
        // ピン留めの行: ピンの印も題と一緒に流れる
        if let pinned = hov.sidebarEntries.first(where: { $0.pinned }) {
            hov.previewHoverID = pinned.id
            for (name, p) in [("50", 0.5), ("100", 1.0)] as [(String, CGFloat)] {
                FadeMetrics.previewProgress = p
                render(main(hov), size: CGSize(width: 1000, height: 680), to: dir.appendingPathComponent("history-hover-pin-\(name)\(suffix).png"))
            }
            FadeMetrics.previewProgress = nil
        }
        // 訳し終えたときの変形: 虹色の枠 → 紫の下線(選んでいるタブを進みごとに止めて描く)
        let morphModel = makeModel(trusted: true)
        for p in [0.0, 0.2, 0.4, 0.6, 0.8, 1.0] {
            TabMorphPreview.progress = p
            render(main(morphModel, glow: 0.3), size: CGSize(width: 1000, height: 680), to: dir.appendingPathComponent("tab-morph-\(Int(p * 100))\(suffix).png"))
        }
        TabMorphPreview.progress = nil
        render(SendIconSheet(), size: CGSize(width: 760, height: 420), to: dir.appendingPathComponent("send-icons\(suffix).png"), fit: true)
    }

    /// 本物のモデルで追加の質問を 2 回続けて送り、答えと時間を書き出す(画面は出さない)。2 回目は 1 回目を覚えているかを見る
    static func followUpTest(to output: String, models: [String]) {
        var out = ""
        for modelID in models {
            let model = AppModel(settings: previewSettings(), store: nil)
            model.settings.modelID = modelID
            model.entries = [HistoryEntry(sourceText: "The quick brown fox jumps over the lazy dog.", sourceLanguage: "en", targetLanguage: "ja", model: modelID,
                                          outputs: ["literal": "素早い茶色のキツネがのろまな犬を飛び越える。"])]
            model.selectedID = model.entries[0].id
            for q in ["この文は何のために使われる文？一言で。", "さっきの答えを英語で言うと？"] {
                model.followUpInput = q
                let t = Date()
                model.submitFollowUp()
                while model.isFollowUpRunning(model.entries[0]), Date().timeIntervalSince(t) < 90 {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                }
                let f = model.entries[0].followUps.last!
                let st = model.followUpStates[f.id]
                out += "[\(modelID)] Q: \(q)\n  最初の文字 \(st?.firstTokenAfter.map { String(format: "%.2f", $0) } ?? "-")s 全体 \(String(format: "%.2f", Date().timeIntervalSince(t)))s 状態 \(String(describing: st?.phase))\n  A: \(f.answer.replacingOccurrences(of: "\n", with: " / "))\n"
            }
        }
        try? out.write(toFile: output, atomically: true, encoding: .utf8)
        print(out)
    }

    /// 同じ原文をもう一度訳そうとしたら、前の履歴を出すか(モデルは呼ばない)
    static func sameSourceTest() -> String {
        let model = makeModel(trusted: true)
        let old = model.entries[3]
        let fid = UUID()
        model.entries[3].followUps = [FollowUp(id: fid, question: "q", answer: "a", model: "haiku")]
        model.entries[3].outputs["plain"] = "わかりやすく"
        model.entries[5].pinned = true
        let count = model.entries.count
        model.settings.modelID = "codex:gpt-6-luna"   // モデルが違っても前の結果を出す
        model.translate("  \(old.sourceText)\n\n")
        let now = model.entries.first { $0.id == old.id }!
        let order = model.sidebarEntries.map(\.id)
        let ok = model.entries.count == count && model.selectedID == old.id && now.createdAt > old.createdAt
            && order.first == model.entries.first { $0.pinned }?.id && order[1] == old.id
            && now.followUps.first?.id == fid && now.output(.plain) == "わかりやすく" && model.state(old.id, .literal) == nil
        return "\(ok ? "OK" : "NG") 同じ原文: 新しく訳さない=\(model.entries.count == count && model.state(old.id, .literal) == nil) その履歴を選ぶ=\(model.selectedID == old.id) ピン留めの下の一番上=\(order[1] == old.id) 日時を今に=\(now.createdAt > old.createdAt) やり取りとわかりやすくが残る=\(now.followUps.first?.id == fid && now.output(.plain) == "わかりやすく")"
    }

    /// CLI からモデルの一覧を取って書き出す(画面は出さない)
    static func modelsTest(to output: String) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "qt-models-test")!)
        var out = ""
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for (name, exe, fetch) in [
                ("claude", ClaudeCLITranslator.locateExecutable(override: nil), { (u: URL) in try await ModelCatalog.fetchClaude(executable: u) }),
                ("codex", CodexCLITranslator.locateExecutable(override: nil), { (u: URL) in try await ModelCatalog.fetchCodex(executable: u) }),
            ] as [(String, URL?, (URL) async throws -> [ModelChoice])] {
                let t = Date()
                do {
                    guard let exe else { throw TranslatorError.executableNotFound(name) }
                    let list = try await fetch(exe)
                    out += "\(name) (\(exe.path)) \(String(format: "%.2f", Date().timeIntervalSince(t)))s\n"
                    for m in list { out += "  \(m.id)\t\(m.name)\t\(m.resolved ?? "")\timages=\(m.supportsImages)\n" }
                } catch {
                    out += "\(name) FAILED: \(error)\n"
                }
            }
            // 返らない CLI(何も書かずに 60 秒眠る)で、時間切れが効いて 3 秒ほどで戻るか
            let hang = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("qt-hang.sh")
            try? "#!/bin/sh\nsleep 60\n".write(to: hang, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hang.path)
            let t = Date()
            do {
                _ = try await ModelCatalog.fetchCodex(executable: hang, timeout: 3)
                out += "返らない CLI: なぜか返った\n"
            } catch {
                out += "返らない CLI(時間切れ 3 秒): \(String(format: "%.2f", Date().timeIntervalSince(t)))s で戻った — \(error.localizedDescription)\n"
            }
            done.signal()
        }
        while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        _ = settings
        try? out.write(toFile: output, atomically: true, encoding: .utf8)
        print(out)
    }

    /// 画像翻訳の見本の画像(英語の文を描いた PNG を Retina の 2 倍で撮ったもの)
    static func makeSampleImage(in dir: URL, tall: Bool, wide: Bool = false) -> String? {
        let width: CGFloat = wide ? 900 : tall ? 560 : 380
        let body = wide
            ? ["This update makes builds faster and error messages easier to read. Try it from Settings, or read the release notes for details."]
            : tall
            ? Array(repeating: "This update makes builds faster and error messages easier to read. Try it from Settings.", count: 9)
            : ["Builds are faster now."]
        let view = VStack(alignment: .leading, spacing: 10) {
            Text("New for developers").font(.system(size: 22, weight: .bold))
            ForEach(Array(body.enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Color.black.opacity(0.85))
        .padding(20)
        .frame(width: width, alignment: .leading)
        .background(Color.white)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tag = wide ? "wide" : tall ? "tall" : "small"
        let tmp = dir.appendingPathComponent("sample-src-\(tag).png")
        let saveDark = dark
        dark = false
        render(view, size: CGSize(width: width, height: 100), to: tmp, fit: true)
        dark = saveDark
        let name = "sample-\(tag).jpg"
        guard AppModel.writeDownscaled(from: tmp, to: dir.appendingPathComponent(name), maxPixel: 1600) else { return nil }
        return name
    }

    static func previewSettings() -> AppSettings {
        let defaults = UserDefaults(suiteName: "KotolumiPreview-\(UUID().uuidString)")!
        return AppSettings(defaults: defaults)
    }

    /// 開発用: 画面に出さない窓に入力欄を置き、長い日本語を入れて窓の幅を変え、文字の面と欄の大きさを測る
    static func inputLayoutTest(to output: String) {
        var lines: [String] = []
        defer { try? lines.joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8) }
        let model = makeModel(trusted: true)
        model.windowHeight = 731
        let root = VStack(spacing: 0) {
            InputBar().padding(.horizontal, 24)
            Spacer(minLength: 0)
        }
        .environmentObject(model).environmentObject(model.settings)
        let host = NSHostingView(rootView: root)
        let win = NSWindow(contentRect: NSRect(x: -4000, y: 0, width: 1200, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        func settle() {
            for _ in 0..<8 {
                host.layoutSubtreeIfNeeded()
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
        }
        func find(_ v: NSView) -> GrowingScrollView? {
            if let g = v as? GrowingScrollView { return g }
            for c in v.subviews { if let g = find(c) { return g } }
            return nil
        }
        func measure(_ label: String) {
            guard let scroll = find(host), let tv = scroll.documentView as? NSTextView, let lm = tv.layoutManager, let tc = tv.textContainer else {
                lines.append("[\(label)] 入力欄が無い"); return
            }
            lm.ensureLayout(for: tc)
            let used = lm.usedRect(for: tc)
            let rows = Int((used.height / InputBar.lineHeight).rounded())
            let sf = scroll.convert(scroll.bounds, to: nil)
            let h = host.bounds.height
            // 欄の外枠 = 文字の面の左右に 20、上に 14、下にボタンの行
            let ok = abs(scroll.frame.height - min(used.height, 360)) < 1 && scroll.contentView.bounds.minY == 0 && abs(tv.frame.width - scroll.frame.width) < 1
            lines.append(String(format: "[%@] 窓の幅 %.0f 文字の面 x=%.0f 幅 %.0f 上 %.0f 高さ %.0f | 文字 %d 行(高さ %.0f、右端 %.0f) 中のスクロール %.0f 欄の外枠の幅 %.0f → %@",
                                label, win.frame.width, sf.minX, sf.width, h - sf.maxY, sf.height, rows, used.height, used.maxX, scroll.contentView.bounds.minY,
                                sf.width + InputBar.horizontalPadding * 2, ok ? "文字の高さと欄がそろっている・左上から" : "ずれている"))
        }
        settle()
        measure("空")
        model.input = String(repeating: "本日は晴天なり。来週から出張で大阪に行き、そのあと東京に戻って会議に出ます。資料は前日までに共有してください。", count: 4)
        settle()
        measure("長い日本語")
        for w in [800.0, 1600.0, 1200.0] {
            win.setContentSize(NSSize(width: w, height: 600))
            settle()
            measure("幅を変えた")
        }
        model.input = ""
        settle()
        measure("空に戻した")
    }

    /// 開発用: 画面に出さない窓(前に出さない)で「そのまま / やさしく」を切り替え、訳のカードとタブの並びの frame が変わらないかを測る
    /// 本文の面で段落をまたいで選び、コピーした文字を確かめる(本人のクリップボードは使わず、名前付きの別の板に書く)
    static func richCopyTest(to output: String) {
        let md = "前置きの段落です。\n2 行目です。\n\n## 変わったこと\n\n- **すぐ反映。** 数秒で出る。\n  - 入れ子の項目\n1. 番号の項目\n\n> 引用の文\n\n```\nlet a = 1\nlet b = 2\n```\n\n最後の段落。"
        let view = RichTextView.make()
        view.textStorage?.setAttributedString(RichTextBuilder.build(MarkdownBlock.parse(md), fontSize: 18))
        let board = NSPasteboard(name: NSPasteboard.Name("kotolumi.rich-copy-test.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        var out: [String] = [], ng = 0
        func check(_ label: String, _ range: NSRange, _ expected: String) {
            view.setSelectedRange(range)
            _ = view.writeSelection(to: board, types: [.string])
            let got = board.string(forType: .string) ?? "(なし)"
            let ok = got == expected
            if !ok { ng += 1 }
            out.append("[\(ok ? "OK" : "NG")] \(label)\n--- 得た\n\(got)\n" + (ok ? "" : "--- 期待\n\(expected)\n"))
        }
        let all = view.string as NSString
        check("全部", NSRange(location: 0, length: all.length), "前置きの段落です。\n2 行目です。\n変わったこと\n・すぐ反映。 数秒で出る。\n  ・入れ子の項目\n1. 番号の項目\n引用の文\nlet a = 1\nlet b = 2\n最後の段落。")
        let from = all.range(of: "2 行目").location
        let to = all.range(of: "数秒").location + 2
        check("段落をまたぐ(2 行目〜箇条書きの途中)", NSRange(location: from, length: to - from), "2 行目です。\n変わったこと\n・すぐ反映。 数秒")
        for w in [300.0, 600.0, 900.0] { out.append(String(format: "幅 %.0f → 高さ %.0f", w, view.height(forWidth: w))) }
        out.insert(ng == 0 ? "OK: 段落をまたいで選べ、コピーは普通の文章" : "NG: \(ng) 件", at: 0)
        try? out.joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8)
    }

    static func tabWidthTest(to output: String) {
        var out: [String] = []
        var ng = 0
        func scenario(_ label: String, size: CGSize, setup: (AppModel, UUID) -> Void) {
            let model = makeModel(trusted: true)
            guard let id = model.entries.first?.id else { return }
            setup(model, id)
            let host = NSHostingView(rootView: main(model))
            host.frame = CGRect(origin: .zero, size: size)
            let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            win.contentView = host
            func settle() {
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.8))  // アニメーションが終わるまで
                host.layoutSubtreeIfNeeded()
            }
            var first: (CGRect, CGRect)?
            for tab in [TranslationMode.literal, .plain, .literal, .plain] {
                model.tab = tab
                settle()
                let card = ResultCard.measuredFrame, tabs = TabSwitcher.measuredFrame
                func f(_ r: CGRect) -> String { String(format: "x=%.1f w=%.1f", r.minX, r.width) }
                var mark = ""
                if let first {
                    let same = abs(first.0.minX - card.minX) < 0.5 && abs(first.0.width - card.width) < 0.5
                        && abs(first.1.minX - tabs.minX) < 0.5 && abs(first.1.width - tabs.width) < 0.5
                    mark = same ? "同じ" : "違う"
                    if !same { ng += 1 }
                } else { first = (card, tabs) }
                out.append("[\(label)] \(tab == .literal ? "そのまま" : "やさしく"): カード \(f(card)) h=\(Int(card.height))  タブ \(f(tabs))  \(mark)")
            }
            win.contentView = nil
        }
        let wide = CGSize(width: 1000, height: 900), narrow = CGSize(width: 760, height: 900)
        for (name, size) in [("広い窓", wide), ("狭い窓", narrow)] {
            scenario("\(name)・両方訳し終わり", size: size) { m, id in
                m.states[id] = [.literal: ModeState(phase: .done, elapsed: 1.2), .plain: ModeState(phase: .done, elapsed: 2.4)]
            }
            scenario("\(name)・やさしくを訳している途中(まだ空)", size: size) { m, id in
                m.entries[0].outputs["plain"] = nil
                m.states[id] = [.literal: ModeState(phase: .done, elapsed: 1.2), .plain: ModeState(phase: .waiting)]
            }
            scenario("\(name)・やさしくを流している途中", size: size) { m, id in
                m.entries[0].outputs["plain"] = "メモが、持っている Mac"
                m.states[id] = [.literal: ModeState(phase: .done, elapsed: 1.2), .plain: ModeState(phase: .streaming)]
            }
            scenario("\(name)・やさしくは未作成", size: size) { m, id in
                m.entries[0].outputs["plain"] = nil
                m.states[id] = [.literal: ModeState(phase: .done, elapsed: 1.2)]
            }
            scenario("\(name)・短い訳", size: size) { m, id in
                m.entries[0].outputs["literal"] = "はい。"
                m.entries[0].outputs["plain"] = "はい、そうです。"
                m.states[id] = [.literal: ModeState(phase: .done, elapsed: 1.2), .plain: ModeState(phase: .done, elapsed: 2.4)]
            }
        }
        out.append(ng == 0 ? "OK: どの切り替えでもカードとタブの並びの位置・幅は同じ" : "NG: \(ng) 回ずれた")
        try? out.joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8)
    }

    /// 開発用: 画面に出さない窓で原文のカードを広げ、途中を 8ms ごとに写して、画像の上端・原文の 1 行目が動かないかを測る
    /// 入力欄にフォーカスがあるときのカーソル。画面に出さない窓にマウスの動きを直に渡し、窓が決めたカーソルを見る(本物のカーソルは替えない)
    static func cursorTest(to output: String) {
        var lines: [String] = []
        var ng = 0
        defer { try? (lines + [ng == 0 ? "OK" : "NG \(ng)"]).joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8) }
        MainWindow.testCursor = .some(NSCursor.arrow)
        let model = makeModel(trusted: true)
        let host = NSHostingView(rootView: main(model))
        let win = MainWindow.make(content: host)
        win.allowOffscreen = true
        win.setFrame(NSRect(x: -30000, y: -30000, width: 1000, height: 680), display: false)
        func settle(_ t: Double = 0.5) { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(t)); host.layoutSubtreeIfNeeded() }
        settle(0.8)
        func find(_ v: NSView) -> SubmitTextView? {
            if let t = v as? SubmitTextView { return t }
            for s in v.subviews { if let t = find(s) { return t } }
            return nil
        }
        guard let input = find(host) else { lines.append("入力欄が見つからない"); ng += 1; return }
        let f = input.convert(input.bounds, to: nil)
        lines.append("入力欄(窓の座標): \(f)")
        win.makeFirstResponder(input)
        func move(_ label: String, x: CGFloat, yFromTop: CGFloat, want: NSCursor, wantName: String) {
            let p = NSPoint(x: x, y: win.frame.height - yFromTop)
            if let e = NSEvent.mouseEvent(with: .mouseMoved, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) {
                win.sendEvent(e)
            }
            let got = (MainWindow.testCursor ?? nil) ?? NSCursor.arrow
            let ok = got == want
            if !ok { ng += 1 }
            let name = got == NSCursor.iBeam ? "I 字" : got == NSCursor.arrow ? "矢印" : "ほか"
            lines.append("\(ok ? "OK" : "NG") \(label): \(name)(ほしいのは \(wantName))  first=\(String(describing: type(of: win.firstResponder!)))")
        }
        let midY = win.frame.height - f.midY
        move("入力欄の文字の面", x: f.midX, yFromTop: midY, want: .iBeam, wantName: "I 字")
        move("送るボタン(入力欄の右)", x: f.maxX + 27, yFromTop: midY, want: .arrow, wantName: "I 字でない")
        move("入力欄にもう一度", x: f.minX + 20, yFromTop: midY, want: .iBeam, wantName: "I 字")
        move("履歴の行", x: 140, yFromTop: 440, want: .arrow, wantName: "I 字でない")
        move("入力欄にもう一度", x: f.midX, yFromTop: midY, want: .iBeam, wantName: "I 字")
        move("タブ", x: 440, yFromTop: 340, want: .arrow, wantName: "I 字でない")
        model.showingSettings = true
        settle()
        move("設定を開いて、入力欄の上(パネル・幕)", x: f.midX, yFromTop: midY, want: .arrow, wantName: "I 字でない")
        move("設定の幕", x: 950, yFromTop: 300, want: .arrow, wantName: "I 字でない")
        model.showingSettings = false
        settle()
        win.makeFirstResponder(input)
        move("設定を閉じた後の入力欄", x: f.midX, yFromTop: midY, want: .iBeam, wantName: "I 字")
        print(lines.joined(separator: "\n"))
    }

    /// 画面に出さない窓で、本物の動き(タブの枠 → 下線、設定のモデルの種類を開く)を途中のコマごとに写す
    static func animFramesTest(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func host<V: View>(_ view: V, size: CGSize, dark isDark: Bool, clickable: Bool = false) -> (NSHostingView<AnyView>, NSWindow) {
            let appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            let root = AnyView(view.environment(\.colorScheme, isDark ? .dark : .light))
            let h: NSHostingView<AnyView> = clickable ? PreviewClickHost(rootView: root) : NSHostingView(rootView: root)
            h.appearance = appearance
            h.frame = CGRect(origin: .zero, size: size)
            // クリックを確かめる窓も画面には出さない(orderFront しない)
            let w: NSWindow = clickable ? PreviewClickWindow(contentRect: h.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                              : NSWindow(contentRect: h.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.appearance = appearance
            w.contentView = h
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            return (h, w)
        }
        func frames(_ h: NSView, region: CGRect, scale: Int, name: String, count: Int, every: TimeInterval) {
            let start = Date()
            for i in 0..<count {
                RunLoop.main.run(until: start.addingTimeInterval(every * Double(i)))
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(region.width) * scale, pixelsHigh: Int(region.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32) else { continue }
                rep.size = region.size
                h.cacheDisplay(in: region, to: rep)
                let t = Int(Date().timeIntervalSince(start) * 1000)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(String(format: "%@-%02d-%04dms.png", name, i, t)))
            }
        }
        for isDark in [false, true] {
            dark = isDark
            let tag = isDark ? "dark" : "light"
            // 1. 選んでいるタブが訳し終える: 虹色の枠 → 紫の下線
            let model = makeModel(trusted: true)
            guard let id = model.entries.first?.id else { return }
            model.tab = .literal
            model.states[id]?[.literal] = ModeState(phase: .streaming, firstTokenAfter: 0.8)
            let (h, w) = host(main(model), size: CGSize(width: 1000, height: 680), dark: isDark)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { model.states[id]?[.literal]?.phase = .done }
            frames(h, region: CGRect(x: 300, y: 300, width: 200, height: 80), scale: 2, name: "morph-\(tag)", count: 20, every: 0.035)
            w.contentView = nil
            // 2. 設定のモデルの種類(Codex)を開く・閉じる
            let s = makeModel(trusted: true)
            let (sh, sw) = host(SettingsView(scrolls: false).environmentObject(s.settings).environmentObject(s).frame(maxHeight: .infinity, alignment: .top).floatLayer(), size: CGSize(width: 660, height: 2400), dark: isDark)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { NotificationCenter.default.post(name: ModelListCard.previewToggle, object: ModelChoice.Provider.codex) }
            frames(sh, region: CGRect(x: 0, y: 960, width: 660, height: 460), scale: 1, name: "expand-\(tag)", count: 10, every: 0.03)
            sw.contentView = nil
            // 3. 本物と同じスクロールする設定(「モデルを選ぶ…」から開いた形)で Codex を開く。見出しの行の画素をコマごとに比べる
            let s2 = makeModel(trusted: true)
            s2.windowHeight = 800
            s2.settingsFocus = .models
            let (sh2, sw2) = host(SettingsView().environmentObject(s2.settings).environmentObject(s2).floatLayer(), size: CGSize(width: 660, height: 720), dark: isDark, clickable: true)
            // 一覧の取り直しが終わるのを待つ(終わると見出しの数と出どころの文字が変わるので、比べる前に済ませる)
            let waitUntil = Date().addingTimeInterval(12)
            while s2.refreshingModels && Date() < waitUntil { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            // 本物のクリックと同じく、画面に出さない窓へ押す・離すを送る(本人のマウスやカーソルは触らない)
            func click(_ type: NSEvent.EventType) {
                if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: 300, y: 720 - 228), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: sw2.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                    sw2.sendEvent(e)
                }
            }
            // クリックは見えている窓にしか届かないので、どの画面にも掛からない遠くに、透明のまま最背面へ置く(本人の画面には何も出ない・前にも出さない)
            sw2.alphaValue = 0
            sw2.setFrameOrigin(NSPoint(x: -30000, y: -30000))
            sw2.orderBack(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            var report0 = ["key \(sw2.isKeyWindow) visible \(sw2.isVisible) hit \(String(describing: sh2.hitTest(sh2.convert(NSPoint(x: 300, y: 720 - 228), from: nil)).map { type(of: $0) }))"]
            // 見出しの行(Codex)だけを 2 倍で写し、はじめのコマとの違いを数える(矢印の所は除く)
            let headRegion = CGRect(x: 40, y: 205, width: 600, height: 46)
            var base: NSBitmapImageRep?
            var report: [String] = []
            let start = Date()
            for i in 0..<24 {
                RunLoop.main.run(until: start.addingTimeInterval(0.03 * Double(i)))
                if i == 2 { click(.leftMouseDown) }
                if i == 6 { click(.leftMouseUp) }
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 92, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32) else { continue }
                rep.size = headRegion.size
                sh2.cacheDisplay(in: headRegion, to: rep)
                let t = Int(Date().timeIntervalSince(start) * 1000)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(String(format: "head-%@-%02d-%04dms.png", tag, i, t)))
                if let b = base, let p0 = b.bitmapData, let p1 = rep.bitmapData {
                    var changed = 0, minX = Int.max, maxX = 0, minY = Int.max, maxY = 0, maxDiff = 0
                    for y in 0..<rep.pixelsHigh {
                        for x in 44..<rep.pixelsWide {   // 矢印(左の 22pt)は除く
                            let o = y * rep.bytesPerRow + x * 4
                            let d = max(abs(Int(p0[o]) - Int(p1[o])), abs(Int(p0[o + 1]) - Int(p1[o + 1])), abs(Int(p0[o + 2]) - Int(p1[o + 2])))
                            if d > 6 { changed += 1; minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) }
                            maxDiff = max(maxDiff, d)
                        }
                    }
                    report.append(String(format: "%02d %4dms 違う画素 %6d 最大差 %3d 範囲 x %@ y %@", i, t, changed, maxDiff,
                                         changed > 0 ? "\(minX)-\(maxX)" : "-", changed > 0 ? "\(minY)-\(maxY)" : "-"))
                } else { base = rep; report.append("00 基準") }
            }
            sw2.orderOut(nil)
            report0 += report
            try? report0.joined(separator: "\n").write(to: dir.appendingPathComponent("head-\(tag).txt"), atomically: true, encoding: .utf8)
            sw2.contentView = nil
        }
        print("wrote frames to \(dir.path)")
    }

    static func expandFramesTest(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var out: [String] = []
        defer { try? out.joined(separator: "\n").write(to: dir.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8) }
        dark = true
        let model = makeModel(trusted: true)
        guard let file = makeSampleImage(in: model.imagesDirectory, tall: true) else { out.append("画像を作れない"); return }
        let img = HistoryEntry(sourceText: "", sourceLanguage: nil, targetLanguage: "ja", model: "haiku",
                               outputs: ["literal": "開発者向けの新機能"], imageFile: file)
        model.entries.insert(img, at: 0)
        model.selectedID = img.id
        model.states[img.id] = [.literal: ModeState(phase: .done, firstTokenAfter: 1, elapsed: 2)]
        let appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: main(model).environment(\.colorScheme, .dark))
        host.appearance = appearance
        let size = CGSize(width: 1000, height: 900)
        host.frame = CGRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = appearance
        win.contentView = host
        if ProcessInfo.processInfo.environment["QT_ORDER_OFFSCREEN"] == "1" {
            // 画面の外(見えない場所)に、透明のまま置く。アプリは前に出さない
            win.alphaValue = 0
            win.ignoresMouseEvents = false
            win.setFrameOrigin(NSPoint(x: -30000, y: -30000))
            win.orderFrontRegardless()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))

        // 写すのは原文のカードのまわりだけ(窓の全体だと 1 コマに時間がかかる)。座標はこの範囲の左上から
        let region = CGRect(x: 320, y: 120, width: 640, height: 560)
        // 1 倍の解像度で写す(速くして途中のコマを取るため)
        func snap() -> NSBitmapImageRep? {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(region.width), pixelsHigh: Int(region.height), bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32) else { return nil }
            rep.size = region.size
            host.cacheDisplay(in: region, to: rep)
            return rep
        }
        out.append("窓の上下: flipped=\(host.isFlipped)")
        func lum(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> CGFloat {
            // 画素を直に読む(colorAt は遅くてコマが取れない)
            guard let p = rep.bitmapData, x >= 0, y >= 0, x < rep.pixelsWide, y < rep.pixelsHigh else { return 0 }
            let o = y * rep.bytesPerRow + x * (rep.bitsPerPixel / 8)
            return (CGFloat(p[o]) + CGFloat(p[o + 1]) + CGFloat(p[o + 2])) / (3 * 255)
        }
        func click(at p: NSPoint) {
            // 窓の座標(左下が原点)で押して離す。本物のマウスは使わない
            let wp = NSPoint(x: p.x, y: size.height - p.y)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: type, location: wp, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                    win.sendEvent(e)
                }
            }
        }
        // 画像の場所を探す(白い領域)
        guard let first = snap() else { out.append("写せない"); return }
        out.append("画素 \(first.pixelsWide)x\(first.pixelsHigh) \(first.bitsPerPixel)bit spp=\(first.samplesPerPixel) bps=\(first.bitsPerSample) planar=\(first.isPlanar) format=\(first.bitmapFormat.rawValue) row=\(first.bytesPerRow)")
        if let data = first.representation(using: .png, properties: [:]) { try? data.write(to: dir.appendingPathComponent("first.png")) }
        let scale = CGFloat(first.pixelsWide) / region.width
        var minX = Int.max, maxX = 0, minY = Int.max, maxY = 0
        for y in stride(from: 0, to: first.pixelsHigh, by: 1) {
            for x in stride(from: 0, to: Int(620 * scale), by: 1) where y > Int(40 * scale) && y < Int(260 * scale) && lum(first, x, y) > 0.85 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard minX < maxX else { out.append("画像が見つからない"); return }
        out.append(String(format: "[画像] たたんだ状態の白い領域 x=%.0f〜%.0f y=%.0f〜%.0f(pt)", CGFloat(minX) / scale, CGFloat(maxX) / scale, CGFloat(minY) / scale, CGFloat(maxY) / scale))
        let colX = minX + Int(6 * scale)
        out.append("窓の番号 \(win.windowNumber) 画素 \(first.pixelsWide)x\(first.pixelsHigh) \(first.bitsPerPixel)bit")
        func measureImage(_ rep: NSBitmapImageRep) -> (top: CGFloat, bottom: CGFloat, topLum: CGFloat) {
            var top = -1, bottom = -1
            for y in 0..<rep.pixelsHigh where lum(rep, colX, y) > 0.8 { if top < 0 { top = y }; bottom = y }
            var sum: CGFloat = 0
            let band = Int(12 * scale)
            if top >= 0 { for y in top..<min(rep.pixelsHigh, top + band) { sum += lum(rep, colX, y) } }
            return (CGFloat(top) / scale, CGFloat(bottom) / scale, top >= 0 ? sum / CGFloat(band) : 0)
        }
        // 途中のコマを横に並べた 1 枚を書く(本人に見せる用)
        func strip(_ frames: [(ms: Double, rep: NSBitmapImageRep)], to name: String, crop: CGRect) {
            guard !frames.isEmpty else { return }
            let pick = 8
            // 動いている間(最初の 260ms)を中心に 8 コマ
            let moving = frames.filter { $0.ms < 260 }
            let src = moving.count >= pick ? moving : frames
            let chosen = (0..<min(pick, src.count)).map { src[$0 * (src.count - 1) / max(1, min(pick, src.count) - 1)] }
            let cw = crop.width * 0.5, ch = crop.height * 0.5
            let cols = 4, rows = (chosen.count + cols - 1) / cols
            let cellH = ch + 24
            let out = NSImage(size: NSSize(width: cw * CGFloat(cols) + 8 * CGFloat(cols - 1), height: cellH * CGFloat(rows) + 8 * CGFloat(rows - 1)))
            out.lockFocus()
            NSColor(white: 0.08, alpha: 1).setFill()
            NSRect(origin: .zero, size: out.size).fill()
            for (i, f) in chosen.enumerated() {
                let img = NSImage(size: f.rep.size)
                img.addRepresentation(f.rep)
                let x = CGFloat(i % cols) * (cw + 8)
                let y = out.size.height - CGFloat(i / cols + 1) * cellH - CGFloat(i / cols) * 8
                // crop は上から測った範囲。NSImage の座標は下から
                let src = NSRect(x: crop.minX, y: f.rep.size.height - crop.maxY, width: crop.width, height: crop.height)
                img.draw(in: NSRect(x: x, y: y, width: cw, height: ch), from: src, operation: .copy, fraction: 1)
                (String(format: "%.0fms", f.ms) as NSString).draw(at: NSPoint(x: x + 4, y: y + ch + 4), withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white])
            }
            out.unlockFocus()
            if let tiff = out.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent(name))
            }
        }
        var kept: [(ms: Double, rep: NSBitmapImageRep)] = []
        func sample(_ label: String, measure: (NSBitmapImageRep) -> String) {
            kept = []
            var lines: [String] = []
            let start = Date()
            var n = 0
            while Date().timeIntervalSince(start) < 0.42 {
                if let rep = snap() {
                    kept.append((Date().timeIntervalSince(start) * 1000, rep))
                    lines.append(String(format: "  %3.0fms %@", Date().timeIntervalSince(start) * 1000, measure(rep)))
                    if n == 0 { lines.append(String(format: "  (1 コマ目の写しにかかった時間 %.0fms)", Date().timeIntervalSince(start) * 1000)) }
                    if n % 4 == 0, let data = rep.representation(using: .png, properties: [:]) {
                        try? data.write(to: dir.appendingPathComponent(String(format: "%@-%02d.png", label, n)))
                    }
                    n += 1
                }
                RunLoop.main.run(until: Date().addingTimeInterval(0.008))
            }
            out.append(contentsOf: lines)
        }
        let before = measureImage(first)
        out.append(String(format: "  押す前 上端 %.1f 下端 %.1f 上 12pt の明るさ %.3f", before.top, before.bottom, before.topLum))
        click(at: NSPoint(x: region.minX + CGFloat(minX + maxX) / 2 / scale, y: region.minY + CGFloat(minY) / scale + 60))
        if !model.sourceExpanded {
            // 押しが届かない(画面に出していない窓)ときは、押したときと同じ動きで広げる
            out.append("  (押しが届かなかったので、押したときと同じアニメーションで広げる)")
            withAnimation(.easeInOut(duration: 0.22)) { model.sourceExpanded = true }
        }
        var tops: [CGFloat] = [], lums: [CGFloat] = [], bottoms: [CGFloat] = []
        sample("image") { rep in
            let m = measureImage(rep)
            tops.append(m.top); lums.append(m.topLum); bottoms.append(m.bottom)
            return String(format: "上端 %.1f 下端 %.1f 上 12pt の明るさ %.3f", m.top, m.bottom, m.topLum)
        }
        strip(kept, to: "strip-image.png", crop: CGRect(x: 0, y: 30, width: 640, height: 300))
        out.append(String(format: "[画像のまとめ] 写した %d コマ、下端 %.0f→%.0f(途中の値 %d 通り)、上端の幅 %.1f〜%.1f、上の明るさ %.3f〜%.3f、広がった=%@",
                          tops.count, bottoms.first ?? 0, bottoms.last ?? 0, Set(bottoms).count, tops.min() ?? 0, tops.max() ?? 0, lums.min() ?? 0, lums.max() ?? 0, model.sourceExpanded ? "はい" : "いいえ"))

        // 原文の文字: 長い英文を選び、文字を押して広げる
        model.sourceExpanded = false
        let text = HistoryEntry(sourceText: String(repeating: "This update makes builds faster and error messages easier to read. ", count: 8), sourceLanguage: "en", targetLanguage: "ja", model: "haiku",
                                outputs: ["literal": "このアップデートで、ビルドが速くなりました。"])
        model.entries.insert(text, at: 0)
        model.selectedID = text.id
        model.states[text.id] = [.literal: ModeState(phase: .done, firstTokenAfter: 1, elapsed: 2)]
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        guard let t0 = snap() else { return }
        // 文字の帯(明るい画素のある行のまとまり)を、カードの左側の幅で探す
        func bands(_ rep: NSBitmapImageRep) -> [(top: CGFloat, height: CGFloat, ink: CGFloat)] {
            var res: [(CGFloat, CGFloat, CGFloat)] = []
            var cur: (Int, Int, CGFloat)? = nil
            for y in 0..<min(rep.pixelsHigh, Int(240 * scale)) {
                var ink: CGFloat = 0
                for x in stride(from: Int(30 * scale), to: Int(560 * scale), by: 1) { let l = lum(rep, x, y); if l > 0.45 { ink += l } }
                if ink > 0.5 {
                    if cur == nil { cur = (y, y, 0) }
                    cur!.1 = y; cur!.2 += ink
                } else if let c = cur {
                    res.append((CGFloat(c.0) / scale, CGFloat(c.1 - c.0 + 1) / scale, c.2)); cur = nil
                }
            }
            return res
        }
        let b0 = bands(t0)
        out.append("[原文の文字] 押す前の文字の帯(上端/高さ): " + b0.prefix(5).map { String(format: "%.0f/%.0f", $0.top, $0.height) }.joined(separator: " "))
        // 文字の帯のうち、言語の札より下の最初のもの = 原文の 1 行目
        guard b0.count >= 2 else { out.append("帯が足りない"); return }
        let line1 = b0[1]
        click(at: NSPoint(x: 400, y: region.minY + line1.top + line1.height / 2))
        if !model.sourceExpanded {
            out.append("  (押しが届かなかったので、押したときと同じアニメーションで広げる)")
            withAnimation(.easeInOut(duration: 0.22)) { model.sourceExpanded = true }
        }
        var l1: [CGFloat] = [], inks: [CGFloat] = []
        sample("text") { rep in
            let b = bands(rep)
            let near = b.min { abs($0.top - line1.top) < abs($1.top - line1.top) }
            l1.append(near?.top ?? -1); inks.append(near?.ink ?? 0)
            return "帯: " + b.prefix(6).map { String(format: "%.0f/%.0f", $0.top, $0.height) }.joined(separator: " ") + String(format: " | 1 行目の濃さ %.0f", near?.ink ?? 0)
        }
        strip(kept, to: "strip-text.png", crop: CGRect(x: 0, y: 40, width: 640, height: 200))
        out.append(String(format: "[文字のまとめ] 1 行目の上端の幅 %.1f〜%.1f、1 行目の濃さ %.0f〜%.0f(押す前 %.0f)、広がった=%@",
                          l1.min() ?? 0, l1.max() ?? 0, inks.min() ?? 0, inks.max() ?? 0, line1.ink, model.sourceExpanded ? "はい" : "いいえ"))
    }

    /// 開発用: 画面に出さない窓と専用の NSPasteboard で、画像の貼り付け・ドロップ・外す・送るを試す(本人のクリップボードは使わない)
    /// 本物と同じ作りの窓(画面には出さない・並べない)で、2 つの入力欄を押したときにフォーカスが入るか、
    /// 窓の移動にならないか、送るボタンが欄の真ん中にそろっているかを試す
    static func clickTest(to output: String) {
        var lines: [String] = []
        defer { try? lines.joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 40) {
            try? (lines.joined(separator: "\n") + "\n時間切れ").write(toFile: output, atomically: true, encoding: .utf8)
            exit(3)
        }
        dark = true
        let model = makeModel(trusted: true)
        if let e = model.entries.first(where: { !($0.output(.literal) ?? "").isEmpty }) {
            model.selectedID = e.id
            model.states[e.id] = [.literal: ModeState(phase: .done, firstTokenAfter: 1, elapsed: 2)]
        }
        let host = NSHostingView(rootView: main(model).environment(\.colorScheme, .dark))
        host.appearance = NSAppearance(named: .darkAqua)
        let win = MainWindow.make(content: host)
        win.passThrough = { [model.inputBoxFrame] }
        win.appearance = NSAppearance(named: .darkAqua)
        win.alphaValue = 0
        win.allowOffscreen = true
        win.setFrame(NSRect(x: -30000, y: -30000, width: 1000, height: 680), display: false)
        func settle(_ t: Double = 0.4) {
            let end = Date().addingTimeInterval(t)
            while Date() < end {
                host.layoutSubtreeIfNeeded()
                while let e = NSApp.nextEvent(matching: .any, until: Date(), inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
                RunLoop.main.run(until: Date().addingTimeInterval(0.03))
            }
        }
        // 並べていない窓はクリックを受けないので、画面の外(どの画面にも掛からない所)に透明のまま並べる。
        // 本物のマウスは受けない(合成のクリックは sendEvent で直接渡す)。アプリは前に出さない
        win.ignoresMouseEvents = true
        win.orderFrontRegardless()
        win.setFrame(NSRect(x: -30000, y: -30000, width: 1000, height: 680), display: false)
        settle(0.8)
        win.makeFirstResponder(nil)
        settle()
        lines.append("窓の位置: x \(Int(win.frame.minX)) y \(Int(win.frame.minY))(画面の外)・透明 \(win.alphaValue == 0)")
        lines.append("帯(信号機とツールバー)の高さ: \(Int(win.frame.height - win.contentLayoutRect.height))pt。押すのは window.sendEvent に渡す合成のクリック")
        func name(_ v: NSView?) -> String {
            guard let v else { return "nil" }
            let n = String(describing: type(of: v))
            if n.hasPrefix("NSHostingView") { return "SwiftUI の面" }
            if n == "V" { return "欄の下敷き" }
            return n
        }
        func winPoint(_ top: CGPoint) -> NSPoint {
            host.convert(NSPoint(x: top.x, y: host.isFlipped ? top.y : host.bounds.height - top.y), to: nil)
        }
        func hit(_ top: CGPoint) -> NSView? {
            let theme = host.superview!
            return theme.hitTest(theme.convert(winPoint(top), from: nil))
        }
        var moveWarnings = 0
        func click(_ top: CGPoint) {
            let pWin = winPoint(top)
            let t = ProcessInfo.processInfo.systemUptime
            let down = NSEvent.mouseEvent(with: .leftMouseDown, location: pWin, modifierFlags: [], timestamp: t,
                                          windowNumber: win.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            let up = NSEvent.mouseEvent(with: .leftMouseUp, location: pWin, modifierFlags: [], timestamp: t + 0.05,
                                        windowNumber: win.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0)!
            NSApp.postEvent(up, atStart: false)
            win.sendEvent(down)
            while let e = NSApp.nextEvent(matching: .any, until: Date(), inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
        }
        func scrolls(_ v: NSView) -> [GrowingScrollView] {
            (v as? GrowingScrollView).map { [$0] } ?? v.subviews.flatMap(scrolls)
        }
        func topRect(_ v: NSView) -> CGRect {
            let r = host.convert(v.bounds, from: v)
            return host.isFlipped ? r : CGRect(x: r.minX, y: host.bounds.height - r.maxY, width: r.width, height: r.height)
        }
        func textView(in box: CGRect) -> SubmitTextView? {
            scrolls(host).first { box.contains(CGPoint(x: topRect($0).midX, y: topRect($0).midY)) }?.documentView as? SubmitTextView
        }
        func f1(_ v: CGFloat) -> String { String(format: "%.1f", v) }

        // 押してみる
        let boxes: [(String, () -> CGRect)] = [("上の欄(別のテキストを翻訳・縮んだ状態)", { model.inputBoxFrame }),
                                               ("下の欄(追加で質問する)", { model.followUpBoxFrame })]
        var allOK = true
        for (label, frame) in boxes {
            let f = frame()
            lines.append("")
            lines.append("== \(label): y \(Int(f.minY))〜\(Int(f.maxY)) 高さ \(Int(f.height))、縮んでいる: \(InputBar.isCompact(model)) ==")
            guard f.height > 0, let tv = textView(in: f) else { lines.append("欄が見つからない"); allOK = false; continue }
            let pts: [(String, CGPoint)] = [
                ("中央", CGPoint(x: f.midX, y: f.midY)),
                ("左端の近く", CGPoint(x: f.minX + 8, y: f.midY)),
                ("占位文字の上", CGPoint(x: f.minX + InputBar.horizontalPadding + 50, y: f.minY + InputBar.textTopInset + InputBar.lineHeight / 2)),
                ("上端の近く", CGPoint(x: f.midX, y: f.minY + 4)),
                ("下端の近く", CGPoint(x: f.midX, y: f.maxY - 4)),
            ]
            for (n, p) in pts {
                let h = hit(p)
                click(p)
                settle(0.3)
                let ok = win.firstResponder === tv
                if !ok { allOK = false }
                lines.append("\(ok ? "OK" : "NG") \(n)(y \(Int(p.y))): 当たり=\(name(h)) 押すと窓が動くか=\(h?.mouseDownCanMoveWindow ?? false) → \(ok ? "フォーカスが入った" : "入らない(\(name(win.firstResponder as? NSView)))")")
                win.makeFirstResponder(nil)
                settle(0.3)
            }
        }
        // 帯の中のボタン(画像を切り抜いて翻訳)を押して動くか(試しでは何も撮らず、呼ばれたかだけ見る)
        var captureCalled = 0
        model.requestImageCapture = { captureCalled += 1 }
        let viewfinder = CGPoint(x: model.inputBoxFrame.maxX - InputBar.compactBottomPadding - InputBar.buttonSize - 10 - 15, y: model.inputBoxFrame.midY)
        lines.append("")
        captureCalled = 0
        click(viewfinder)
        settle(0.3)
        lines.append("\(captureCalled == 1 ? "OK" : "NG") 上の欄の切り抜きボタン(y \(Int(viewfinder.y))、帯の中)を押す: 呼ばれた回数 \(captureCalled)")
        if captureCalled != 1 { allOK = false }
        // 比べ: 欄を広げてボタンが帯の外(下の行)に降りたとき
        if let tv = textView(in: model.inputBoxFrame) { win.makeFirstResponder(tv) }
        settle(0.5)
        let vf2 = CGPoint(x: model.inputBoxFrame.maxX - 10 - InputBar.buttonSize - 10 - 15, y: model.inputBoxFrame.maxY - InputBar.bottomPadding - InputBar.buttonSize / 2)
        captureCalled = 0
        click(vf2)
        settle(0.3)
        lines.append("比べ: 広げた欄の切り抜きボタン(y \(Int(vf2.y))、帯の外)を押す: 呼ばれた回数 \(captureCalled)")
        win.makeFirstResponder(nil)
        settle(0.5)
        // ボタンの上は下敷きでなくボタン(SwiftUI)に当たること。押さずに当たりだけ見る
        if let b = SendButton.debugFrames["翻訳 ⌘↩"] {
            let h = hit(CGPoint(x: b.midX, y: b.midY))
            lines.append("")
            lines.append("上の欄の送るボタンの上: 当たり=\(name(h))(下敷きでなければよい)")
        }
        for (n, p) in [("欄の中央", CGPoint(x: model.inputBoxFrame.midX, y: model.inputBoxFrame.midY)), ("切り抜きボタン", viewfinder)] {
            if let t = win.redirectTarget(at: winPoint(p)) {
                lines.append("帯の中の\(n)のカーソル: \(MainWindow.isTextArea(t) ? "I 字" : "指マーク")")
            }
        }
        lines.append("")
        lines.append("押してフォーカスが入るか: \(allOK ? "すべて OK" : "NG あり")")

        // 送るボタンの縦の位置
        lines.append("")
        lines.append("== 送るボタンの位置(欄の真ん中との差。0.5pt 以内なら OK) ==")
        func align(_ label: String, box: CGRect, hint: String, multi: Bool) {
            guard let b = SendButton.debugFrames[hint], let tv = textView(in: box), let scroll = tv.enclosingScrollView else { lines.append("\(label): 測れない"); return }
            let s = topRect(scroll)
            let firstLineMid = s.minY + InputBar.lineHeight / 2
            let right = box.maxX - b.maxX, bottom = box.maxY - b.maxY
            if multi {
                lines.append("\(label): 欄の高さ \(f1(box.height))、ボタンの下の余白 \(f1(bottom))・右の余白 \(f1(right))(差 \(f1(abs(bottom - right))))、文字の左の余白 \(f1(s.minX - box.minX))")
            } else {
                let d = b.midY - box.midY, dt = firstLineMid - box.midY
                lines.append("\(abs(d) <= 0.5 && abs(dt) <= 0.5 ? "OK" : "NG") \(label): 欄の高さ \(f1(box.height))、ボタンの中心 - 欄の中心 = \(f1(d))pt、1 行目の中心 - 欄の中心 = \(f1(dt))pt、右の余白 \(f1(right))・上下の余白 \(f1(box.maxY - b.maxY))、文字の左の余白 \(f1(s.minX - box.minX))")
            }
        }
        align("上の欄(1 行)", box: model.inputBoxFrame, hint: "翻訳 ⌘↩", multi: false)
        align("下の欄(1 行)", box: model.followUpBoxFrame, hint: "送る ⌘↩", multi: false)
        model.followUpInput = "1 行目\n2 行目\n3 行目"
        settle()
        align("下の欄(3 行)", box: model.followUpBoxFrame, hint: "送る ⌘↩", multi: true)
        model.followUpInput = ""
        _ = moveWarnings
        win.orderOut(nil)
    }

    /// 描き直しとレイアウトを済ませる(入力欄の枠の位置が model に入るまで)
    private static func settleLayout(_ host: NSView) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    private static func findScroll(_ v: NSView) -> GrowingScrollView? {
        if let g = v as? GrowingScrollView { return g }
        for c in v.subviews { if let g = findScroll(c) { return g } }
        return nil
    }

    static func attachTest(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var out: [String] = []
        defer { try? out.joined(separator: "\n").write(to: dir.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8) }
        out.append(sameSourceTest())
        dark = true
        let model = makeModel(trusted: true)
        model.entries = []
        model.selectedID = nil
        let imgDir = model.imagesDirectory
        guard let small = makeSampleImage(in: imgDir, tall: false), let tall = makeSampleImage(in: imgDir, tall: true) else { out.append("見本の画像を作れない"); return }
        let smallURL = imgDir.appendingPathComponent(small), tallURL = imgDir.appendingPathComponent(tall)
        let host = NSHostingView(rootView: main(model).environment(\.colorScheme, .dark))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        func find(_ v: NSView) -> SubmitTextView? {
            if let t = v as? SubmitTextView { return t }
            for c in v.subviews { if let t = find(c) { return t } }
            return nil
        }
        guard let tv = find(host) else { out.append("入力欄が無い"); return }
        func check(_ label: String, expectImage: Bool, fill: (NSPasteboard) -> Void) {
            let pb = NSPasteboard(name: NSPasteboard.Name("qt-test-\(UUID().uuidString)"))
            pb.clearContents()
            fill(pb)
            let beforeID = model.attachments.first?.id
            // ⌘V を押せるか(「ペースト」が押せる = 文字として貼れるか、画像を添えられる)
            let asText = tv.canPasteAsText(from: pb), asImage = tv.canPasteImages(from: pb)
            let took = tv.handlePaste(from: pb)
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            // 画像は 1 枚だけ。新しく添えたら差し替わる
            let replaced = model.attachments.first?.id != beforeID
            let ok = took == expectImage && model.attachments.count <= 1 && (expectImage ? replaced && model.attachments.count == 1 : !replaced)
            let pastable = asText || asImage
            out.append("\(ok && pastable ? "OK" : "NG") \(label): ⌘V を押せる=\(pastable)(文字として=\(asText)・画像として=\(asImage)) 画像として扱った=\(took) 差し替わった=\(replaced) 枚数 \(model.attachments.count)(期待: \(expectImage ? "画像 1 枚" : "文字のまま"))")
            pb.releaseGlobally()
        }
        let pngData = (try? Data(contentsOf: smallURL)).flatMap { NSImage(data: $0)?.tiffRepresentation }.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) } ?? Data()
        check("スクショ(PNG のデータだけ)", expectImage: true) { $0.setData(pngData, forType: .png) }
        check("Finder でコピーした画像ファイル", expectImage: true) { $0.writeObjects([tallURL as NSURL]) }
        check("ブラウザの「画像をコピー」(TIFF + 画像の URL の文字)", expectImage: true) {
            $0.declareTypes([.tiff, .string], owner: nil)
            $0.setData(NSImage(contentsOf: smallURL)?.tiffRepresentation ?? Data(), forType: .tiff)
            $0.setString("https://example.com/a.png", forType: .string)
        }
        check("ふつうの文字", expectImage: false) { $0.setString("Hello world", forType: .string) }
        check("文と画像が混じった選択(文字を優先)", expectImage: false) {
            $0.declareTypes([.tiff, .string], owner: nil)
            $0.setData(NSImage(contentsOf: smallURL)?.tiffRepresentation ?? Data(), forType: .tiff)
            $0.setString("This update makes builds faster.", forType: .string)
        }
        let txt = dir.appendingPathComponent("note.txt")
        try? "x".write(to: txt, atomically: true, encoding: .utf8)
        check("画像でないファイル", expectImage: false) { $0.writeObjects([txt as NSURL]) }
        // 何枚かのファイルを一度に貼る(Finder で 2 つ選んでコピー)→ 最後の 1 枚
        check("Finder でコピーした画像ファイル 2 つ", expectImage: true) { $0.writeObjects([smallURL as NSURL, tallURL as NSURL]) }
        // どちらの画像か: 縦横の比で見分ける(縮めても比は変わらない)
        func ratio(_ size: CGSize) -> CGFloat { size.height / max(size.width, 1) }
        let tallRatio = ratio(NSImage(contentsOf: tallURL)?.size ?? .zero), smallRatio = ratio(NSImage(contentsOf: smallURL)?.size ?? .zero)
        func isTall(_ a: Attachment?) -> Bool {
            guard let a else { return false }
            let r = ratio(a.thumbnail.size)
            return abs(r - tallRatio) < abs(r - smallRatio)
        }
        out.append("\(isTall(model.attachments.first) ? "OK" : "NG") 2 つ貼ったら最後(tall)の 1 枚: tall=\(isTall(model.attachments.first))(比 \(String(format: "%.2f", ratio(model.attachments.first?.thumbnail.size ?? .zero))) / tall \(String(format: "%.2f", tallRatio))・small \(String(format: "%.2f", smallRatio)))")
        // 差し替え: 欄の高さ・幅が変わらず、途中で空にならず、前の一時ファイルが消える
        settleLayout(host)
        let frameBefore = model.inputBoxFrame
        let oldURL = model.attachments.first?.url
        var counts: [Int] = []
        let sub = model.$attachments.sink { counts.append($0.count) }
        model.addAttachments([smallURL])
        settleLayout(host)
        sub.cancel()
        let frameAfter = model.inputBoxFrame
        let oldGone = oldURL.map { !FileManager.default.fileExists(atPath: $0.path) } ?? false
        out.append("\(frameBefore.size == frameAfter.size && !counts.dropFirst().contains(0) && model.attachments.count == 1 && oldGone ? "OK" : "NG") 差し替え: 欄 \(Int(frameBefore.width))x\(Int(frameBefore.height)) → \(Int(frameAfter.width))x\(Int(frameAfter.height))・枚数の移り \(counts)・前の一時ファイルは消えた=\(oldGone)")
        // ドロップ(窓に落としたときの中身)。2 つ落としたら最後(画像のデータ = small)の 1 枚
        let providers = [NSItemProvider(contentsOf: tallURL)!, NSItemProvider(item: pngData as NSData, typeIdentifier: UTType.png.identifier)]
        let accepted = model.handleDrop(providers)
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        out.append("\(accepted && model.attachments.count == 1 && !isTall(model.attachments.first) ? "OK" : "NG") ドロップ(ファイル 1 + 画像のデータ 1): 受けた=\(accepted) 枚数 \(model.attachments.count)・最後の 1 枚(small)=\(!isTall(model.attachments.first))")
        // 外す
        let removedURL = model.attachments[0].url
        model.removeAttachment(model.attachments[0].id)
        settleLayout(host)
        out.append("\(model.attachments.isEmpty && !FileManager.default.fileExists(atPath: removedURL.path) ? "OK" : "NG") × で外す: 1 → \(model.attachments.count) 枚、一時ファイルも消えた=\(!FileManager.default.fileExists(atPath: removedURL.path))")
        model.addAttachments([tallURL])
        model.input = "見出しだけでいい"
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("before-send.png"))
        }
        // 送る
        let staged = model.attachments.map(\.url)
        model.submitInput()
        guard let e = model.entries.first else { out.append("NG 送っても履歴ができない"); return }
        out.append("\(e.imageFiles.count == 1 && e.sourceText == "見出しだけでいい" && model.attachments.isEmpty && model.input.isEmpty ? "OK" : "NG") 送る: 履歴の画像 \(e.imageFiles.count) 枚・補足「\(e.sourceText)」・モデル \(e.model)・欄は空=\(model.attachments.isEmpty && model.input.isEmpty)・一時ファイルは消えた=\(staged.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })")
        let sizes = e.imageFiles.map { (try? FileManager.default.attributesOfItem(atPath: imgDir.appendingPathComponent($0).path)[.size] as? Int) ?? 0 }
        out.append("  履歴に置いた画像: \(e.imageFiles.joined(separator: ", ")) 大きさ \(sizes.map { "\($0 / 1024)KB" }.joined(separator: ", "))")
        // 前の版で何枚か添えて訳した履歴も、そのまま表示できる
        let old = HistoryEntry(sourceText: "", sourceLanguage: "en", targetLanguage: "ja", model: "haiku", outputs: ["literal": "前の版で 2 枚まとめて訳した履歴"], imageFiles: [small, tall])
        model.entries.insert(old, at: 0)
        model.selectedID = old.id
        settleLayout(host)
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("old-multi.png"))
        }
        out.append("\(model.imageURLs(old).count == 2 ? "OK" : "NG") 前の版の 2 枚の履歴を開いた(old-multi.png を見る)")
        model.selectedID = e.id
        if ProcessInfo.processInfo.environment["QT_ATTACH_TRANSLATE"] == "1" {
            // 本物の claude で訳す(Mac の画面のセッションで)
            let start = Date()
            while Date().timeIntervalSince(start) < 60 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                if case .done = model.state(e.id, .literal)?.phase { break }
                if case .failed = model.state(e.id, .literal)?.phase { break }
            }
            let entry = model.entries.first { $0.id == e.id }
            out.append(String(format: "  訳(%.1f 秒、状態 %@): ", Date().timeIntervalSince(start), String(describing: model.state(e.id, .literal)?.phase ?? .waiting)) + (entry?.output(.literal) ?? "なし"))
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("after-send.png"))
            }
        }
    }

    static func makeModel(trusted: Bool) -> AppModel {
        let model = AppModel(settings: previewSettings(), store: nil)
        model.accessibilityTrusted = trusted
        let titles = [
            "Meeting moved to Thursday afternoon",
            "Tap the gear icon to open settings",
            "Thanks for the quick reply!",
            "The package will arrive in 3-5 business days",
            "Please review the attached draft",
            "Battery life has been improved",
            "Do not leave the door open",
            "Free shipping on orders over $50",
            "Restart the app to apply changes",
        ]
        var entries: [HistoryEntry] = []
        let now = Date()
        entries.append(HistoryEntry(createdAt: now, sourceText: sampleSource, sourceLanguage: "en", targetLanguage: "ja", model: "haiku",
                                    outputs: ["literal": sampleLiteral, "plain": samplePlain]))
        for (n, t) in titles.enumerated() {
            entries.append(HistoryEntry(createdAt: now.addingTimeInterval(Double(-(n + 1) * 3600 * 9)), sourceText: t, sourceLanguage: "en", targetLanguage: "ja", model: "haiku", outputs: ["literal": "…"]))
        }
        // ピン留めを 1 件(左の列の一番上に「ピン留め」でまとまる)
        entries[5].pinned = true
        model.entries = entries
        model.selectedID = entries.first?.id
        model.states[entries[0].id] = [
            .literal: ModeState(phase: .done, firstTokenAfter: 0.9, elapsed: 1.8),
            .plain: ModeState(phase: .done, firstTokenAfter: 1.1, elapsed: 2.6),
        ]
        return model
    }

    static func main(_ model: AppModel, glow: Double = 0.1) -> some View {
        MainView().environmentObject(model).environmentObject(model.settings).environment(\.glowPhase, glow)
    }

    static func render<V: View>(_ view: V, size: CGSize, to url: URL, fit: Bool = false) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: AnyView(view).environment(\.colorScheme, dark ? .dark : .light))
        host.appearance = appearance
        var frame = CGRect(origin: .zero, size: size)
        if fit {
            let fitting = host.fittingSize
            frame.size = CGSize(width: size.width, height: max(40, fitting.height))
        }
        host.frame = frame
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // SwiftUI が描き終えるのを少し待つ
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
            print("wrote \(url.path) \(Int(frame.width))x\(Int(frame.height))")
        }
    }

    /// アプリのアイコンを SVG から各サイズの PNG に描く(縮めずに、そのピクセル数で描くので小さくてもにじまない)。
    /// iconset の中身と 1024 の PNG と、メニューバーの形の見本(明るい帯と暗い帯)を書き出す
    static func renderIcon(svg: URL, iconset: URL, png: URL, menubarSVG: URL?, menubarPreview: URL?) {
        guard let image = NSImage(contentsOf: svg) else { print("SVG を読めない: \(svg.path)"); return }
        try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        func draw(_ img: NSImage, pixels: Int, to url: URL) {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSGraphicsContext.current?.imageInterpolation = .high
            img.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
        for size in [16, 32, 128, 256, 512] {
            draw(image, pixels: size, to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
            draw(image, pixels: size * 2, to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
        }
        draw(image, pixels: 1024, to: png)

        // メニューバーの見本: テンプレートとして、明るい帯は黒・暗い帯は白で描く(実物と同じ 18pt を 2 倍で)
        if let menubarSVG, let menubarPreview, let glyph = NSImage(contentsOf: menubarSVG) {
            let bar = HStack(spacing: 0) {
                ForEach([false, true], id: \.self) { dark in
                    HStack(spacing: 14) {
                        Image(nsImage: Self.template(glyph)).renderingMode(.template).resizable().frame(width: 18, height: 18)
                        Image(systemName: "wifi").font(.system(size: 14, weight: .semibold))
                        Image(systemName: "battery.75percent").font(.system(size: 15))
                        Text("6:12").font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(dark ? Color.white : Color.black)
                    .frame(width: 180, height: 30)
                    .background(dark ? Color(white: 0.16) : Color(white: 0.93))
                }
            }
            render(bar, size: CGSize(width: 360, height: 30), to: menubarPreview)
        }
    }

    static func template(_ img: NSImage) -> NSImage {
        let t = img.copy() as! NSImage
        t.isTemplate = true
        return t
    }
}

/// 送るボタンの印の候補を並べる(押せる時・押せない時)
struct SendIconSheet: View {
    static let options: [(label: String, translate: String, followUp: String)] = [
        ("A(推奨)", "translate", "paperplane.fill"),
        ("B", "arrow.down", "arrow.up"),
        ("C", "character.book.closed.fill", "paperplane"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("").frame(width: 90, alignment: .leading)
                Text("別のテキストを翻訳").frame(width: 300, alignment: .leading)
                Text("追加で質問する").frame(width: 300, alignment: .leading)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.subtext)
            ForEach(Self.options, id: \.label) { o in
                HStack {
                    Text(o.label).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text).frame(width: 90, alignment: .leading)
                    bar("訳したい文", symbol: o.translate).frame(width: 300)
                    bar("追加で質問する", symbol: o.followUp).frame(width: 300)
                }
            }
        }
        .padding(24)
        .background(Theme.window)
    }

    private func bar(_ placeholder: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Text(placeholder).font(.system(size: 15)).foregroundStyle(Theme.faint)
            Spacer()
            SendButton(enabled: false, hint: placeholder, symbol: symbol) {}
            SendButton(enabled: true, hint: placeholder, symbol: symbol) {}
        }
        .padding(.leading, 18).padding(.trailing, 8)
        .frame(height: 50)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.input))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
    }
}


/// 開発用: 画面に出さない窓でもクリックが届くようにする(見出しを押した間の見た目を測る)
final class PreviewClickHost: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
final class PreviewClickWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}
