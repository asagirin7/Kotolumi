import AppKit
import SwiftUI
import TranslateCore

/// 画像の拡大表示(窓の中に重ねて出す)。原文の画像と「画像のまま」の訳の画像を、同じ位置・倍率のまま切り替えられる。
/// ピンチ・スクロール・ドラッグで拡大と移動、ダブルクリックで「全体 ↔ 2 倍」。esc・幕のクリック・× で閉じる
struct ImageViewerState: Equatable {
    var entryID: UUID
    var index: Int
    /// 訳を描いた画像を見せる
    var translated: Bool
}

/// 拡大表示の倍率を、SwiftUI の操作と中の NSScrollView の間でやり取りする
@MainActor
final class ViewerZoom: ObservableObject {
    @Published private(set) var magnification: CGFloat = 1
    @Published private(set) var fitMagnification: CGFloat = 1
    /// 窓に合わせた倍率のまま(窓の大きさが変われば合わせ直す)
    @Published private(set) var isFit = true
    weak var scrollView: NSScrollView?

    static let maxMagnification: CGFloat = 8
    var minMagnification: CGFloat { min(fitMagnification, 1) * 0.5 }

    var percentText: String { "\(Int((magnification * 100).rounded()))%" }

    func attach(_ s: NSScrollView) { scrollView = s }

    /// 中の大きさが決まった・変わったとき。全体表示のままなら合わせ直す
    func layoutChanged(fit: CGFloat) {
        fitMagnification = fit
        scrollView?.minMagnification = minMagnification
        scrollView?.maxMagnification = Self.maxMagnification
        if isFit { set(fit, fitMode: true) } else { magnification = scrollView?.magnification ?? magnification }
    }

    /// ピンチ・ダブルクリックなどで倍率が変わった(中から)
    func magnificationChanged() {
        guard let s = scrollView else { return }
        magnification = s.magnification
        isFit = abs(s.magnification - fitMagnification) < 0.005
    }

    private func set(_ m: CGFloat, fitMode: Bool, at point: NSPoint? = nil, animated: Bool = false) {
        guard let s = scrollView else { return }
        let v = min(max(m, minMagnification), Self.maxMagnification)
        let center = point ?? NSPoint(x: s.contentView.bounds.midX, y: s.contentView.bounds.midY)
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                ctx.allowsImplicitAnimation = true
                s.animator().setMagnification(v, centeredAt: center)
            }
        } else {
            s.setMagnification(v, centeredAt: center)
        }
        magnification = v
        isFit = fitMode
    }

    func zoomIn() { set(nextStep(up: true), fitMode: false, animated: true) }
    func zoomOut() {
        let next = nextStep(up: false)
        set(next, fitMode: next <= fitMagnification + 0.005 && magnification > fitMagnification, animated: true)
    }
    func fit() { set(fitMagnification, fitMode: true, animated: true) }
    func actualSize() { set(1, fitMode: abs(fitMagnification - 1) < 0.005, animated: true) }

    /// ダブルクリック: 全体表示なら押した所を中心に 2 倍(全体が 2 倍より大きければ 1.5 倍の段)、拡大中なら全体表示へ
    func toggle(at point: NSPoint) {
        if isFit || magnification <= fitMagnification + 0.005 {
            set(max(fitMagnification * 2, 1), fitMode: false, at: point, animated: true)
        } else {
            fit()
        }
    }

    /// 段: 25 50 75 100 150 200 300 400 600 800%(全体表示の倍率も段に入れる)
    private func nextStep(up: Bool) -> CGFloat {
        let steps = ([0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4, 6, 8] + [fitMagnification]).sorted()
        if up { return steps.first { $0 > magnification + 0.005 } ?? Self.maxMagnification }
        return steps.last { $0 < magnification - 0.005 } ?? minMagnification
    }
}

