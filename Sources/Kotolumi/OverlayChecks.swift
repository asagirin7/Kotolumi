import AppKit
import SwiftUI
import TranslateCore

/// 開発用: 「画像のまま」を本物の翻訳で通し、3 つのタブ・既定を変えたときの並び・設定の行を PNG に書く(窓は画面に出さない)。
///   --overlay-test <出力先> <画像>
@MainActor
enum OverlayChecks {
    static func run(to dir: URL, image: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var log: [String] = []
        defer { try? log.joined(separator: "\n").write(to: dir.appendingPathComponent("overlay-test.txt"), atomically: true, encoding: .utf8) }
        let settings = PreviewRenderer.previewSettings()
        settings.targetCode = "ja"
        let model = AppModel(settings: settings, store: nil)
        model.accessibilityTrusted = true

        func wait(_ id: UUID, _ mode: TranslationMode, limit: Double = 180) {
            let start = Date()
            while model.isRunning(id, mode), Date().timeIntervalSince(start) < limit {
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            }
        }
        func describe(_ id: UUID, _ mode: TranslationMode) -> String {
            switch model.state(id, mode)?.phase {
            case .done?: return String(format: "done %.1f 秒", model.state(id, mode)?.elapsed ?? 0)
            case .failed(let m)?: return "failed: \(m)"
            case let p?: return "\(p)"
            case nil: return "nil"
            }
        }

        log.append("既定のタブ: \(settings.imageDefaultMode.rawValue)  モデル: \(settings.modelID)")
        guard let id = model.translateImages(at: [image], note: "") else { log.append("NG 画像を読めない"); return }
        guard let entry0 = model.selectedEntry else { return }
        log.append("タブの並び(既定=文字だけ): \(model.tabs(for: entry0).map { $0.title(isImage: true) }.joined(separator: " / "))  最初のタブ: \(model.tab.rawValue)")
        wait(id, .literal)
        log.append("文字だけ: \(describe(id, .literal))")
        log.append("画像のまま(押す前に走っていない): \(model.state(id, .overlay) == nil ? "OK" : "NG")")
        let t0 = Date()
        model.selectTab(.overlay)
        wait(id, .overlay)
        log.append("画像のまま: \(describe(id, .overlay))  (文字認識+訳 \(String(format: "%.1f", Date().timeIntervalSince(t0))) 秒)")
        if let e = model.selectedEntry, let data = ImageOverlayData.decode(e.output(.overlay)) {
            for l in data.allLines {
                log.append(String(format: "  [%@] %@ → %@  (%@%@ %.0fpt%@)", l.id, l.text, l.tr, l.align, l.bold ? " 太" : "", l.fontSize, l.underlineY != nil ? " 下線" : ""))
            }
            log.append("履歴の題: \(e.title)")
            if let cg = ImageOverlay.render(url: model.imageURLs(e)[0], data: data.images[0]) {
                let rep = NSBitmapImageRep(cgImage: cg)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("overlay-only.png"))
            }
        }
        model.selectTab(.plain)
        wait(id, .plain)
        log.append("やさしく: \(describe(id, .plain))")

        let size = CGSize(width: 1000, height: 1500)
        for mode in [TranslationMode.literal, .overlay, .plain] {
            model.tab = mode
            PreviewRenderer.render(PreviewRenderer.main(model), size: size, to: dir.appendingPathComponent("tab-\(mode.rawValue).png"))
        }
        // 既定を「画像のまま」に変えると、左端に来る
        settings.imageDefaultMode = .overlay
        if let e = model.selectedEntry {
            log.append("タブの並び(既定=画像のまま): \(model.tabs(for: e).map { $0.title(isImage: true) }.joined(separator: " / "))")
        }
        model.tab = .overlay
        PreviewRenderer.render(PreviewRenderer.main(model), size: size, to: dir.appendingPathComponent("default-overlay.png"))
        PreviewRenderer.dark = false
        PreviewRenderer.render(PreviewRenderer.main(model), size: size, to: dir.appendingPathComponent("default-overlay-light.png"))
        PreviewRenderer.dark = true
        // 文字の履歴は「そのまま / やさしく」のまま
        let textID = model.translate("Hello")
        if let e = model.entries.first(where: { $0.id == textID }) {
            log.append("文字の履歴のタブ: \(model.tabs(for: e).map { $0.title(isImage: false) }.joined(separator: " / "))")
        }
        // 設定の行(プルダウンを開いたところ)
        settings.imageDefaultMode = .literal
        DropdownPreview.openKey = "settingsImageMode"
        PreviewRenderer.render(SettingsView().environmentObject(settings).environmentObject(model).floatLayer(),
                               size: CGSize(width: 660, height: 1400), to: dir.appendingPathComponent("settings.png"))
        DropdownPreview.openKey = nil
    }
}


