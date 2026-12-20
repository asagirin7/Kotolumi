import AppKit

/// 指を止めてから離したときに、一覧が離した後で動かないようにする。
///
/// 本人の操作の記録で分かったこと: 少し動かして指を止め、20〜250 ms ほどしてから離すと、macOS から慣性のイベントは
/// 来ない(momentumPhase は 0 のまま、離したイベントの移動量も 0)のに、AppKit の一覧が離した瞬間から 0.3 秒ほど、
/// 指を止める前の速さで 15〜30pt 流れる。止まっていた間はイベントが来ないので、止める前の速さが残っていると見える。
/// 左の履歴・右の本文の両方で起きる(中身の高さは変わっていない)。この直しの後の記録では、保った 34 回とも流れは 0。
///
/// そこで、離したイベントの時点で指が止まっていた(最後に動いてから stillThreshold 以上たっていた)ら、
/// 離したときの位置を保ち、次のスクロールのイベントが来るまで(長くても holdDuration)動いた分を戻す。
/// 勢いよく弾いて離したとき(止まっていない)は何もしないので、macOS の慣性はそのまま。
@MainActor
final class ScrollStopper {
    static let shared = ScrollStopper()

    /// 最後に動いてからこれ以上たって離したら「止めてから離した」とみなす。動いている間は 8 ms ごとにイベントが来るので、
    /// 2 つ以上来なかったら止まっている。弾いたときは 0〜11 ms
    static let stillThreshold: TimeInterval = 0.02
    /// 位置を保つ長さの上限(流れは 0.3〜0.5 秒で終わる)
    static let holdDuration: TimeInterval = 0.8

    private var lastMoveAt: TimeInterval = 0
    private weak var held: NSClipView?
    private var heldY: CGFloat = 0
    private var holdUntil: TimeInterval = 0
    private var observer: NSObjectProtocol?
    private var restoring = false
    /// 試し・記録用: 戻した回数
    private(set) var restoredCount = 0

    func handle(_ event: NSEvent, in window: NSWindow) {
        guard track(phase: event.phase, momentum: event.momentumPhase, dy: event.scrollingDeltaY, at: event.timestamp),
              let clip = Self.clipView(under: event, in: window) else { return }
        hold(clip, until: ProcessInfo.processInfo.systemUptime + Self.holdDuration)
    }

    /// イベントを 1 つ見て、いま位置を保ち始めるか(離したイベントで、指が止まっていたら true)。
    /// 「動いた」は縦の移動量があるものだけ。macOS は離す直前に縦 0 の changed を送ることがあり、
    /// そこに横の小さな移動量が乗っていても、縦は止まっている
    func track(phase: NSEvent.Phase, momentum: NSEvent.Phase, dy: CGFloat, at t: TimeInterval) -> Bool {
        // 新しいスクロールが始まったら(慣性を含む)保つのをやめる
        if !momentum.isEmpty || phase.contains(.began) || phase.contains(.mayBegin) { release() }
        if phase.contains(.began) || (phase.contains(.changed) && abs(dy) >= 0.5) { lastMoveAt = t }
        guard phase.contains(.ended) || phase.contains(.cancelled) else { return false }
        return shouldHold(endedAt: t)
    }

    /// 離したとき、指が止まっていたか(最後に動いてから stillThreshold 以上)
    func shouldHold(endedAt t: TimeInterval) -> Bool {
        lastMoveAt > 0 && t - lastMoveAt >= Self.stillThreshold
    }

    /// 試し用: 最後に動いた時刻を決める
    func setLastMove(_ t: TimeInterval) { lastMoveAt = t }

    func hold(_ clip: NSClipView, until: TimeInterval) {
        release()
        held = clip
        heldY = clip.bounds.origin.y
        holdUntil = until
        clip.postsBoundsChangedNotifications = true
        observer = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.boundsChanged() }
        }
    }

    private func boundsChanged() {
        guard let clip = held, !restoring else { return }
        if ProcessInfo.processInfo.systemUptime > holdUntil { release(); return }
        let y = clip.bounds.origin.y
        guard abs(y - heldY) > 0.01 else { return }
        restoring = true
        clip.setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: heldY))
        (clip.superview as? NSScrollView)?.reflectScrolledClipView(clip)
        restoring = false
        restoredCount += 1
    }

    func release() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        held = nil
    }

    static func clipView(under event: NSEvent, in window: NSWindow) -> NSClipView? {
        guard let content = window.contentView, let parent = content.superview else { return nil }
        var v = content.hitTest(parent.convert(event.locationInWindow, from: nil))
        while let cur = v {
            if let s = cur as? NSScrollView, s.bounds.height > 80 { return s.contentView }
            v = cur.superview
        }
        return nil
    }
}
