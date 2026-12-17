import AppKit
import ApplicationServices

/// 開発用: Kotolumi の入力欄にフォーカスを移し、キャレットの位置を AX で読んでファイルに書く。
/// `--ax-caret <file> [文字]` で、署名済みの写しから走らせる(アクセシビリティの許可が要る)。
/// 文字を渡すと欄に入れて末尾で測り、最後に欄を空に戻す。
enum AXCaretProbe {
    static func run(output: String, text: String?) {
        var lines: [String] = ["trusted: \(AXIsProcessTrusted())"]
        defer { try? lines.joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8) }
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "dev.nao.Kotolumi" && $0.processIdentifier != getpid() }) else {
            lines.append("Kotolumi が動いていない"); return
        }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 1.0)
        guard let win = (attr(ax, kAXWindowsAttribute) as? [AXUIElement])?.first else { lines.append("窓なし"); return }
        let wp = point(attr(win, kAXPositionAttribute)) ?? .zero
        var area: AXUIElement?
        walk(win, depth: 0) { e in
            if area == nil, (attr(e, kAXRoleAttribute) as? String) == "AXTextArea" { area = e }
        }
        guard let area else { lines.append("入力欄(AXTextArea)が見つからない"); return }
        // 欄の外側の枠(スクロールの領域)
        var scrollRect = CGRect.zero
        if let parent = attr(area, kAXParentAttribute) {
            let pe = parent as! AXUIElement
            scrollRect = CGRect(origin: point(attr(pe, kAXPositionAttribute)) ?? .zero, size: size(attr(pe, kAXSizeAttribute)) ?? .zero)
        }
        AXUIElementSetAttributeValue(area, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        report("空", area: area, scrollRect: scrollRect, wp: wp, into: &lines)

        if let text {
            // 1 行目を入れてから、改行を 1 回ずつ打つ。打つたびに 15ms ごとに 1 行目の文字と欄の上端を読み、ずれを探す
            let parts = text.components(separatedBy: "\n")
            insert(parts[0], into: area)
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            let base = firstCharRect(area)
            let baseBox = parentRect(area)
            lines.append(String(format: "1 行目の文字: y=%.1f 欄の上端: y=%.1f", base.minY - wp.y, baseBox.minY - wp.y))
            var maxShift: CGFloat = 0
            var maxBoxShift: CGFloat = 0
            for (k, part) in parts.dropFirst().enumerated() {
                insert("\n" + part, into: area)
                var ys: [CGFloat] = []
                for _ in 0..<14 {
                    RunLoop.current.run(until: Date().addingTimeInterval(0.015))
                    let r = firstCharRect(area)
                    let box = parentRect(area)
                    ys.append(r.minY)
                    maxShift = max(maxShift, abs(r.minY - base.minY))
                    maxBoxShift = max(maxBoxShift, abs(box.minY - baseBox.minY))
                }
                let box = parentRect(area)
                lines.append(String(format: "改行 %d 回目: 1 行目の y の幅 %.1f〜%.1f、欄の高さ %.0f", k + 1, (ys.min() ?? 0) - wp.y, (ys.max() ?? 0) - wp.y, box.height))
            }
            lines.append(String(format: "1 行目の文字のずれ(最大): %.1fpt、欄の上端のずれ(最大): %.1fpt", maxShift, maxBoxShift))
            report("\(parts.count) 行", area: area, scrollRect: parentRect(area), wp: wp, into: &lines)
            // アプリを前に出して窓を key にし、アプリの中の記録でキャレットの見え方を見る
            lines.append("MARK 前に出す(\(parts.count) 行)")
            mark("front-multi")
            app.activate()
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            AXUIElementSetAttributeValue(area, kAXValueAttribute as CFString, "" as CFString)
            mark("front-empty")
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            mark("end")
            report("空に戻した後", area: area, scrollRect: parentRect(area), wp: wp, into: &lines)
        }
    }

    /// 長い日本語を入れ、文字が欄の左上から詰まり、右端近くまで使うかを測る。窓の幅を狭めて・戻してもう一度測る
    static func runLayout(output: String) {
        var lines: [String] = []
        defer { try? lines.joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8) }
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "dev.nao.Kotolumi" && $0.processIdentifier != getpid() }) else {
            lines.append("Kotolumi が動いていない"); return
        }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 1.0)
        var win: AXUIElement?
        var area: AXUIElement?
        for _ in 0..<12 where area == nil {
            for w in (attr(ax, kAXWindowsAttribute) as? [AXUIElement]) ?? [] where area == nil {
                walk(w, depth: 0) { e in if area == nil, (attr(e, kAXRoleAttribute) as? String) == "AXTextArea" { area = e; win = w } }
            }
            if area == nil { RunLoop.current.run(until: Date().addingTimeInterval(0.25)) }
        }
        guard let win, let area else {
            lines.append("入力欄が見つからない(窓 \(((attr(ax, kAXWindowsAttribute) as? [AXUIElement]) ?? []).count) 枚)")
            for w in (attr(ax, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
                var n = 0
                walk(w, depth: 0) { e in
                    n += 1
                    if n < 60 { lines.append("  \(attr(e, kAXRoleAttribute) as? String ?? "?") \(attr(e, kAXTitleAttribute) as? String ?? "") \(attr(e, kAXDescriptionAttribute) as? String ?? "") \(size(attr(e, kAXSizeAttribute)).map { "\(Int($0.width))x\(Int($0.height))" } ?? "")") }
                }
            }
            return
        }
        AXUIElementSetAttributeValue(area, kAXValueAttribute as CFString, "" as CFString)
        AXUIElementSetAttributeValue(area, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        measure("空", win: win, area: area, into: &lines)
        let long = String(repeating: "本日は晴天なり。来週から出張で大阪に行き、そのあと東京に戻って会議に出ます。資料は前日までに共有してください。", count: 4)
        insert(long, into: area)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        measure("長い日本語(\(long.count) 字)", win: win, area: area, into: &lines)
        let ws = size(attr(win, kAXSizeAttribute)) ?? .zero
        func resize(_ w: CGFloat) {
            var sz = CGSize(width: w, height: ws.height)
            var settable: DarwinBoolean = false
            AXUIElementIsAttributeSettable(win, kAXSizeAttribute as CFString, &settable)
            let full = (attr(win, "AXFullScreen") as? Bool) ?? false
            var err = AXError.failure
            if let v = AXValueCreate(.cgSize, &sz) { err = AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, v) }
            lines.append("幅を \(Int(w)) に: 結果 \(err.rawValue) 変えられる=\(settable.boolValue) 全画面=\(full)")
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        resize(max(760, ws.width - 600))
        measure("窓を狭めた", win: win, area: area, into: &lines)
        resize(ws.width)
        measure("窓を元の幅に戻した", win: win, area: area, into: &lines)
        AXUIElementSetAttributeValue(area, kAXValueAttribute as CFString, "" as CFString)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        measure("空に戻した", win: win, area: area, into: &lines)
    }

    /// 1 文字ずつの位置から、行ごとの左右と上下を出す。送るボタンの位置を欄の右下の目安にする
    private static func measure(_ label: String, win: AXUIElement, area: AXUIElement, into lines: inout [String]) {
        let wp = point(attr(win, kAXPositionAttribute)) ?? .zero
        let ws = size(attr(win, kAXSizeAttribute)) ?? .zero
        let n = (attr(area, kAXNumberOfCharactersAttribute) as? Int) ?? 0
        let ap = point(attr(area, kAXPositionAttribute)) ?? .zero
        let asz = size(attr(area, kAXSizeAttribute)) ?? .zero
        var send = CGRect.null
        walk(win, depth: 0) { e in
            if send.isNull, (attr(e, kAXRoleAttribute) as? String) == "AXButton",
               ((attr(e, kAXHelpAttribute) as? String) ?? "").contains("⌘↩") || ((attr(e, kAXDescriptionAttribute) as? String) ?? "").contains("訳す") {
                send = CGRect(origin: point(attr(e, kAXPositionAttribute)) ?? .zero, size: size(attr(e, kAXSizeAttribute)) ?? .zero)
            }
        }
        var rows: [(minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat)] = []
        for i in 0..<n {
            var r = CFRange(location: i, length: 1)
            guard let rv = AXValueCreate(.cfRange, &r) else { continue }
            var out: CFTypeRef?
            guard AXUIElementCopyParameterizedAttributeValue(area, kAXBoundsForRangeParameterizedAttribute as CFString, rv, &out) == .success,
                  let out, CFGetTypeID(out) == AXValueGetTypeID() else { continue }
            var rect = CGRect.null
            AXValueGetValue(out as! AXValue, .cgRect, &rect)
            guard rect.width > 0 else { continue }
            if let last = rows.last, abs(last.minY - rect.minY) < 2 {
                rows[rows.count - 1] = (min(last.minX, rect.minX), max(last.maxX, rect.maxX), last.minY, max(last.maxY, rect.maxY))
            } else {
                rows.append((rect.minX, rect.maxX, rect.minY, rect.maxY))
            }
        }
        func f(_ v: CGFloat) -> String { String(format: "%.0f", v) }
        var s = "[\(label)] 窓 \(f(ws.width))x\(f(ws.height)) 文字の面 x=\(f(ap.x - wp.x))〜\(f(ap.x + asz.width - wp.x)) y=\(f(ap.y - wp.y)) 高さ \(f(asz.height))"
        if !send.isNull { s += " 送るボタン x〜\(f(send.maxX - wp.x)) y=\(f(send.minY - wp.y))〜\(f(send.maxY - wp.y))" }
        if let first = rows.first, let last = rows.last {
            let widest = rows.map(\.maxX).max() ?? 0
            s += " | \(rows.count) 行 1 行目 x=\(f(first.minX - wp.x)) y=\(f(first.minY - wp.y)) 行の右端の最大 \(f(widest - wp.x)) 最後の行の下 \(f(last.maxY - wp.y))"
            if !send.isNull {
                s += " → 文字の右端と送るボタンの右端の差 \(f(send.maxX - widest))pt、最後の行の下と送るボタンの上の差 \(f(send.minY - last.maxY))pt"
            }
        }
        lines.append(s)
    }

    /// アプリの中の記録に区切りを書く
    private static func mark(_ s: String) {
        if let fh = FileHandle(forWritingAtPath: "/tmp/qt-input-debug.txt") {
            fh.seekToEndOfFile(); fh.write(Data("--- \(s)\n".utf8)); fh.closeFile()
        }
    }

    /// キャレットの位置に文字を入れる(打ったのと同じく、変更の知らせが出る)
    private static func insert(_ s: String, into area: AXUIElement) {
        AXUIElementSetAttributeValue(area, kAXSelectedTextAttribute as CFString, s as CFString)
    }

    private static func firstCharRect(_ area: AXUIElement) -> CGRect {
        var r = CFRange(location: 0, length: 1)
        guard let rv = AXValueCreate(.cfRange, &r) else { return .null }
        var out: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(area, kAXBoundsForRangeParameterizedAttribute as CFString, rv, &out) == .success,
              let out, CFGetTypeID(out) == AXValueGetTypeID() else { return .null }
        var rect = CGRect.null
        AXValueGetValue(out as! AXValue, .cgRect, &rect)
        return rect
    }

    private static func parentRect(_ area: AXUIElement) -> CGRect {
        guard let parent = attr(area, kAXParentAttribute) else { return .zero }
        let pe = parent as! AXUIElement
        return CGRect(origin: point(attr(pe, kAXPositionAttribute)) ?? .zero, size: size(attr(pe, kAXSizeAttribute)) ?? .zero)
    }

    private static func report(_ label: String, area: AXUIElement, scrollRect: CGRect, wp: CGPoint, into lines: inout [String]) {
        let ap = point(attr(area, kAXPositionAttribute)) ?? .zero
        let asz = size(attr(area, kAXSizeAttribute)) ?? .zero
        let focused = (attr(area, kAXFocusedAttribute) as? Bool) ?? false
        let lineNo = attr(area, kAXInsertionPointLineNumberAttribute) as? Int ?? -1
        var sel = CFRange(location: 0, length: 0)
        if let v = attr(area, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cfRange, &sel) }
        var caret = CGRect.null
        var r = CFRange(location: sel.location, length: 0)
        if let rv = AXValueCreate(.cfRange, &r) {
            var out: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(area, kAXBoundsForRangeParameterizedAttribute as CFString, rv, &out) == .success,
               let out, CFGetTypeID(out) == AXValueGetTypeID() {
                AXValueGetValue(out as! AXValue, .cgRect, &caret)
            }
        }
        let inside = !caret.isNull && scrollRect.insetBy(dx: -1, dy: -1).contains(CGPoint(x: caret.minX, y: caret.midY))
        func rel(_ r: CGRect) -> String { String(format: "(%.0f,%.0f %.0fx%.0f)", r.minX - wp.x, r.minY - wp.y, r.width, r.height) }
        lines.append("[\(label)] focused=\(focused) line=\(lineNo) sel=\(sel.location) 欄=\(rel(scrollRect)) textview=\(rel(CGRect(origin: ap, size: asz))) caret=\(caret.isNull ? "なし" : rel(caret)) 欄の中=\(inside)")
    }

    private static func walk(_ e: AXUIElement, depth: Int, _ visit: (AXUIElement) -> Void) {
        guard depth < 14 else { return }
        visit(e)
        for c in (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(c, depth: depth + 1, visit) }
    }

    private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private static func point(_ v: CFTypeRef?) -> CGPoint? {
        guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        AXValueGetValue(v as! AXValue, .cgPoint, &p)
        return p
    }

    private static func size(_ v: CFTypeRef?) -> CGSize? {
        guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        AXValueGetValue(v as! AXValue, .cgSize, &s)
        return s
    }
}