/// 開発用: 操作ボタンを 0.2 秒後に出す仕組み(HoverDelayer)に、乗った・離れたを順に渡して時刻を測る。
/// 画面に出さない窓へ送ったマウスの動きでは SwiftUI のホバーが動かないので、仕組みそのものを測る。
///   --hover-test <出力ファイル>
@MainActor
enum HoverChecks {
    static func run(to output: String) {
        var lines: [String] = []
        var ng = 0
        defer { try? (lines + [ng == 0 ? "OK" : "NG \(ng)"]).joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8) }
        var settleLog: [String] = []
        func settle(_ t: Double) {
            let s0 = Date()
            RunLoop.main.run(until: Date().addingTimeInterval(t))
            let got = Date().timeIntervalSince(s0)
            if got > t + 0.03 { settleLog.append(String(format: "%.2f→%.3f", t, got)) }
        }
        defer { lines.append("待ちの延び: " + (settleLog.isEmpty ? "なし" : settleLog.prefix(12).joined(separator: ", "))) }
        // 窓の無い試しでは App Nap で時計がまとめられ、待ちが 0.1 秒ほど延びる。本物の窓と同じ速さで測るため止める
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "hover-test")
        // .prohibited のままだと裏のプロセスとして時計がまとめられる(本物のアプリは .accessory か .regular)。窓は出さない
        NSApp.setActivationPolicy(.accessory)
        settle(0.3)
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let d = HoverDelayer(delay: HoverDelay.actions)
        var events: [(Date, Bool)] = []
        d.onChange = { events.append((Date(), $0)) }
        // 1) 乗せたまま: 0.2 秒ほどで出る
        let t0 = Date()
        d.hover(true); settle(0.5)
        if let ft = events.first(where: { $0.1 })?.0 {
            let dt = ft.timeIntervalSince(t0)
            let ok = dt >= 0.19 && dt < 0.26
            if !ok { ng += 1 }
            lines.append(String(format: "%@ 乗せてから出るまで %.3f 秒(ほしいのは 0.2 秒)", ok ? "OK" : "NG", dt))
        } else { ng += 1; lines.append("NG 乗せても出なかった") }
        // 2) 行の中で動かす(乗ったの知らせが何度も来る): 消えない
        events = []
        for _ in 0..<20 { d.hover(true); settle(0.02) }
        settle(0.3)
        let flick = events.filter { !$0.1 }.count
        if flick > 0 { ng += 1 }
        lines.append("\(flick == 0 ? "OK" : "NG") 乗ったまま動かしても消えない(消えた回数 \(flick))")
        // 3) 離れる: すぐ消える
        events = []
        let t1 = Date()
        d.hover(false); settle(0.05)
        if let off = events.first(where: { !$0.1 })?.0 { lines.append(String(format: "OK 離れたら %.3f 秒で消える", off.timeIntervalSince(t1))) }
        else { ng += 1; lines.append("NG 離れても消えなかった") }
        // 4) 0.1 秒だけ乗せて離れる: 出さない
        events = []
        d.hover(true); settle(0.1); d.hover(false); settle(0.4)
        let quick = events.contains { $0.1 }
        if quick { ng += 1 }
        lines.append("\(quick ? "NG" : "OK") 0.1 秒だけ乗せて離れたら出さない")
        // 5) 乗る→0.15 秒で離れる→すぐ乗り直す: 乗り直してから 0.2 秒で出る(前の待ちを持ち越さない)
        events = []
        d.hover(true); settle(0.12); d.hover(false); let t2 = Date(); d.hover(true); settle(0.5)
        if let ft = events.first(where: { $0.1 })?.0 {
            let dt = ft.timeIntervalSince(t2)
            let ok = dt >= 0.19 && dt < 0.26
            if !ok { ng += 1 }
            lines.append(String(format: "%@ 乗り直したら、そこから %.3f 秒で出る", ok ? "OK" : "NG", dt))
        } else { ng += 1; lines.append("NG 乗り直しても出なかった") }
        // 6) ピンの吹き出しが窓の内側に収まるか: 履歴の行に乗せた見た目を描く
        let model = PreviewRenderer.makeModel(trusted: true)
        model.previewHoverID = model.entries[1].id
        TipPreview.text = L("ピン留めする")
        PreviewRenderer.render(PreviewRenderer.main(model), size: CGSize(width: 1000, height: 680),
                               to: URL(fileURLWithPath: (output as NSString).deletingLastPathComponent).appendingPathComponent("row-hover.png"))
        TipPreview.text = nil
    }
}


