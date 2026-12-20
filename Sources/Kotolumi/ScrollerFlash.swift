import AppKit
import ObjectiveC

/// 窓を出しただけでは、スクロールバーを出さない。
///
/// macOS は窓を並べ直す(order-in)たびに、窓の中の NSScrollView のスクロールバー(スクロールしたときだけ出す形)を
/// 一瞬出して消す。NSScrollView が窓の order-in の知らせを `_ensureOverlayScrollerFlashForWindowOrderIn:` で受け、
/// `NSScrollerImpPair._flashScrollersIfNewlyVisible` → `flashScrollers` と進む(--scrollbar-test で確かめた)。
/// Kotolumi は窓を何度もしまって(NSApp.hide)出し直すので、触っていない履歴の一覧にバーが毎回出て見える。
///
/// そこで、その知らせを受けるメソッドだけを何もしないものに替える。
/// - スクロールしたときに出て消える動き、システム設定の「常に表示」は変わらない(別の道を通る)
/// - スクロールの位置は動かさない
/// - メソッドが無い・形が違う macOS では何もしない(その mac では macOS のままの動きになる)
enum ScrollerFlash {
    static let selectorName = "_ensureOverlayScrollerFlashForWindowOrderIn:"
    nonisolated(unsafe) private(set) static var installed = false

    /// アプリの始めに 1 回呼ぶ。替えられたら true
    @discardableResult
    static func suppressOnWindowOrderIn() -> Bool {
        if installed { return true }
        let sel = NSSelectorFromString(selectorName)
        guard let m = class_getInstanceMethod(NSScrollView.self, sel),
              method_getNumberOfArguments(m) == 3 else { return false }
        let ret = method_copyReturnType(m)
        defer { free(ret) }
        guard String(cString: ret) == "v" else { return false }
        let block: @convention(block) (NSScrollView, AnyObject?) -> Void = { _, _ in }
        method_setImplementation(m, imp_implementationWithBlock(block))
        installed = true
        return true
    }
}
