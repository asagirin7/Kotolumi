import AppKit
import SwiftUI
import TranslateCore

/// --limits-test: 訳す文字数の上限と、追加の質問の回数の上限を、画面に出さずに確かめる
@MainActor
enum LimitChecks {
    static func run(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var log: [String] = []
        var ng = 0
        defer { try? (log + [ng == 0 ? "OK" : "NG \(ng)"]).joined(separator: "\n").write(to: dir.appendingPathComponent("limits-test.txt"), atomically: true, encoding: .utf8) }
        func check(_ ok: Bool, _ s: String) { if !ok { ng += 1 }; log.append("\(ok ? "OK" : "NG") \(s)") }
        func settle(_ t: Double) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
        let max = InputLimits.maxCharacters

        // 1) 数え方
        check(InputLimits.count("👨‍👩‍👧‍👦") == 1, "家族の絵文字(結合)は 1 字: \(InputLimits.count("👨‍👩‍👧‍👦"))")
        check(InputLimits.count("e\u{301}") == 1, "結合文字(e + ´)は 1 字")
        check(InputLimits.count("🇯🇵👍🏽") == 2, "国旗・肌の色つきも 1 字ずつ")
        check(InputLimits.count("  あいう\n\n") == 3, "前後の空白・改行は数えない")
        check(!InputLimits.isTooLong(String(repeating: "あ", count: max)), "ちょうど \(max) 字は訳せる")
        check(InputLimits.isTooLong(String(repeating: "あ", count: max + 1)), "\(max + 1) 字は長すぎる")
        check(!InputLimits.isTooLong(String(repeating: "あ", count: max) + "\n\n   "), "\(max) 字 + 後ろの空白は訳せる")
        check(!InputLimits.isTooLong(String(repeating: "😀", count: max)), "絵文字 \(max) 字(UTF-16 では 2 倍)も訳せる")
        check(InputLimits.isTooLong(String(repeating: "👨‍👩‍👧", count: max + 1)), "結合の絵文字 \(max + 1) 字は長すぎる")
        check(InputLimits.counterValue(String(repeating: "a", count: 8_000)) == nil, "8,000 字では字数を出さない")
        check(InputLimits.counterValue(String(repeating: "a", count: 8_001)) == 8_001, "8,001 字から字数を出す")
        check(InputLimits.counterValue(String(repeating: "😀", count: 5_000)) == nil, "絵文字 5,000 字(UTF-16 で 10,000)では出さない")
        check(InputLimits.formatted(10_000) == "10,000" && InputLimits.formatted(8_123) == "8,123", "数は 3 桁ごとに区切る")

        // 2) 入力欄・⌃⌥T から
        let suite = "KotolumiLimits-\(UUID().uuidString)"
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        let model = AppModel(settings: settings, store: nil)
        model.entries = []
        model.selectedID = nil
        var fake: Translator = StarPromptChecks.FakeTranslator()
        model.translatorOverride = { _ in fake }
        model.starPromptPresentable = { false }
        func waitIdle() { for _ in 0..<40 { settle(0.05); if !model.anyTranslationRunning { break } }; settle(0.05) }

        let long = String(repeating: "長", count: max + 1)
        model.input = long
        check(model.inputTooLong, "入力欄の \(max + 1) 字は長すぎる(送るボタンを押せない)")
        model.submitInput()
        check(model.entries.isEmpty && model.input == long, "⌘↩ でも送らず、欄の文はそのまま残す(entries \(model.entries.count))")
        model.input = String(repeating: "ok", count: max / 2)
        check(!model.inputTooLong, "ちょうど \(max) 字は送れる")
        model.submitInput()
        waitIdle()
        check(model.entries.count == 1 && model.input.isEmpty, "\(max) 字を送ると訳す(entries \(model.entries.count))")
        let before = model.selectedID
        check(model.translate(long) == nil && model.entries.count == 1, "選んだ文(⌃⌥T)が長すぎるときは訳さない")
        check(model.notice == InputLimits.tooLongNotice, "知らせを出す: \(model.notice ?? "nil")")
        check(model.selectedID == before, "前に出ていた訳はそのまま")
        model.translate("Short text.")
        waitIdle()
        check(model.notice == nil && model.entries.count == 2, "次に訳したら知らせは消える")
        // 画像に添える補足の文も同じ上限
        let imgDir = model.imagesDirectory
        if let name = PreviewRenderer.makeSampleImage(in: imgDir, tall: false) {
            let src = imgDir.appendingPathComponent(name)
            check(model.addAttachments([src]) == 1, "画像を添えた")
            model.input = long
            check(model.inputTooLong, "画像の補足が \(max + 1) 字なら長すぎる")
            model.submitInput()
            check(model.entries.count == 2 && model.attachments.count == 1 && model.input == long, "画像も補足も送らずに残す")
            model.input = "補足"
            model.submitInput()
            waitIdle()
            check(model.entries.count == 3 && model.attachments.isEmpty, "補足を短くすれば画像を訳す")
        } else { check(false, "見本の画像を作れない") }

        // 3) 追加の質問
        model.translate("Follow-up base.")
        waitIdle()
        guard let entryID = model.selectedID else { check(false, "訳が無い"); return }
        func entry() -> HistoryEntry { model.entries.first { $0.id == entryID }! }
        func ask(_ q: String) { model.followUpInput = q; model.submitFollowUp(); waitIdle() }
        for k in 1...8 { ask("質問 \(k)") }
        check(model.countedFollowUps(entry()) == 8 && model.remainingFollowUps(entry()) == 2, "8 回答えた → 残り 2: \(model.remainingFollowUps(entry()))")
        fake = StarPromptChecks.FakeTranslator(fail: true)
        ask("失敗する質問")
        check(entry().followUps.count == 9 && model.countedFollowUps(entry()) == 8, "答えが出ずに失敗した質問は数えない(数えた \(model.countedFollowUps(entry())))")
        fake = StarPromptChecks.FakeTranslator()
        ask("質問 9")
        check(model.remainingFollowUps(entry()) == 1 && !model.followUpLimitReached(entry()), "9 回 → 残り 1")
        ask("質問 10")
        check(model.countedFollowUps(entry()) == 10 && model.followUpLimitReached(entry()), "10 回で上限")
        let n = entry().followUps.count
        ask("質問 11")
        check(entry().followUps.count == n, "11 回目は送らない(\(entry().followUps.count) 件のまま)")
        check(model.followUpInput == "質問 11", "書いた質問は欄に残す")
        // 書き直し・答えの作り直しは上限の中でできる(後ろが消えるので増えない)
        if let f = entry().followUps.last {
            model.retryFollowUp(entryID: entryID, followUpID: f.id)
            waitIdle()
            check(model.countedFollowUps(entry()) == 10, "最後の答えを作り直しても 10 回のまま")
        }
        if let f = entry().followUps.first(where: { $0.question == "質問 5" }) {
            model.editFollowUp(entryID: entryID, followUpID: f.id, question: "質問 5(書き直し)")
            waitIdle()
            check(model.countedFollowUps(entry()) == 5 && !model.followUpLimitReached(entry()), "5 回目を書き直すと後ろが消え、残り 5: \(model.remainingFollowUps(entry()))")
        }
        // 前から 10 回を超えている履歴はそのまま、追加だけ止める
        let legacyID = UUID()
        var legacy = HistoryEntry(id: legacyID, sourceText: "legacy", sourceLanguage: "en", targetLanguage: "ja", model: "haiku", outputs: ["literal": "x"])
        legacy.followUps = (1...12).map { FollowUp(question: "前の質問 \($0)", answer: "答え \($0)", model: "haiku") }
        model.entries.insert(legacy, at: 0)
        model.selectedID = legacyID
        check(model.followUpLimitReached(model.selectedEntry!) && model.remainingFollowUps(model.selectedEntry!) == 0, "前から 12 回の履歴は上限(残り 0)")
        model.followUpInput = "13 回目"
        model.submitFollowUp()
        check(model.selectedEntry!.followUps.count == 12, "前から 12 回の履歴に足さない・消さない")

        // 3b) 長い文は「やさしく」で開く
        model.selectedID = nil
        let words0 = "Plain first check sentence number. "
        func longText(_ n: Int) -> String { String(String(repeating: words0, count: n / words0.count + 2).prefix(n)) }
        if let id = model.translate(longText(InputLimits.plainFirstCharacters)) {
            waitIdle()
            let e = model.entries.first { $0.id == id }!
            check(model.tab == .literal && e.output(.literal) != nil && e.output(.plain) == nil, "1,500 字ちょうどは「そのまま」で開く")
        } else { check(false, "1,500 字を訳せない") }
        if let id = model.translate(longText(InputLimits.plainFirstCharacters + 1)) {
            check(model.tab == .plain, "1,501 字は「やさしく」で開く: \(model.tab)")
            check(model.tabs(for: model.selectedEntry!) == [.literal, .plain], "タブの並びは変えない")
            check(model.isRunning(id, .plain) && !model.isRunning(id, .literal), "「やさしく」だけ訳す(「そのまま」は訳さない)")
            waitIdle()
            check(model.selectedEntry?.output(.literal) == nil && model.selectedEntry?.output(.plain) != nil, "訳が出たのは「やさしく」だけ")
            model.followUpInput = "要点は？"
            model.submitFollowUp()
            waitIdle()
            check(model.countedFollowUps(model.selectedEntry!) == 1, "「やさしく」だけでも追加の質問ができる")
            model.selectTab(.literal)
            check(model.isRunning(id, .literal), "「そのまま」を押したら訳す")
            waitIdle()
            check(model.selectedEntry?.output(.literal) != nil, "「そのまま」も出た")
            model.retranslate(id, to: .named("en"))
            check(model.isRunning(id, .plain), "訳し直しも「やさしく」から(いま見ている「そのまま」も)")
            waitIdle()
        } else { check(false, "1,501 字を訳せない") }
        // 前の版で「そのまま」だけ訳した長い履歴は「そのまま」で開き、訳し直さない
        var oldLong = HistoryEntry(sourceText: longText(3_000), sourceLanguage: "en", targetLanguage: "ja", model: "haiku", outputs: ["literal": "前の訳"])
        oldLong.createdAt = Date().addingTimeInterval(-86_400)
        model.entries.append(oldLong)
        model.reopen(oldLong.id)
        check(model.tab == .literal && !model.isRunning(oldLong.id, .plain) && !model.isRunning(oldLong.id, .literal), "前からの長い履歴は「そのまま」で開き、訳し直さない")
        // 同じ長い文を選び直したら、前の履歴を「やさしく」で開く
        model.translate(longText(InputLimits.plainFirstCharacters + 1))
        check(model.tab == .plain, "長い文をもう一度選んでも「やさしく」で開く: \(model.tab)")
        UserDefaults().removePersistentDomain(forName: suite)

        // 4) 見た目(ライト・ダーク)。言語は -AppleLanguages で切り替えて走らせる
        let lang = Bundle.main.preferredLocalizations.first ?? "?"
        log.append("表示言語: \(lang)")
        let words = "The quick brown fox jumps over the lazy dog. "
        func text(_ n: Int) -> String { String(String(repeating: words, count: n / words.count + 1).prefix(n)) }
        for dark in [false, true] {
            PreviewRenderer.dark = dark
            let suffix = "-\(lang)-\(dark ? "dark" : "light")"
            // 上限に近い(8,500 字)・超えた(10,234 字)
            for (name, n) in [("near", 8_500), ("over", 10_234)] {
                let m = PreviewRenderer.makeModel(trusted: true)
                m.input = text(n)
                m.inputFocused = true
                PreviewRenderer.render(PreviewRenderer.main(m), size: CGSize(width: 1000, height: 680),
                                       to: dir.appendingPathComponent("input-\(name)\(suffix).png"))
            }
            // 長い文を「やさしく」で開いた
            let pf = PreviewRenderer.makeModel(trusted: true)
            pf.entries[0].sourceText = text(2_400)
            pf.entries[0].outputs = ["plain": pf.entries[0].outputs["plain"] ?? ""]
            pf.states[pf.entries[0].id] = [.plain: ModeState(phase: .done, firstTokenAfter: 1.1, elapsed: 2.6)]
            pf.tab = .plain
            PreviewRenderer.render(PreviewRenderer.main(pf), size: CGSize(width: 1000, height: 680),
                                   to: dir.appendingPathComponent("plain-first\(suffix).png"))
            // 7,999 字(まだ出ない)
            let quiet = PreviewRenderer.makeModel(trusted: true)
            quiet.input = text(7_999)
            quiet.inputFocused = true
            PreviewRenderer.render(PreviewRenderer.main(quiet), size: CGSize(width: 1000, height: 680),
                                   to: dir.appendingPathComponent("input-quiet\(suffix).png"))
            // ⌃⌥T で長すぎる文を渡したとき
            let sel = PreviewRenderer.makeModel(trusted: true)
            sel.notice = InputLimits.tooLongNotice
            PreviewRenderer.render(PreviewRenderer.main(sel), size: CGSize(width: 1000, height: 680),
                                   to: dir.appendingPathComponent("selection-too-long\(suffix).png"))
            // 質問 8 回(残り 2)・10 回(上限)。下の方を見せる
            for (name, k) in [("followup-left2", 8), ("followup-limit", 10)] {
                let m = PreviewRenderer.makeModel(trusted: true)
                m.entries[0].followUps = (1...k).map { FollowUp(question: lang == "ja" ? "質問 \($0)" : "Question \($0)", answer: lang == "ja" ? "答え \($0)" : "Answer \($0)", model: "haiku") }
                for f in m.entries[0].followUps { m.followUpStates[f.id] = ModeState(phase: .done) }
                PreviewRenderer.render(PreviewRenderer.main(m), size: CGSize(width: 1000, height: 3600),
                                       to: dir.appendingPathComponent("\(name)\(suffix).png"))
            }
        }
        // 案内の文が狭い窓でも切れない(折り返して高さが伸びる)
        PreviewRenderer.dark = false
        let note = NSHostingView(rootView: FollowUpLimitNote().frame(width: 420))
        let h = note.fittingSize.height
        check(h >= InputBar.textTopInset * 2 + InputBar.lineHeight - 0.5, "上限の案内の高さ \(Int(h))(質問の欄の 1 行と同じ以上)")
    }
}