/// 開発用: 画像の拡大表示・上の帯のダブルクリック・慣性のスクロールを、画面に出さずに確かめる。
///   --viewer-test <出力先> <画像>
@MainActor
enum ViewerChecks {
    static func run(to dir: URL, image: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var log: [String] = []
        var ng = 0
        defer { try? (log + [ng == 0 ? "OK" : "NG \(ng)"]).joined(separator: "\n").write(to: dir.appendingPathComponent("viewer-test.txt"), atomically: true, encoding: .utf8) }
        func check(_ ok: Bool, _ s: String) { if !ok { ng += 1 }; log.append("\(ok ? "OK" : "NG") \(s)") }
        func settle(_ t: Double) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }

        // 1) 慣性のスクロール
        if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: -40, wheel2: 0, wheel3: 0) {
            cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            let plain = NSEvent(cgEvent: cg)!
            check(MainWindow.dampedMomentum(plain) == nil, "指で動かしている間(慣性でない)はそのまま")
            cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)  // continue
            let mom = NSEvent(cgEvent: cg)!
            if let d = MainWindow.dampedMomentum(mom) {
                let r = d.scrollingDeltaY / mom.scrollingDeltaY
                check(abs(r - MainWindow.momentumScale) < 0.06 && !d.momentumPhase.isEmpty,
                      String(format: "慣性の移動量 %.1f → %.1f(%.2f 倍)、慣性の印は残る", mom.scrollingDeltaY, d.scrollingDeltaY, r))
            } else { check(false, "慣性を弱められない") }
        }

        // 2) 上の帯のダブルクリック
        let model = PreviewRenderer.makeModel(trusted: true)
        let host = NSHostingView(rootView: PreviewRenderer.main(model))
        let win = MainWindow.make(content: host)
        win.allowOffscreen = true
        win.passThrough = { [model.inputBoxFrame] }
        win.setFrame(NSRect(x: -30000, y: -30000, width: 1000, height: 680), display: false)
        host.layoutSubtreeIfNeeded(); settle(0.8); host.layoutSubtreeIfNeeded()
        log.append("帯の高さ \(Int(win.bandHeight))pt、入力欄 \(model.inputBoxFrame.integral)、設定は \(MainWindow.titlebarActionSetting())")
        MainWindow.testTitlebarActions = []
        func point(_ x: CGFloat, _ yTop: CGFloat) -> NSPoint { NSPoint(x: x, y: win.frame.height - yTop) }
        func dbl(_ label: String, _ x: CGFloat, _ yTop: CGFloat, want: Bool) {
            let before = MainWindow.testTitlebarActions?.count ?? 0
            let p = point(x, yTop)
            for n in 1...2 {
                if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1) { win.sendEvent(e) }
                if let e = NSEvent.mouseEvent(with: .leftMouseUp, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 0) { win.sendEvent(e) }
            }
            settle(0.05)
            let did = (MainWindow.testTitlebarActions?.count ?? 0) > before
            check(did == want, "\(label): \(did ? "広げる" : "広げない")(ほしいのは \(want ? "広げる" : "広げない"))")
        }
        let ib = model.inputBoxFrame
        dbl("右の上端の空き(入力欄の上)", ib.midX, 6, want: true)
        dbl("左の列の上端の空き(信号機とモデルの間)", 90, 40, want: true)
        log.append("  帯の部品: \(TitlebarControls.frames.mapValues { $0.integral })")
        dbl("左上のモデルのボタン", 200, 26, want: false)
        dbl("入力欄の中(帯に重なる上半分)", ib.minX + 40, ib.minY + 8, want: false)
        dbl("帯より下(訳のカード)", 600, 300, want: false)
        dbl("信号機(閉じる)", 20, 26, want: false)
        MainWindow.testTitlebarActions = nil
        // 広げたときの中身(この mac の画面の大きさで)
        let vf = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1512, height: 944)
        log.append("画面いっぱいの大きさ \(Int(vf.width))x\(Int(vf.height))")
        PreviewRenderer.render(PreviewRenderer.main(model), size: vf, to: dir.appendingPathComponent("zoomed-window.png"))

        // 3) 拡大表示(本物の翻訳で「画像のまま」を作ってから)
        let settings = PreviewRenderer.previewSettings()
        settings.targetCode = "ja"
        let m = AppModel(settings: settings, store: nil)
        m.accessibilityTrusted = true
        guard let id = m.translateImages(at: [image], note: "") else { check(false, "画像を読めない"); return }
        m.selectTab(.overlay)
        let start = Date()
        while (m.isRunning(id, .overlay) || m.isRunning(id, .literal)), Date().timeIntervalSince(start) < 180 { settle(0.1) }
        guard let e = m.selectedEntry else { return }
        check(!(e.output(.overlay) ?? "").isEmpty, "画像のまま ができた")
        let size = CGSize(width: 1000, height: 720)
        m.tab = .overlay
        ZoomableThumbnail.preview = true
        PreviewRenderer.render(PreviewRenderer.main(m), size: CGSize(width: 1000, height: 1300), to: dir.appendingPathComponent("card-hover.png"))
        ZoomableThumbnail.preview = false
        m.openViewer(e, index: 0, translated: true)
        settle(0.3)
        PreviewRenderer.render(PreviewRenderer.main(m), size: size, to: dir.appendingPathComponent("viewer-translated-fit.png"))
        log.append("全体表示の倍率 \(m.viewerZoom.percentText)")
        func docRect() -> String {
            guard let s = m.viewerZoom.scrollView, let d = s.documentView else { return "-" }
            let r = d.convert(d.bounds, to: s)
            return "画像の位置(表示域の中) x \(Int(r.minX))…\(Int(r.maxX)) / \(Int(s.bounds.width))、y \(Int(r.minY))…\(Int(r.maxY)) / \(Int(s.bounds.height))"
        }
        log.append("全体表示: " + docRect())
        m.viewerZoom.zoomIn(); m.viewerZoom.zoomIn()
        settle(0.6)
        log.append("拡大 \(m.viewerZoom.percentText): " + docRect())
        PreviewRenderer.render(PreviewRenderer.main(m), size: size, to: dir.appendingPathComponent("viewer-zoomed.png"))
        m.viewerZoom.fit()
        settle(0.6)
        m.viewer?.translated = false
        PreviewRenderer.render(PreviewRenderer.main(m), size: size, to: dir.appendingPathComponent("viewer-original-fit.png"))
        // キーの ← → で 原文 / 訳(main.swift の viewerKey をそのまま通す)
        func key(_ code: UInt16) -> Bool? {
            guard let ev = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code) else { return nil }
            return AppDelegate.viewerKey(ev, model: m)
        }
        m.viewer?.translated = true
        let r1 = key(123); let afterLeft = m.viewer?.translated
        let r2 = key(123); let afterLeft2 = m.viewer?.translated
        let r3 = key(124); let afterRight = m.viewer?.translated
        check(r1 == true && afterLeft == false && r2 == true && afterLeft2 == false && r3 == true && afterRight == true,
              "← で原文(\(afterLeft.map { $0 ? "訳" : "原文" } ?? "-"))・もう一度 ← でも原文のまま(\(afterLeft2.map { $0 ? "訳" : "原文" } ?? "-"))・→ で訳(\(afterRight.map { $0 ? "訳" : "原文" } ?? "-"))、どれも受けた=\(r1 == true && r2 == true && r3 == true)")
        check(m.viewer?.index == 0, "← → で画像は動かない(1 枚)")
        m.viewer?.translated = false
        settle(0.3)
        // 広い窓
        PreviewRenderer.render(PreviewRenderer.main(m), size: CGSize(width: 1500, height: 940), to: dir.appendingPathComponent("viewer-wide.png"))
        // 何枚かの画像(2 枚目を開いたところ)
        let multi = HistoryEntry(sourceText: "", sourceLanguage: nil, targetLanguage: "ja", model: "haiku", outputs: ["literal": "…"], imageFiles: e.imageFiles + e.imageFiles)
        m.entries.insert(multi, at: 0)
        m.selectedID = multi.id
        m.openViewer(multi, index: 1, translated: false)
        settle(0.3)
        PreviewRenderer.render(PreviewRenderer.main(m), size: size, to: dir.appendingPathComponent("viewer-multi.png"))
        // 訳の無い何枚かの履歴: ← → は前後の画像、↑ ↓ も前後の画像
        _ = key(123); let i1 = m.viewer?.index
        _ = key(124); let i2 = m.viewer?.index
        _ = key(126); let i3 = m.viewer?.index
        _ = key(125); let i4 = m.viewer?.index
        check(i1 == 0 && i2 == 1 && i3 == 0 && i4 == 1, "訳の無い 2 枚の履歴: ← \(i1 ?? -1)・→ \(i2 ?? -1)・↑ \(i3 ?? -1)・↓ \(i4 ?? -1)(期待 0・1・0・1)")
        m.closeViewer()
        settle(0.3)
        check(m.viewer == nil, "閉じる")
    }
}
