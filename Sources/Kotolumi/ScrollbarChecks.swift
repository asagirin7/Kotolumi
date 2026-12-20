import AppKit
import ObjectiveC
import SwiftUI
import TranslateCore

/// --scrollbar-test: 窓を出したとき、触っていない一覧(左の履歴など)にスクロールバーが出るかを、画面に出さずに確かめる。
/// 窓は透明のまま画面の外に並べ、アプリは前に出さない。スクロールバーのつまみの濃さ(NSScrollerImp の knobAlpha)を
/// 決める呼び出しを横取りして、いつ・どこから濃くされたかを記録する。
@MainActor
enum ScrollbarChecks {
    struct Event { let t: TimeInterval; let what: String; let stack: [String] }
    nonisolated(unsafe) static var events: [Event] = []
    nonisolated(unsafe) static var t0 = Date()

    nonisolated static func record(_ what: String) {
        let stack = Thread.callStackSymbols.dropFirst(2).prefix(40).map { line -> String in
            // "3   AppKit   0x... -[NSScrollView flashScrollers] + 52" から関数の名前だけ
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count > 3 else { return line }
            return "[\(parts[1])] " + parts[3...].joined(separator: " ")
        }
        events.append(Event(t: Date().timeIntervalSince(t0), what: what, stack: Array(stack)))
    }

    /// cls の sel を、記録してから元を呼ぶものに差し替える(引数なし)
    static func hookVoid(_ cls: AnyClass?, _ name: String) {
        guard let cls, let m = class_getInstanceMethod(cls, NSSelectorFromString(name)) else { return }
        typealias F = @convention(c) (AnyObject, Selector) -> Void
        let orig = unsafeBitCast(method_getImplementation(m), to: F.self)
        let sel = NSSelectorFromString(name)
        let block: @convention(block) (AnyObject) -> Void = { obj in
            ScrollbarChecks.record("\(type(of: obj)).\(name)")
            orig(obj, sel)
        }
        method_setImplementation(m, imp_implementationWithBlock(block))
    }

    /// NSScrollerImp の setKnobAlpha: を、0 より大きくしたときだけ記録する
    static func hookAlpha(_ name: String) {
        guard let cls = NSClassFromString("NSScrollerImp"), let m = class_getInstanceMethod(cls, NSSelectorFromString(name)) else { return }
        typealias F = @convention(c) (AnyObject, Selector, CGFloat) -> Void
        let orig = unsafeBitCast(method_getImplementation(m), to: F.self)
        let sel = NSSelectorFromString(name)
        let block: @convention(block) (AnyObject, CGFloat) -> Void = { obj, a in
            if a > 0.01 { ScrollbarChecks.record("NSScrollerImp.\(name) \(String(format: "%.2f", a))") }
            orig(obj, sel, a)
        }
        method_setImplementation(m, imp_implementationWithBlock(block))
    }

