import AppKit
import SwiftUI
import TranslateCore

/// --star-test: 訳した回数の数え方と、感謝と Star の案内の出し方・見た目を、画面に出さずに確かめる
@MainActor
enum StarPromptChecks {
    /// 少し待ってから訳を返す(本物の CLI の代わり)。fail なら失敗を返す
    final class FakeTranslator: Translator, @unchecked Sendable {
        let delay: TimeInterval
        let fail: Bool
        init(delay: TimeInterval = 0.05, fail: Bool = false) { self.delay = delay; self.fail = fail }
        var displayName: String { "fake" }
        func translate(_ request: TranslationRequest) -> AsyncThrowingStream<TranslationEvent, Error> {
            let delay = delay, fail = fail
            return AsyncThrowingStream { c in
                Task {
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    if fail { c.finish(throwing: TranslatorError.failed("試しの失敗")); return }
                    c.yield(.delta("訳"))
                    c.yield(.completed("訳: \(request.text.prefix(20))"))
                    c.finish()
                }
            }
        }
    }

    static func run(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var log: [String] = []
        var ng = 0
        defer { try? (log + [ng == 0 ? "OK" : "NG \(ng)"]).joined(separator: "\n").write(to: dir.appendingPathComponent("star-test.txt"), atomically: true, encoding: .utf8) }
        func check(_ ok: Bool, _ s: String) { if !ok { ng += 1 }; log.append("\(ok ? "OK" : "NG") \(s)") }
        func settle(_ t: Double) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
        StarPrompt.delayAfterTranslation = 0.4
        StarPrompt.delayAfterShow = 0.2
        StarPrompt.retryInterval = 0.25

        // 1) 数え始め
        do {
            let suite = "KotolumiStarSeed-\(UUID().uuidString)"
            let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
            let m = AppModel(settings: settings, store: nil)
            check(settings.translationCount == 0, "新しく入れた人(履歴 0 件)は 0 から: \(settings.translationCount.map(String.init) ?? "nil")")
            func seeded(_ n: Int) -> Int? {
                m.entries = (0..<n).map { HistoryEntry(sourceText: "t\($0)", sourceLanguage: "en", targetLanguage: "ja", model: "haiku", outputs: ["literal": "x"]) }
                settings.translationCount = nil
                m.seedTranslationCount()
                return settings.translationCount
            }
            check(seeded(2) == 2, "前からの人で履歴 2 件 → 2 から(あと 3 回で出る)")
            check(seeded(12) == 4, "前からの人で履歴 12 件 → 4 から(次に訳したら出る)")
            settings.translationCount = 3
            m.entries = []
            m.seedTranslationCount()
            check(settings.translationCount == 3, "数え始めた後は履歴の件数で上書きしない")
        }

        // 2) 数え方
        let suite = "KotolumiStarCount-\(UUID().uuidString)"
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        let model = AppModel(settings: settings, store: nil)
        model.entries = []
        model.selectedID = nil
        var fake: Translator = FakeTranslator()
        model.translatorOverride = { _ in fake }
        var presentable = true
        model.starPromptPresentable = { presentable }
        model.openedURLs = []
        func count() -> Int { settings.translationCount ?? -1 }
        func waitIdle() { for _ in 0..<40 { settle(0.05); if !model.anyTranslationRunning { break } }; settle(0.05) }

        model.translate("The meeting has been moved to Friday.")
        waitIdle()
        check(count() == 1, "新しく訳した 1 件 = 1 回: \(count())")
        model.translate("The meeting has been moved to Friday.")
        waitIdle()
        check(count() == 1, "同じ文を訳し直さずに前の履歴を出したときは数えない: \(count())")
        model.selectTab(.plain)
        waitIdle()
        check(count() == 1 && model.selectedEntry?.output(.plain) != nil, "タブの切り替え(やさしく)は数えない: \(count())")
        if let id = model.selectedID { model.retranslate(id, to: .named("en")) }
        waitIdle()
        check(count() == 1, "訳す先を変えて訳し直すのは数えない: \(count())")
        model.followUpInput = "金曜は何日?"
        model.submitFollowUp()
        waitIdle()
        check(count() == 1, "追加の質問は数えない: \(count())(答え \(model.selectedEntry?.followUps.count ?? 0) 件)")
        if let id = model.translate("This is the setup sample.") { model.excludeFromUsageCount(id) }
        waitIdle()
        check(count() == 1, "セットアップの「試す」の訳は数えない: \(count())")
        fake = FakeTranslator(fail: true)
        model.translate("This one fails.")
        waitIdle()
        check(count() == 1, "失敗した訳は数えない: \(count())")
        fake = FakeTranslator(delay: 0.5)
        if let id = model.translate("This one is cancelled.") { settle(0.1); model.delete(id) }
        settle(0.7)
        check(count() == 1, "訳している途中で消した(取り消し)ものは数えない: \(count())")
        fake = FakeTranslator()
        let imgDir = model.imagesDirectory
        if let name = PreviewRenderer.makeSampleImage(in: imgDir, tall: false) {
            model.translateImage(at: imgDir.appendingPathComponent(name))
            waitIdle()
            check(count() == 2, "画像を新しく訳した 1 件も 1 回: \(count())")
        } else { check(false, "見本の画像を作れない") }
        model.translate("Second sentence.")
        model.translate("Third sentence.")
        waitIdle()
        check(count() == 4 && !settings.starPromptDue, "4 回ではまだ出さない: \(count()) due=\(settings.starPromptDue)")
        settle(0.6)
        check(!model.showingStarPrompt, "4 回では出ていない")

        // 3) 5 回目: 訳している最中・入力欄を使っている間は出さず、間を置いて出す
        fake = FakeTranslator(delay: 0.05)
        model.translate("Fifth sentence.")
        waitIdle()
        check(count() == 5 && settings.starPromptDue, "5 回目で出す予定になる: \(count())")
        check(!model.showingStarPrompt, "訳が出た直後には出さない(訳を読む間を置く)")
        // 間の途中で、別の訳が始まった
        fake = FakeTranslator(delay: 0.8)
        model.translate("Sixth sentence, slow.")
        settle(0.5)
        check(!model.showingStarPrompt && model.anyTranslationRunning, "訳している最中は出さない: \(model.starPromptBlocker ?? "-")")
        // 入力欄を押した(書いている)
        model.inputFocused = true
        model.input = "書きかけ"
        waitIdle()
        settle(0.6)
        check(!model.showingStarPrompt, "入力欄を使っている間は出さない: \(model.starPromptBlocker ?? "-")")
        // 窓をしまった
        presentable = false
        model.inputFocused = false
        settle(0.6)
        check(!model.showingStarPrompt, "窓が出ていないときは出さない: \(model.starPromptBlocker ?? "-")")
        presentable = true
        model.mainWindowShown()
        settle(0.5)
        check(model.showingStarPrompt && settings.starPromptShown && !settings.starPromptDue, "次に窓を出したら少し後に出る")
        check(model.input == "書きかけ", "入力欄の書きかけはそのまま: \(model.input)")

        // 4) 閉じる・Star する・二度と出さない
        model.openStarPage()
        check(model.openedURLs == [StarPrompt.repoURL] && !model.showingStarPrompt, "「GitHub で Star する」で \(StarPrompt.repoURL.absoluteString) を開いて閉じる")
        fake = FakeTranslator()
        model.input = ""
        for k in 0..<3 { model.translate("More \(k).") }
        waitIdle()
        settle(0.7)
        model.mainWindowShown()
        settle(0.4)
        check(!model.showingStarPrompt && count() == 9, "一度出したら二度と出さない(9 回目まで): \(count())")
        let reread = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        check(reread.starPromptShown && reread.translationCount == 9, "出したことと回数は設定に残る(開き直しても出ない)")
        UserDefaults().removePersistentDomain(forName: suite)

        // 5) 見た目(ライト・ダーク)。言語は -AppleLanguages で切り替えて走らせる
        let lang = Bundle.main.preferredLocalizations.first ?? "?"
        log.append("表示言語: \(lang)")
        for dark in [false, true] {
            PreviewRenderer.dark = dark
            let m = PreviewRenderer.makeModel(trusted: true)
            m.showingStarPrompt = true
            PreviewRenderer.render(PreviewRenderer.main(m), size: CGSize(width: 1000, height: 680),
                                   to: dir.appendingPathComponent("star-\(lang)-\(dark ? "dark" : "light").png"))
        }
        // カードの文字が切れないか(1 行ずつの高さが足りているか)
        let card = NSHostingView(rootView: StarPromptCard().environmentObject(model))
        let size = card.fittingSize
        check(size.width <= 421 && size.height > 200 && size.height < 420, "カードの大きさ \(Int(size.width))×\(Int(size.height))")
    }
}