/// 拡大表示の重ね表示
struct ImageViewerOverlay: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            if let state = model.viewer, let entry = model.entries.first(where: { $0.id == state.entryID }) {
                ImageViewer(state: state, entry: entry)
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.viewer?.entryID)
        .ignoresSafeArea()
    }
}

private struct ImageViewer: View {
    @EnvironmentObject var model: AppModel
    let state: ImageViewerState
    let entry: HistoryEntry

    var body: some View {
        let originals = model.imageURLs(entry).compactMap { SourceImageCache.image(at: $0) }
        let translatedImages = (entry.output(.overlay) ?? "").isEmpty ? [] : ImageOverlay.images(for: entry, urls: model.imageURLs(entry))
        let hasTranslation = translatedImages.count == originals.count && !originals.isEmpty
        let index = min(max(state.index, 0), max(originals.count - 1, 0))
        let showTranslated = state.translated && hasTranslation
        let image = originals.isEmpty ? nil : (showTranslated ? translatedImages[index] : originals[index])
        ZStack {
            // 幕(押したら閉じる)。後ろの窓はぼかして暗くする
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.72)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.closeViewer() }
            if let image {
                // 表示域は窓いっぱい。全体表示では上下の帯と左右の矢印を避けて置き、拡大したら帯の下まで画像が広がる(帯は半透明)
                ZoomableImage(image: image, zoom: model.viewerZoom,
                              insets: NSEdgeInsets(top: 64, left: originals.count > 1 ? 72 : 28, bottom: 78, right: originals.count > 1 ? 72 : 28),
                              onBackgroundClick: { model.closeViewer() })
            }
            VStack(spacing: 0) {
                topBar(hasTranslation: hasTranslation, showTranslated: showTranslated, count: originals.count, index: index)
                Spacer(minLength: 0)
                ViewerControls(zoom: model.viewerZoom, copy: {
                    guard let image else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([image])
                })
                .padding(.bottom, 18)
            }
            if originals.count > 1 {
                HStack {
                    ViewerRoundButton(symbol: "chevron.left", hint: L("前の画像"), shortcut: hasTranslation ? "↑" : "←", size: 40) { model.moveViewer(by: -1) }
                        .opacity(index > 0 ? 1 : 0.3).disabled(index == 0)
                    Spacer()
                    ViewerRoundButton(symbol: "chevron.right", hint: L("次の画像"), shortcut: hasTranslation ? "↓" : "→", size: 40) { model.moveViewer(by: 1) }
                        .opacity(index < originals.count - 1 ? 1 : 0.3).disabled(index >= originals.count - 1)
                }
                .padding(.horizontal, 18)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func topBar(hasTranslation: Bool, showTranslated: Bool, count: Int, index: Int) -> some View {
        ZStack {
            if hasTranslation {
                ViewerSegment(translated: showTranslated) { model.viewer?.translated = $0 }
            }
            HStack {
                if count > 1 {
                    Text("\(index + 1) / \(count)")
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.8))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Capsule().fill(ViewerStyle.panel))
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(ViewerStyle.stroke, lineWidth: 1))
                }
                Spacer()
                ViewerRoundButton(symbol: "xmark", hint: L("閉じる"), shortcut: "esc", size: 32) { model.closeViewer() }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
    }
}

enum ViewerStyle {
    /// 帯の地。拡大した画像が下に透けて見える
    static let panel = Color(red: 0.11, green: 0.11, blue: 0.13).opacity(0.62)
    static let stroke = Color.white.opacity(0.12)
    static let text = Color.white.opacity(0.92)
    static let subtext = Color.white.opacity(0.6)
    static let accent = Color(red: 0.725, green: 0.561, blue: 1.0)
}

