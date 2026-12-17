import AppKit
import ApplicationServices

/// 開発用: いろいろな作り方の窓を画面の外に置き、自分の窓の信号機の大きさを AX で読む。
/// `--ax-window-experiment <file>`。窓は画面の外(見えない所)にだけ置く。
final class OffscreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

enum AXWindowExperiment {
    struct Variant {
        let name: String
        let configure: (NSWindow) -> Void
    }

    static func run(output: String) {
        let variants: [Variant] = [
            Variant(name: "titled-plain") { _ in },
            Variant(name: "fullsize-transparent") { w in
                w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
            },
            Variant(name: "fullsize-transparent+toolbar-unified(empty)") { w in
                w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
                w.toolbar = NSToolbar(identifier: "e1"); w.toolbarStyle = .unified
            },
            Variant(name: "toolbar-unified(empty) not transparent") { w in
                w.titleVisibility = .hidden
                w.toolbar = NSToolbar(identifier: "e2"); w.toolbarStyle = .unified
            },
            Variant(name: "toolbar-unified(with item)") { w in
                w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
                let tb = NSToolbar(identifier: "e3")
                tb.delegate = ToolbarDelegate.shared
                w.toolbar = tb; w.toolbarStyle = .unified
            },
            Variant(name: "toolbar-unifiedCompact(empty)") { w in
                w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
                w.toolbar = NSToolbar(identifier: "e4"); w.toolbarStyle = .unifiedCompact
            },
            Variant(name: "toolbar-expanded(empty)") { w in
                w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
                w.toolbar = NSToolbar(identifier: "e5"); w.toolbarStyle = .expanded
            },
        ]
        var windows: [(String, NSWindow)] = []
        for (i, v) in variants.enumerated() {
            let w = OffscreenWindow(contentRect: NSRect(x: -6000 - CGFloat(i) * 1100, y: -6000, width: 900, height: 600),
                                    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                    backing: .buffered, defer: false)
            w.title = v.name
            v.configure(w)
            w.contentView = NSView()
            w.isReleasedWhenClosed = false
            w.orderFrontRegardless()
            w.setFrameOrigin(NSPoint(x: -6000 - CGFloat(i) * 1100, y: -6000))
            windows.append((v.name, w))
        }
        var lines: [String] = ["trusted: \(AXIsProcessTrusted())"]
        for (name, w) in windows {
            let b = w.standardWindowButton(.closeButton)
            lines.append("view: \(name) close.frame=\(b.map { NSStringFromRect($0.frame) } ?? "nil")")
        }
        let pid = getpid()
        let done = DispatchSemaphore(value: 0)
        var axLines: [String] = []
        DispatchQueue.global().async {
            let ax = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(ax, 2.0)
            var v: CFTypeRef?
            if AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &v) == .success, let wins = v as? [AXUIElement] {
                for w in wins {
                    var t: CFTypeRef?; AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &t)
                    var c: CFTypeRef?
                    guard AXUIElementCopyAttributeValue(w, kAXCloseButtonAttribute as CFString, &c) == .success, let cb = c else { continue }
                    var s: CFTypeRef?; AXUIElementCopyAttributeValue(cb as! AXUIElement, kAXSizeAttribute as CFString, &s)
                    var sz = CGSize.zero; if let s { AXValueGetValue(s as! AXValue, .cgSize, &sz) }
                    var wp: CFTypeRef?; AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &wp)
                    var bp: CFTypeRef?; AXUIElementCopyAttributeValue(cb as! AXUIElement, kAXPositionAttribute as CFString, &bp)
                    var p1 = CGPoint.zero, p2 = CGPoint.zero
                    if let wp { AXValueGetValue(wp as! AXValue, .cgPoint, &p1) }
                    if let bp { AXValueGetValue(bp as! AXValue, .cgPoint, &p2) }
                    axLines.append("ax: \((t as? String) ?? "?") close=(\(p2.x - p1.x),\(p2.y - p1.y)) \(sz.width)x\(sz.height)")
                }
            } else {
                axLines.append("ax: 窓を読めない")
            }
            done.signal()
        }
        let deadline = Date().addingTimeInterval(8)
        while done.wait(timeout: .now()) == .timedOut && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        lines += axLines
        for (_, w) in windows { w.orderOut(nil) }
        try? lines.joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8)
    }
}

final class ToolbarDelegate: NSObject, NSToolbarDelegate {
    static let shared = ToolbarDelegate()
    let id = NSToolbarItem.Identifier("probe")
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, id] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, id] }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        item.label = "x"
        return item
    }
}
