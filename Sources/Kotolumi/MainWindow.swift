import AppKit
import SwiftUI

/// 翻訳の窓(本物と試しで同じ作りにする)。
/// 中身を信号機の帯(タイトルバーとツールバー、上端の 52pt)の下まで広げているので、上の入力欄の上半分は帯に重なる。
/// 帯の中のクリックは中身の当たり判定に関わらず窓が受け取り(窓の移動・ダブルクリックで拡大)、欄に届かない。
/// カーソルも帯の上では矢印に戻される。そこで passThrough の場所(入力欄)だけは、帯ではなく中身に渡す
final class MainWindow: NSWindow {
    /// 帯を飛ばして中身に渡す場所(中身の左上を原点とする座標)
    var passThrough: () -> [CGRect] = { [] }
    /// 帯の代わりに押させている中身の view(離すまで同じ view に送る)
    private weak var redirected: NSView?

    /// 帯(中身の上端から)の高さ
    var bandHeight: CGFloat { frame.height - contentLayoutRect.height }

    /// 窓の座標の点が帯の中で、かつ passThrough の中なら、そこにある中身の view
    func redirectTarget(at locationInWindow: NSPoint) -> NSView? {
        guard let content = contentView, let parent = content.superview else { return nil }
        let p = content.convert(locationInWindow, from: nil)
        let top = CGPoint(x: p.x, y: content.isFlipped ? p.y : content.bounds.height - p.y)
        guard top.y < bandHeight, passThrough().contains(where: { $0.contains(top) }) else { return nil }
        return content.hitTest(parent.convert(locationInWindow, from: nil))
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            // 帯が横取りするのは書く面と下敷きだけ(SwiftUI のボタンは帯の中でもそのまま押せる)
            if let target = redirectTarget(at: event.locationInWindow), Self.isTextArea(target) {
                redirected = target
                if !isKeyWindow { makeKey() }
                // 書く面ならフォーカスを置く(ふつうはクリックで窓が行うこと)。下敷きは自分でフォーカスを移す
                if target is NSTextView { makeFirstResponder(target) }
                target.mouseDown(with: event)
                return
            }
        case .leftMouseDragged:
            if let r = redirected { r.mouseDragged(with: event); return }
        case .leftMouseUp:
            if let r = redirected { redirected = nil; r.mouseUp(with: event); return }
        case .mouseMoved, .cursorUpdate, .mouseEntered, .mouseExited:
            super.sendEvent(event)
            // 帯の上でも、欄の中は I 字・ボタンは指マークにする
            if let target = redirectTarget(at: event.locationInWindow) {
                (Self.isTextArea(target) ? NSCursor.iBeam : NSCursor.pointingHand).set()
            } else {
                updateCursor(at: event.locationInWindow)
            }
            return
        default:
            break
        }
        super.sendEvent(event)
    }

    /// I 字は入力欄の書く面の上だけ。押せるもの(SwiftUI の pointerStyle)は指マークのまま、それ以外は矢印に戻す。
    /// 入力欄(SubmitTextView・下敷き)は自分では I 字にしないので、ここでマウスの下の物を見て決める
    func updateCursor(at locationInWindow: NSPoint) {
        guard let content = contentView, let parent = content.superview else { return }
        let hit = content.hitTest(parent.convert(locationInWindow, from: nil))
        if let hit, Self.isEditableArea(hit) {
            setCursor(.iBeam)
        } else if currentCursor == NSCursor.iBeam, !(hit is NSTextView) {
            // 欄から出たのに I 字が残っている(ボタンの上なら SwiftUI が指マークにしているので触らない)
            setCursor(.arrow)
        }
    }

    /// 試し用: 本物のカーソルを替えずに、替えようとしたものをここに残す
    nonisolated(unsafe) static var testCursor: NSCursor??
    private var currentCursor: NSCursor? { Self.testCursor ?? NSCursor.current }
    private func setCursor(_ c: NSCursor) {
        if Self.testCursor != nil { Self.testCursor = .some(c) } else { c.set() }
    }

    /// 入力欄の書く面・枠・下敷き(I 字にする所)か。結果の本文(選べるだけの文字)は自分で決める
    static func isEditableArea(_ v: NSView) -> Bool {
        if let tv = v as? NSTextView { return tv.isEditable }
        if let sv = v as? NSScrollView { return (sv.documentView as? NSTextView)?.isEditable == true }
        if let cv = v as? NSClipView { return (cv.documentView as? NSTextView)?.isEditable == true }
        return v is FocusBackdrop.V
    }

    /// 書く面・欄の下敷き(I 字にする所)か。それ以外(SwiftUI のボタン)は指マーク
    static func isTextArea(_ v: NSView) -> Bool {
        v is NSTextView || v is NSScrollView || v is NSClipView || v is FocusBackdrop.V
    }

    /// 試し用: 画面の外に置いたままにする(画面の中へ戻さない)
    var allowOffscreen = false

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        allowOffscreen ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }

    /// 本物の窓と同じ作り(試しでも同じものを使う)
    static func make(content: NSView) -> MainWindow {
        let w = MainWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.title = "Kotolumi"
        w.isMovableByWindowBackground = true
        w.backgroundColor = Theme.nsWindow
        w.minSize = NSSize(width: 760, height: 460)
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.moveToActiveSpace]
        // 空のツールバーを付ける。ツールバーの無い窓は信号機が詰まって小さく見えるため(ふつうの mac の窓と同じ置き方にする)
        let toolbar = NSToolbar(identifier: "KotolumiMain")
        toolbar.displayMode = .iconOnly
        w.toolbar = toolbar
        w.toolbarStyle = .unified
        w.titlebarSeparatorStyle = .none
        // 帯の上の入力欄でカーソルを I 字にするため、マウスの動きを受ける
        w.acceptsMouseMovedEvents = true
        w.contentView = content
        return w
    }
}