/// 原文 / 訳 の切り替え(下線ではなく、選んだ方に紫の面が滑る小さな切り替え)
private struct ViewerSegment: View {
    let translated: Bool
    let select: (Bool) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            item(L("原文"), hint: L("原文を表示"), shortcut: "←", selected: !translated) { select(false) }
            item(L("訳"), hint: L("訳を表示"), shortcut: "→", selected: translated) { select(true) }
        }
        .padding(3)
        .background(Capsule().fill(ViewerStyle.panel))
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(ViewerStyle.stroke, lineWidth: 1))
        .animation(.spring(response: 0.25, dampingFraction: 0.9), value: translated)
    }

    private func item(_ title: String, hint: String, shortcut: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(selected ? Color.white : ViewerStyle.subtext)
                .padding(.horizontal, 16)
                .frame(height: 26)
                .background {
                    if selected {
                        Capsule().fill(ViewerStyle.accent.opacity(0.42))
                            .overlay(Capsule().strokeBorder(ViewerStyle.accent.opacity(0.7), lineWidth: 1))
                            .matchedGeometryEffect(id: "seg", in: ns)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .tip(hint, shortcut: shortcut)
    }
}

/// 下の操作: − 倍率 + | 全体 | 100% | コピー
private struct ViewerControls: View {
    @ObservedObject var zoom: ViewerZoom
    let copy: () -> Void
    @State private var copied = false

    var body: some View {
        HStack(spacing: 2) {
            ViewerIconButton(symbol: "minus", hint: L("縮小"), shortcut: "⌘−") { zoom.zoomOut() }
                .disabled(zoom.magnification <= zoom.minMagnification + 0.005)
            Button { zoom.fit() } label: {
                Text(zoom.percentText)
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ViewerStyle.text)
                    .frame(width: 54, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .tip(L("全体を表示"), shortcut: "⌘0")
            ViewerIconButton(symbol: "plus", hint: L("拡大"), shortcut: "⌘+") { zoom.zoomIn() }
                .disabled(zoom.magnification >= ViewerZoom.maxMagnification - 0.005)
            divider
            ViewerIconButton(symbol: "arrow.down.right.and.arrow.up.left", hint: L("全体を表示"), shortcut: "⌘0", selected: zoom.isFit) { zoom.fit() }
            ViewerIconButton(symbol: "1.magnifyingglass", hint: L("実際の大きさ"), shortcut: "⌘1",
                             selected: abs(zoom.magnification - 1) < 0.005) { zoom.actualSize() }
            divider
            ViewerIconButton(symbol: copied ? "checkmark" : "doc.on.doc", hint: L("画像をコピー"), tint: copied ? Theme.success : nil) {
                copy()
                withAnimation(.easeOut(duration: 0.15)) { copied = true }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_400_000_000)
                    withAnimation(.easeIn(duration: 0.3)) { copied = false }
                }
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 42)
        .background(Capsule().fill(ViewerStyle.panel))
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(ViewerStyle.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
    }

    private var divider: some View {
        Rectangle().fill(ViewerStyle.stroke).frame(width: 1, height: 18).padding(.horizontal, 4)
    }
}

private struct ViewerIconButton: View {
    let symbol: String
    let hint: String
    var shortcut: String? = nil
    var selected = false
    var tint: Color? = nil
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(tint ?? (selected ? ViewerStyle.accent : (hover ? Color.white : ViewerStyle.text.opacity(0.8))))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 30)
                .background(Capsule().fill(hover && enabled ? Color.white.opacity(0.1) : .clear))
                .contentShape(Rectangle())
                .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { hover = $0 }
        .tip(hint, shortcut: shortcut)
        .accessibilityLabel(hint)
    }
}

/// 丸いボタン(閉じる・前後)
struct ViewerRoundButton: View {
    let symbol: String
    let hint: String
    var shortcut: String? = nil
    var size: CGFloat = 32
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(Color.white.opacity(hover ? 1 : 0.85))
                .frame(width: size, height: size)
                .background(Circle().fill(hover ? Color(white: 0.24).opacity(0.85) : ViewerStyle.panel))
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(ViewerStyle.stroke, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { hover = $0 }
        .tip(hint, shortcut: shortcut)
        .accessibilityLabel(hint)
    }
}