    static func run(to output: String) {
        var lines: [String] = []
        defer { try? lines.joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) {
            try? (lines.joined(separator: "\n") + "\n時間切れ").write(toFile: output, atomically: true, encoding: .utf8)
            exit(3)
        }
        lines.append("スクロールバーの出し方(システム設定): \(NSScroller.preferredScrollerStyle == .overlay ? "スクロールしたときだけ(overlay)" : "常に表示(legacy)")")
        lines.append("AppleShowScrollBars: \(UserDefaults.standard.string(forKey: "AppleShowScrollBars") ?? "未設定(自動)")")

        // 名前に flash が付く引数なしのメソッドを全部横取りする(どこから一瞬出しているかを見る)
        func flashMethods(_ cls: AnyClass) -> [String] {
            var n: UInt32 = 0
            guard let list = class_copyMethodList(cls, &n) else { return [] }
            defer { free(list) }
            return (0..<Int(n)).map { NSStringFromSelector(method_getName(list[$0])) }
                .filter { $0.lowercased().contains("flash") }
        }
        var hooked = Set<String>()
        func hookFlash(_ cls: AnyClass?) {
            var c: AnyClass? = cls
            while let k = c, k != NSObject.self {
                let names = flashMethods(k)
                if !names.isEmpty { lines.append("flash の付くメソッド \(NSStringFromClass(k)): \(names.joined(separator: ", "))") }
                for name in names where !name.contains(":") && hooked.insert(NSStringFromClass(k) + name).inserted { hookVoid(k, name) }
                c = class_getSuperclass(k)
            }
        }
        hookFlash(NSClassFromString("NSScrollerImpPair"))
        hookFlash(NSClassFromString("NSOverlayScrollerImp"))
        hookFlash(NSClassFromString("SwiftUI.HostingScrollView") ?? NSClassFromString("_TtC7SwiftUIP33_HostingScrollView"))
        hookAlpha("setKnobAlpha:")
        hookAlpha("setTrackAlpha:")

        let model = PreviewRenderer.makeModel(trusted: true)
        // 一覧がはみ出すように履歴を増やす
        let base = model.entries
        for k in 0..<3 {
            model.entries += base.map { e in
                HistoryEntry(createdAt: e.createdAt.addingTimeInterval(Double(-(k + 1) * 86400 * 2)), sourceText: e.sourceText, sourceLanguage: "en", targetLanguage: "ja", model: "haiku", outputs: ["literal": "…"])
            }
        }
        func scrolls(_ v: NSView) -> [NSScrollView] {
            ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(scrolls)
        }
        let host = NSHostingView(rootView: PreviewRenderer.main(model))
        let win = MainWindow.make(content: host)
        win.passThrough = { [model.inputBoxFrame] }
        win.alphaValue = 0
        win.allowOffscreen = true
        win.ignoresMouseEvents = true
        win.setFrame(NSRect(x: -30000, y: -30000, width: 900, height: 520), display: false)
        host.layoutSubtreeIfNeeded()
        for sv in scrolls(win.contentView!) { hookFlash(type(of: sv)) }
        let frame = NSRect(x: -30000, y: -30000, width: 900, height: 520)
        win.setFrame(frame, display: false)

        func settle(_ t: Double) {
            let end = Date().addingTimeInterval(t)
            while Date() < end {
                while let e = NSApp.nextEvent(matching: .any, until: Date(), inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
        }
        func describe(_ s: NSScrollView) -> String {
            let f = s.convert(s.bounds, to: nil)
            let doc = s.documentView?.frame.height ?? 0
            return "\(type(of: s)) x\(Int(f.minX)) w\(Int(f.width)) h\(Int(f.height)) 中身の高さ \(Int(doc))"
        }
        func knob(_ s: NSScrollView) -> String {
            guard let sc = s.verticalScroller else { return "縦のバー無し" }
            let imp = sc.value(forKey: "scrollerImp") as AnyObject?
            let a = (imp?.value(forKey: "knobAlpha") as? CGFloat) ?? -1
            return "hidden=\(sc.isHidden) style=\(sc.scrollerStyle == .overlay ? "overlay" : "legacy") knobAlpha=\(String(format: "%.2f", a))"
        }

        var ng = 0
        func check(_ ok: Bool, _ text: String) { if !ok { ng += 1 }; lines.append("\(ok ? "OK" : "NG") \(text)") }
        /// 左の履歴の一覧(窓の左端にある、はみ出している方)
        func sidebar() -> NSScrollView? {
            scrolls(win.contentView!).first { !($0 is GrowingScrollView) && $0.convert($0.bounds, to: nil).minX < 1 && ($0.documentView?.frame.height ?? 0) > $0.bounds.height }
        }
        func alpha(_ s: NSScrollView) -> CGFloat {
            let imp = s.verticalScroller?.value(forKey: "scrollerImp") as AnyObject?
            return (imp?.value(forKey: "knobAlpha") as? CGFloat) ?? 0
        }

        /// action の後 1.5 秒、各一覧のつまみの濃さの最大を見る。左の履歴の最大を返す
        @discardableResult
        func scenario(_ title: String, verbose: Bool = false, _ action: () -> Void) -> CGFloat {
            events.removeAll()
            t0 = Date()
            action()
            var peak: [ObjectIdentifier: CGFloat] = [:]
            let end = Date().addingTimeInterval(1.5)
            while Date() < end {
                settle(0.05)
                for s in scrolls(win.contentView!) { peak[ObjectIdentifier(s)] = max(peak[ObjectIdentifier(s), default: 0], alpha(s)) }
            }
            lines.append("")
            lines.append("## \(title)")
            for s in scrolls(win.contentView!) {
                var extra = ""
                if let sc = s.verticalScroller { extra = " つまみの大きさ \(String(format: "%.2f", sc.knobProportion)) 描く部分 \(sc.usableParts == .noScrollerParts ? "無し(つまみは描かれない)" : "あり")" }
                lines.append("- \(describe(s)): つまみの濃さの最大 \(String(format: "%.2f", peak[ObjectIdentifier(s)] ?? 0)) / いま \(knob(s))\(extra)")
            }
            let flashes = events.filter { $0.what.contains("lash") }
            lines.append("flash の呼び出し: \(flashes.isEmpty ? "無し" : flashes.map { String(format: "%.3fs %@", $0.t, $0.what) }.joined(separator: " / "))")
            if verbose {
                var seen = Set<String>()
                for e in flashes where seen.insert(e.what).inserted {
                    lines.append("  \(e.what) の呼び出し元")
                    for f in e.stack.prefix(12) { lines.append("      \(f)") }
                }
            }
            return sidebar().map { peak[ObjectIdentifier($0)] ?? 0 } ?? -1
        }
        func hideAndUnhide() {
            NSApp.hide(nil)
            settle(0.5)
            NSApp.unhideWithoutActivation()
            win.orderFrontRegardless()
        }
        func reorder() {
            win.orderOut(nil)
            settle(0.3)
            win.orderFrontRegardless()
        }

        lines.append("")
        lines.append("# 直す前(macOS のまま)")
        scenario("1. 初めて窓を並べた") {
            win.orderFrontRegardless()
            win.setFrame(frame, display: false)
        }
        settle(1.0)
        let before2 = scenario("2. 窓をしまって並べ直した(orderOut → orderFront)", verbose: true) { reorder() }
        settle(1.0)
        let before3 = scenario("3. アプリを隠して戻した(Kotolumi が窓をしまう・出すのと同じ NSApp.hide → unhide。前には出さない)", verbose: true) { hideAndUnhide() }
        settle(1.0)

        let installed = ScrollerFlash.suppressOnWindowOrderIn()
        lines.append("")
        lines.append("# 直した後(ScrollerFlash.suppressOnWindowOrderIn: \(installed ? "替えた" : "替えられなかった"))")
        check(installed, "窓の order-in でバーを出すメソッド(\(ScrollerFlash.selectorName))を替えられた")
        var after: [CGFloat] = []
        for n in 1...3 {
            after.append(scenario("アプリを隠して戻した \(n) 回目") { hideAndUnhide() })
            settle(0.6)
        }
        after.append(scenario("窓をしまって並べ直した") { reorder() })
        settle(0.6)
        lines.append("")
        check(before2 > 0.5 || before3 > 0.5, "直す前は、窓を出し直すと左の履歴にバーが出ていた(つまみの濃さ \(String(format: "%.2f / %.2f", before2, before3)))")
        check(after.allSatisfy { $0 < 0.01 }, "直した後は、窓を出し直しても左の履歴にバーが出ない(つまみの濃さ \(after.map { String(format: "%.2f", $0) }.joined(separator: ", ")))")

        // スクロールの位置を変えない・スクロールしたときは今までどおり出る
        if let side = sidebar() {
            // 合成のホイールを一覧に直接渡す(画面には送らない)。動かなければ、ホイールと同じく
            // クリップビューを動かして reflectScrolledClipView する(バーの出し方は同じ道を通る)
            var peak: CGFloat = 0
            var how = "合成のホイール"
            let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -120, wheel2: 0, wheel3: 0)!
            let p = side.convert(NSPoint(x: side.bounds.midX, y: side.bounds.midY), to: nil)
            let screenP = win.convertPoint(toScreen: p)
            wheel.location = CGPoint(x: screenP.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screenP.y)
            if let e = NSEvent(cgEvent: wheel) { side.scrollWheel(with: e) }
            var end = Date().addingTimeInterval(0.6)
            while Date() < end { settle(0.03); peak = max(peak, alpha(side)) }
            if side.contentView.bounds.origin.y < 1 {
                how = "クリップビューを 300pt 動かす"
                side.contentView.scroll(to: NSPoint(x: 0, y: 300))
                side.reflectScrolledClipView(side.contentView)
                end = Date().addingTimeInterval(0.6)
                while Date() < end { settle(0.03); peak = max(peak, alpha(side)) }
            }
            let y0 = side.contentView.bounds.origin.y
            check(peak > 0.5, "スクロールしたときは今までどおりバーが出る(\(how)。つまみの濃さの最大 \(String(format: "%.2f", peak))、位置 \(Int(y0))pt)")
            settle(1.2)
            let flash = scenario("スクロールした後に、アプリを隠して戻した") { hideAndUnhide() }
            let y1 = side.contentView.bounds.origin.y
            check(y0 > 1 && abs(y1 - y0) < 0.5, "窓を出し直してもスクロールの位置は変わらない(\(Int(y0))pt → \(Int(y1))pt)")
            check(flash < 0.01, "スクロールした後でも、出し直しただけではバーが出ない(\(String(format: "%.2f", flash)))")
        } else {
            check(false, "左の履歴の一覧が見つからない")
        }
        lines.append("")
        lines.append(ng == 0 ? "OK" : "NG \(ng)")
        lines.append("")
        lines.append("終わり")
    }
}
