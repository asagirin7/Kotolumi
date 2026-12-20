import AppKit
import TranslateCore

/// --scroll-end-test: 指を止めてから離したとき、離した後に一覧を流さない直し(ScrollStopper)を、画面に出さずに確かめる。
/// イベントの並びは本人の操作の記録から写した形
@MainActor
enum ScrollEndChecks {
    static func run(to output: String) {
        var lines: [String] = []
        var ng = 0
        defer { try? (lines + [ng == 0 ? "OK" : "NG \(ng)"]).joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8) }
        func check(_ ok: Bool, _ t: String) { if !ok { ng += 1 }; lines.append("\(ok ? "OK" : "NG") \(t)") }
        func settle(_ t: Double) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
        let st = ScrollStopper.shared

        /// 少し動かして(8 ms ごとに dy)、最後に動いてから still 秒後に離す。zeroChangedBefore なら離す前に縦 0 の changed を挟む
        func gesture(still: Double, zeroChangedBefore: Bool = false, momentumAfter: Bool = false) -> Bool {
            var t = 1000.0
            _ = st.track(phase: .mayBegin, momentum: [], dy: 0, at: t)
            t += 0.015; _ = st.track(phase: .began, momentum: [], dy: -1, at: t)
            for _ in 0..<15 { t += 0.008; _ = st.track(phase: .changed, momentum: [], dy: -2, at: t) }
            if zeroChangedBefore { _ = st.track(phase: .changed, momentum: [], dy: 0, at: t + still * 0.9) }
            let hold = st.track(phase: .ended, momentum: [], dy: 0, at: t + still)
            if momentumAfter { _ = st.track(phase: [], momentum: .began, dy: -5, at: t + still + 0.008) }
            return hold
        }
        check(gesture(still: 0.184, zeroChangedBefore: true), "止めて 184 ms 後に離した(離す前に縦 0 の changed が来る)→ 位置を保つ")
        check(gesture(still: 0.142), "止めて 142 ms 後に離した → 保つ")
        check(gesture(still: 0.023), "止めて 23 ms 後に離した(イベント 2 つ分来ない)→ 保つ")
        check(!gesture(still: 0.008, momentumAfter: true), "弾いて離した(8 ms)→ 保たない(macOS の慣性のまま)")
        check(!gesture(still: 0.0), "動かしながら離した(0 ms)→ 保たない")
        check(!gesture(still: 0.011), "動かしながら離した(11 ms)→ 保たない")

        // 保っている間の動き
        let win = NSWindow(contentRect: NSRect(x: -32000, y: -30000, width: 400, height: 500), styleMask: [.borderless], backing: .buffered, defer: false)
        let plain = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 500))
        plain.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 4000))
        win.contentView = plain
        plain.contentView.scroll(to: NSPoint(x: 0, y: 200)); plain.reflectScrolledClipView(plain.contentView)
        st.hold(plain.contentView, until: ProcessInfo.processInfo.systemUptime + 0.5)
        for k in 1...10 { plain.contentView.setBoundsOrigin(NSPoint(x: 0, y: 200 + CGFloat(k) * 2)); settle(0.016) }
        check(abs(plain.contentView.bounds.origin.y - 200) < 0.01, "保っている間は流れても離した位置のまま: \(plain.contentView.bounds.origin.y)")
        _ = st.track(phase: [], momentum: .began, dy: -5, at: 2000)
        plain.contentView.scroll(to: NSPoint(x: 0, y: 260))
        check(abs(plain.contentView.bounds.origin.y - 260) < 0.01, "慣性が始まったら保つのをやめる")
        st.hold(plain.contentView, until: ProcessInfo.processInfo.systemUptime + 0.5)
        _ = st.track(phase: .began, momentum: [], dy: -1, at: 2001)
        plain.contentView.scroll(to: NSPoint(x: 0, y: 280))
        check(abs(plain.contentView.bounds.origin.y - 280) < 0.01, "次のスクロールが始まったら保つのをやめる")
        st.hold(plain.contentView, until: ProcessInfo.processInfo.systemUptime + 0.1)
        settle(0.2)
        plain.contentView.scroll(to: NSPoint(x: 0, y: 300))
        check(abs(plain.contentView.bounds.origin.y - 300) < 0.01, "保つのは長くても決めた時間まで")
        st.release()
    }
}