// MARK: - 拡大・移動する画像(NSScrollView の拡大をそのまま使う)

struct ZoomableImage: NSViewRepresentable {
    let image: NSImage
    let zoom: ViewerZoom
    var insets = NSEdgeInsets()
    let onBackgroundClick: () -> Void

    func makeNSView(context: Context) -> ViewerScrollView {
        let s = ViewerScrollView()
        s.automaticallyAdjustsContentInsets = false
        s.contentInsets = insets
        s.drawsBackground = false
        s.hasVerticalScroller = false
        s.hasHorizontalScroller = false
        s.allowsMagnification = true
        s.horizontalScrollElasticity = .allowed
        s.verticalScrollElasticity = .allowed
        let clip = CenteringClipView()
        clip.drawsBackground = false
        s.contentView = clip
        let doc = ViewerImageView()
        s.documentView = doc
        s.zoom = zoom
        zoom.attach(s)
        clip.onBackgroundClick = onBackgroundClick
        doc.onDoubleClick = { [weak zoom] p in zoom?.toggle(at: p) }
        NotificationCenter.default.addObserver(forName: NSScrollView.didEndLiveMagnifyNotification, object: s, queue: .main) { [weak zoom] _ in
            MainActor.assumeIsolated { zoom?.magnificationChanged() }
        }
        s.setImage(image)
        return s
    }

    func updateNSView(_ s: ViewerScrollView, context: Context) {
        (s.contentView as? CenteringClipView)?.onBackgroundClick = onBackgroundClick
        if !NSEdgeInsetsEqual(s.contentInsets, insets) { s.contentInsets = insets; s.needsLayout = true }
        s.setImage(image)
    }
}

final class ViewerScrollView: NSScrollView {
    weak var zoom: ViewerZoom?
    private var imageSize: CGSize = .zero
    private var lastViewport: CGSize = .zero

    func setImage(_ image: NSImage) {
        guard let doc = documentView as? ViewerImageView else { return }
        let same = doc.image.map { $0.size == image.size } ?? false
        doc.image = image
        doc.needsDisplay = true
        // 原文 ↔ 訳 は同じ大きさなので、倍率と位置はそのまま
        guard !same else { return }
        imageSize = image.size
        doc.frame = CGRect(origin: .zero, size: image.size)
        refit()
    }

    override func layout() {
        super.layout()
        if bounds.size != lastViewport { lastViewport = bounds.size; refit() }
    }

    private func refit() {
        // 前に開いた拡大表示の view が残っていても、いまの view だけが倍率を決める
        guard MainActor.assumeIsolated({ zoom?.scrollView === self }) else { return }
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else { return }
        // 全体表示は帯と矢印を避けた所に収める
        let w = bounds.width - contentInsets.left - contentInsets.right
        let h = bounds.height - contentInsets.top - contentInsets.bottom
        guard w > 0, h > 0 else { return }
        let fit = min(w / imageSize.width, h / imageSize.height, 4)
        MainActor.assumeIsolated { zoom?.layoutChanged(fit: fit) }
    }

    override func magnify(with event: NSEvent) {
        super.magnify(with: event)
        MainActor.assumeIsolated { zoom?.magnificationChanged() }
    }

    override func smartMagnify(with event: NSEvent) {
        // 2 本指のダブルタップもダブルクリックと同じ動き
        guard let doc = documentView else { return }
        let p = doc.convert(event.locationInWindow, from: nil)
        MainActor.assumeIsolated { zoom?.toggle(at: p) }
    }
}

