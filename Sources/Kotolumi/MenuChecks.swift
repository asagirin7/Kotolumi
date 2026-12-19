import AppKit
import SwiftUI
import TranslateCore

/// 開発用(--menu-test <dir>): 画面に出さずに確かめる
/// - プルダウンの一覧が開いたときにずれていないか(上下どちらに開くか × 選んでいる行が先頭・中・末尾 × 下の端の行に乗せたまま)
/// - 左下の更新のボタン、設定の「表示言語」
/// - メニューバーのメニューの中身
@MainActor
enum MenuChecks {
    static func run(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var log = "lang \(appLanguageCode)\n"
        log += menuDump()
        for d in [true, false] {
            PreviewRenderer.dark = d
            let sfx = d ? "" : "-light"
            log += popupScroll(dir: dir, suffix: sfx)
            if d {
                // 前の動きと比べる
                DropdownPreview.legacyScroll = true
                log += popupScroll(dir: dir, suffix: "-before")
                DropdownPreview.legacyScroll = false
            }
            // 更新のボタン(古い版で新しい版を見つけたところ)と、その吹き出し
            AppUpdater.shared.previewAvailable("0.4.0")
            let m = PreviewRenderer.makeModel(trusted: true)
            PreviewRenderer.render(PreviewRenderer.main(m), size: CGSize(width: 1000, height: 680), to: dir.appendingPathComponent("update-button\(sfx).png"))
            TipPreview.text = L("新しい版 \("0.4.0") があります")
            let m2 = PreviewRenderer.makeModel(trusted: true)
            PreviewRenderer.render(PreviewRenderer.main(m2), size: CGSize(width: 1000, height: 680), to: dir.appendingPathComponent("update-button-tip\(sfx).png"))
            TipPreview.text = nil
            AppUpdater.shared.previewAvailable(nil)
            let m3 = PreviewRenderer.makeModel(trusted: true)
            PreviewRenderer.render(PreviewRenderer.main(m3), size: CGSize(width: 1000, height: 680), to: dir.appendingPathComponent("update-none\(sfx).png"))
            // 設定の表示言語: 一覧を開いたところ・選んで再起動のボタンが出たところ
            let s = PreviewRenderer.makeModel(trusted: true)
            DropdownPreview.openKey = "displayLanguage"
            PreviewRenderer.render(SettingsView(scrolls: false).environmentObject(s.settings).environmentObject(s).floatLayer(), size: CGSize(width: 660, height: 900),
                                   to: dir.appendingPathComponent("display-language-open\(sfx).png"), fit: true)
            DropdownPreview.openKey = nil
            s.settings.displayLanguage = "en"
            DisplayLanguagePreview.forceRestart = true
            PreviewRenderer.render(SettingsView(scrolls: false).environmentObject(s.settings).environmentObject(s).floatLayer(), size: CGSize(width: 660, height: 900),
                                   to: dir.appendingPathComponent("display-language-restart\(sfx).png"), fit: true)
            DisplayLanguagePreview.forceRestart = false
        }
        try? log.write(to: dir.appendingPathComponent("menu-test.txt"), atomically: true, encoding: .utf8)
        print(log)
    }

    /// メニューの中身(題・キー・押せる相手がいるか)
    static func menuDump() -> String {
        let d = AppDelegate()
        d.buildMainMenu()
        var out = ""
        for top in NSApp.mainMenu?.items ?? [] {
            out += "[\(top.submenu?.title ?? "?")]\n"
            for i in top.submenu?.items ?? [] {
                if i.isSeparatorItem { out += "  ----\n"; continue }
                var key = i.keyEquivalent
                if !key.isEmpty {
                    let m = i.keyEquivalentModifierMask
                    key = (m.contains(.control) ? "⌃" : "") + (m.contains(.option) ? "⌥" : "") + (m.contains(.shift) || key != key.lowercased() ? "⇧" : "") + (m.contains(.command) ? "⌘" : "") + key.uppercased()
                }
                let sel = i.action.map { NSStringFromSelector($0) } ?? "-"
                out += "  \(i.title)  \(key)  \(sel) target=\(i.target.map { String(describing: type(of: $0)) } ?? "responder")\n"
            }
        }
        out += "windowsMenu=\(NSApp.windowsMenu?.title ?? "nil")\n"
        return out
    }

    /// 一覧のずれ: 上の端・下の端のボタンから開き、選んでいる行と乗せた行を変えて、スクロールの位置を測る
    static func popupScroll(dir: URL, suffix: String) -> String {
        var out = ""
        let langs = Language.all
        for top in [true, false] {
            for (selName, sel) in [("first", 0), ("mid", langs.count / 2), ("last", langs.count - 1)] {
                for hoverEdge in [false, true] {
                    let items = langs.enumerated().map { i, l in PopupItem.item(l.name, id: l.code, checked: i == sel) {} }
                    DropdownPreview.openKey = "probe"
                    // 下の端の行(半分切れて見える行)に乗せた形: 窓の高さ 360 で一覧に 9 行半が見え、10 行目が半分切れる
                    DropdownPreview.lateHighlight = hoverEdge ? 9 : nil
                    let view = PopupProbe(top: top, items: items).floatLayer()
                    let name = "popup-scroll-\(top ? "down" : "up")-\(selName)\(hoverEdge ? "-hover" : "")\(suffix)"
                    let offset = renderMeasuring(view, size: CGSize(width: 360, height: 360), to: dir.appendingPathComponent(name + ".png"))
                    out += "\(name): scrollY=\(offset.map { String(format: "%.1f", $0) } ?? "none")\n"
                }
            }
        }
        DropdownPreview.openKey = nil
        DropdownPreview.lateHighlight = nil
        return out
    }

    /// 描いて、一覧(中の NSScrollView)のスクロールの位置を返す
    static func renderMeasuring<V: View>(_ view: V, size: CGSize, to url: URL) -> CGFloat? {
        let dark = PreviewRenderer.dark
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: AnyView(view).environment(\.colorScheme, dark ? .dark : .light))
        host.appearance = appearance
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        host.layoutSubtreeIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
        func find(_ v: NSView) -> NSScrollView? {
            if let s = v as? NSScrollView { return s }
            for c in v.subviews { if let s = find(c) { return s } }
            return nil
        }
        guard let sv = find(host) else { return nil }
        return sv.contentView.bounds.origin.y
    }
}

private struct PopupProbe: View {
    let top: Bool
    let items: [PopupItem]

    var body: some View {
        VStack(alignment: .leading) {
            if !top { Spacer() }
            Dropdown(items: { items }, label: {
                Text(verbatim: "日本語 ⌄").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Theme.control))
            }, previewKey: "probe")
            .fixedSize()
            if top { Spacer() }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.window)
    }
}