/// 画像が表示域より小さいときは真ん中に置く
final class CenteringClipView: NSClipView {
    var onBackgroundClick: (() -> Void)?
    private var downPoint: NSPoint?

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(proposedBounds)
        guard let doc = documentView, let scroll = enclosingScrollView else { return r }
        let f = doc.frame
        // 帯を避けた所(画像の座標での大きさ)より画像が小さければ、その真ん中に置く
        let m = max(scroll.magnification, 0.0001)
        let ins = scroll.contentInsets
        let l = ins.left / m, rt = ins.right / m, t = ins.top / m, b = ins.bottom / m
        let availW = r.width - l - rt, availH = r.height - t - b
        if f.width < availW { r.origin.x = (f.width - availW) / 2 - l }
        if f.height < availH { r.origin.y = (f.height - availH) / 2 - (isFlipped ? t : b) }
        return r
    }

    // 画像の外(幕の部分)をクリックしたら閉じる(ドラッグしたときは閉じない)
    override func mouseDown(with event: NSEvent) { downPoint = event.locationInWindow }
    override func mouseUp(with event: NSEvent) {
        defer { downPoint = nil }
        guard let d = downPoint, hypot(event.locationInWindow.x - d.x, event.locationInWindow.y - d.y) < 4 else { return }
        onBackgroundClick?()
    }
}

/// 画像そのもの。ドラッグで動かす(表示域より大きいとき)、ダブルクリックで拡大の切り替え
final class ViewerImageView: NSView {
    var image: NSImage?
    var onDoubleClick: ((NSPoint) -> Void)?
    private var dragStart: NSPoint?
    private var originStart: NSPoint = .zero

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    private var pannable: Bool {
        guard let clip = superview as? NSClipView else { return false }
        return frame.width > clip.bounds.width + 0.5 || frame.height > clip.bounds.height + 0.5
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: pannable ? .openHand : .arrow)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?(convert(event.locationInWindow, from: nil))
            return
        }
        guard pannable, let clip = superview as? NSClipView else { return }
        dragStart = event.locationInWindow
        originStart = clip.bounds.origin
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart, let clip = superview as? NSClipView, let scroll = enclosingScrollView else { return }
        let m = scroll.magnification
        let dx = (event.locationInWindow.x - start.x) / m
        let dy = (event.locationInWindow.y - start.y) / m
        // 指の向きに画像がついてくる(上下は flipped なので足す)
        let p = NSPoint(x: originStart.x - dx, y: originStart.y + dy)
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: p, size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
    }

    override func mouseUp(with event: NSEvent) {
        if dragStart != nil { NSCursor.pop() }
        dragStart = nil
        window?.invalidateCursorRects(for: self)
    }
}


/// 画像の右上に出す「拡大」のボタン(乗せて 0.2 秒たってから出す。ほかの操作ボタンと同じ)
struct ZoomBadge: View {
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(Color.white.opacity(hover ? 1 : 0.9))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.black.opacity(hover ? 0.72 : 0.55)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { hover = $0 }
        .tip(L("拡大して見る"))
        .accessibilityLabel(L("拡大して見る"))
    }
}

/// 画像 1 枚に「拡大」のボタンと、クリックで拡大表示を付ける
struct ZoomableThumbnail: ViewModifier {
    var clickToOpen: Bool
    let open: () -> Void
    @State private var shown = false
    /// 見本の描画用: ボタンを出した形で描く
    nonisolated(unsafe) static var preview = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if shown || Self.preview {
                    ZoomBadge(action: open)
                        .padding(8)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.12), value: shown)
            .delayedHover($shown)
            .modifier(OpenOnClick(enabled: clickToOpen, open: open))
    }
}

private struct OpenOnClick: ViewModifier {
    let enabled: Bool
    let open: () -> Void
    func body(content: Content) -> some View {
        if enabled {
            content
                .contentShape(Rectangle())
                .onTapGesture(perform: open)
                .pointerStyle(.zoomIn)
        } else {
            content
        }
    }
}

extension View {
    func zoomableThumbnail(clickToOpen: Bool, open: @escaping () -> Void) -> some View {
        modifier(ZoomableThumbnail(clickToOpen: clickToOpen, open: open))
    }
}
