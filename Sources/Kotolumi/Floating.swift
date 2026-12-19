import AppKit
import SwiftUI

// 窓の一番上に重ねる「浮かぶ層」。ボタンにマウスを乗せたときの説明の吹き出しと、プルダウンの一覧をここに描く。
// ボタンの側は自分の位置を知らせるだけなので、カードやスクロールの枠で切られず、窓の端でははみ出さない位置に出せる。

@MainActor
final class FloatLayer: ObservableObject {
    /// 位置を測る座標の名前(窓ごとの一番上の view に付ける)
    static let space = "kotolumi.float"

    // MARK: 説明の吹き出し

    struct Tip: Equatable {
        let id: UUID
        let text: String
        let shortcut: String?
        let anchor: CGRect
    }

    @Published private(set) var tip: Tip?
    private var tipTask: Task<Void, Never>?
    private var lastTipHidden = Date.distantPast

    /// 乗せて 0.4 秒でフェードで出す。外したらすぐ消す。別のボタンへ移ったときは待たずに切り替える
    func hover(_ id: UUID, text: String, shortcut: String?, anchor: CGRect, inside: Bool) {
        tipTask?.cancel()
        guard inside else {
            if tip?.id == id { tip = nil; lastTipHidden = Date() }
            return
        }
        guard popup == nil else { return }
        let next = Tip(id: id, text: text, shortcut: shortcut, anchor: anchor)
        if tip != nil || Date().timeIntervalSince(lastTipHidden) < 0.3 {
            tip = next
            return
        }
        tipTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.15)) { self.tip = next }
        }
    }

    func hideTip(_ id: UUID? = nil) {
        tipTask?.cancel()
        if id == nil || tip?.id == id {
            if tip != nil { lastTipHidden = Date() }
            tip = nil
        }
    }

    /// 見本の描画用: 待たずに出す
    func showTipNow(_ tip: Tip) { self.tip = tip }

    // MARK: プルダウンの一覧

    struct Popup {
        let owner: UUID
        let anchor: CGRect
        let items: [PopupItem]
        var highlighted: Int?
    }

    @Published var popup: Popup?
    /// 上下キーで選ぶ行を動かした回数。一覧はこれが進んだときだけ、その行が見えるようにスクロールする
    /// (マウスを乗せただけで動かすと、下の端で切れた行に乗ったときに一覧がずれる)
    @Published private(set) var keyMoveTick = 0
    private var keyMonitor: Any?
    /// どれかの窓で一覧が開いている(esc で窓をしまう処理が先に食べないように)
    nonisolated(unsafe) static var anyPopupOpen = false

    func togglePopup(owner: UUID, anchor: CGRect, items: [PopupItem]) {
        if popup?.owner == owner { closePopup(); return }
        hideTip()
        let selected = items.firstIndex { $0.checked && $0.isSelectable }
        popup = Popup(owner: owner, anchor: anchor, items: items, highlighted: selected)
        Self.anyPopupOpen = true
        installKeyMonitor()
    }

    func closePopup() {
        popup = nil
        Self.anyPopupOpen = false
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    func choose(_ index: Int) {
        guard let p = popup, p.items.indices.contains(index), p.items[index].isSelectable else { return }
        let action = p.items[index].action
        closePopup()
        action()
    }

    func highlight(_ index: Int?) { popup?.highlighted = index }

    /// 上下キーで選ぶ行を動かす(見出し・区切り・押せない行は飛ばす)
    func moveHighlight(_ step: Int) {
        guard let p = popup else { return }
        let selectable = p.items.indices.filter { p.items[$0].isSelectable }
        guard !selectable.isEmpty else { return }
        defer { keyMoveTick += 1 }
        guard let cur = p.highlighted, let pos = selectable.firstIndex(of: cur) else {
            popup?.highlighted = step > 0 ? selectable.first : selectable.last
            return
        }
        popup?.highlighted = selectable[max(0, min(selectable.count - 1, pos + step))]
    }

    private func installKeyMonitor() {
        if keyMonitor != nil { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popup != nil else { return event }
            switch event.keyCode {
            case 125: self.moveHighlight(1); return nil            // ↓
            case 126: self.moveHighlight(-1); return nil           // ↑
            case 36, 76, 49:                                       // ↩ / Enter / Space
                if let i = self.popup?.highlighted { self.choose(i) } else { self.closePopup() }
                return nil
            case 53: self.closePopup(); return nil                 // esc
            default: return nil                                    // 開いている間は文字を打たせない
            }
        }
    }
}

/// プルダウンの 1 行
struct PopupItem: Identifiable {
    enum Kind { case item, divider, header }
    let id: String
    var kind: Kind = .item
    var title: String = ""
    var symbol: String?
    var checked = false
    var destructive = false
    var enabled = true
    var action: () -> Void = {}

    var isSelectable: Bool { kind == .item && enabled }

    static func item(_ title: String, id: String? = nil, symbol: String? = nil, checked: Bool = false,
                     destructive: Bool = false, enabled: Bool = true, action: @escaping () -> Void) -> PopupItem {
        PopupItem(id: id ?? title, title: title, symbol: symbol, checked: checked, destructive: destructive, enabled: enabled, action: action)
    }
    static func divider(_ id: String) -> PopupItem { PopupItem(id: "divider-\(id)", kind: .divider) }
    static func header(_ title: String) -> PopupItem { PopupItem(id: "header-\(title)", kind: .header, title: title) }
}

// MARK: - 置き方

private struct FloatLayerKey: EnvironmentKey {
    static let defaultValue: FloatLayer? = nil
}

extension EnvironmentValues {
    var floatLayer: FloatLayer? {
        get { self[FloatLayerKey.self] }
        set { self[FloatLayerKey.self] = newValue }
    }
}

/// 窓の一番上の view に付ける(MainView・設定のシート)
private struct FloatLayerHost: ViewModifier {
    @StateObject private var layer: FloatLayer

    init(preset: FloatLayer?) {
        _layer = StateObject(wrappedValue: preset ?? FloatLayer())
    }

    func body(content: Content) -> some View {
        content
            .environment(\.floatLayer, layer)
            .coordinateSpace(.named(FloatLayer.space))
            .overlay { FloatLayerView(layer: layer) }
            .onDisappear { layer.closePopup() }
    }
}

extension View {
    func floatLayer(_ preset: FloatLayer? = nil) -> some View { modifier(FloatLayerHost(preset: preset)) }

    /// マウスを乗せたときの説明(アプリ独自の吹き出し)。空か nil なら出さない。ショートカットは右にキーキャップで
    func tip(_ text: String?, shortcut: String? = nil) -> some View { modifier(TipModifier(text: text, shortcut: shortcut)) }
}

private struct TipModifier: ViewModifier {
    let text: String?
    let shortcut: String?
    @Environment(\.floatLayer) private var layer
    @State private var id = UUID()
    @State private var frame: CGRect = .zero
    @State private var inside = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(FloatLayer.space)) }) { f in
                frame = f
                // 見本の描画用: この説明を待たずに出した形で描く
                if let text, text == TipPreview.text, f.width > 0, let layer, layer.tip == nil {
                    layer.showTipNow(.init(id: id, text: text, shortcut: shortcut, anchor: f))
                }
            }
            .onHover { h in
                inside = h
                update()
            }
            .onChange(of: text) { _, _ in if inside { update() } }
            .onChange(of: shortcut) { _, _ in if inside { update() } }
            .onDisappear { layer?.hideTip(id) }
            .accessibilityHint(text ?? "")
    }

    private func update() {
        guard let layer else { return }
        if let text, !text.isEmpty {
            layer.hover(id, text: text, shortcut: shortcut, anchor: frame, inside: inside)
        } else {
            layer.hideTip(id)
        }
    }
}

/// 押すとアプリ独自の一覧を出すボタン(見た目は label で決める)
struct Dropdown<Label: View>: View {
    let items: () -> [PopupItem]
    var tip: String?
    @ViewBuilder var label: Label
    @Environment(\.floatLayer) private var layer
    @State private var id = UUID()
    @State private var frame: CGRect = .zero

    /// 見本の描画用: この名前の一覧を開いた形で描く
    var previewKey: String?

    var body: some View {
        Button {
            layer?.togglePopup(owner: id, anchor: frame, items: items())
        } label: {
            label.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .tip(layer?.popup?.owner == id ? nil : tip)
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(FloatLayer.space)) }) { f in
            frame = f
            if let previewKey, previewKey == DropdownPreview.openKey, layer?.popup == nil, f.width > 0 {
                layer?.togglePopup(owner: id, anchor: f, items: items() + DropdownPreview.extraItems)
                if let i = DropdownPreview.highlight { layer?.highlight(i) }
                // 開いた後にマウスが乗った形(本物と同じく、一覧が出てから乗る)
                if let i = DropdownPreview.lateHighlight {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { layer?.highlight(i) }
                }
            }
        }
    }
}

enum DropdownPreview {
    nonisolated(unsafe) static var openKey: String?
    /// 見本用: 開いた一覧で乗せている形にする行
    nonisolated(unsafe) static var highlight: Int?
    /// 見本用: 一覧が出てから乗せる行
    nonisolated(unsafe) static var lateHighlight: Int?
    /// 比べる用: 前の動き(乗せた行へもスクロールし、開いたときは選んだ行を必ず真ん中へ)
    nonisolated(unsafe) static var legacyScroll = false
    /// 見本用: 「その他」を開く質問
    nonisolated(unsafe) static var followUpTarget: UUID?
    /// 見本用: 長い項目で切れないかを見るために足す行
    nonisolated(unsafe) static var extraItems: [PopupItem] = []
}

enum TipPreview {
    nonisolated(unsafe) static var text: String?
}

// MARK: - 描き方

/// 浮かぶ層の中身。窓の大きさの中で、ボタンの位置に合わせて置く
private struct FloatLayerView: View {
    @ObservedObject var layer: FloatLayer

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                if let p = layer.popup {
                    // 外をクリックしたら閉じる(下の物は押さない。標準のメニューと同じ)
                    Color.black.opacity(0.001)
                        .contentShape(Rectangle())
                        .onTapGesture { layer.closePopup() }
                    PopupList(layer: layer, popup: p, container: g.size)
                }
                if let t = layer.tip {
                    let size = TipBubble.size(text: t.text, shortcut: t.shortcut)
                    let place = TipBubble.place(size: size, anchor: t.anchor, in: g.size)
                    TipBubble(text: t.text, shortcut: t.shortcut, tail: place.tail, tailX: place.tailX)
                        .frame(width: size.width, height: size.height + TipBubble.tailHeight)
                        .offset(x: place.origin.x, y: place.origin.y)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
        .allowsHitTesting(layer.popup != nil)
    }
}

/// 説明の吹き出し。「コピーしました」もこれで描く(同じ部品・同じ見た目)
struct TipBubble: View {
    enum Tail { case top, bottom }
    let text: String
    var shortcut: String?
    var tail: Tail = .bottom
    /// 尾の先の位置(吹き出しの左からの距離。nil なら真ん中)
    var tailX: CGFloat?

    static let bodyHeight: CGFloat = 32
    static let tailHeight: CGFloat = 6
    static let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let keyFont = NSFont.systemFont(ofSize: 12, weight: .semibold)

    /// 吹き出しの本体の大きさ(尾を除く)
    static func size(text: String, shortcut: String?) -> CGSize {
        var w = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 28
        if let shortcut {
            // ⌘ などは別の書体で描かれて少し広がるので、余白を足しておく
            w += 8 + ceil((shortcut as NSString).size(withAttributes: [.font: keyFont]).width) + 12 + 6
        }
        return CGSize(width: w, height: bodyHeight)
    }

    /// ボタンの下(入らなければ上)に置き、左右は窓の中に収める
    static func place(size: CGSize, anchor: CGRect, in container: CGSize) -> (origin: CGPoint, tail: Tail, tailX: CGFloat) {
        let margin: CGFloat = 8, gap: CGFloat = 3
        let total = size.height + tailHeight
        var x = anchor.midX - size.width / 2
        x = max(margin, min(container.width - size.width - margin, x))
        let below = anchor.maxY + gap
        let fitsBelow = below + total <= container.height - margin
        let y = fitsBelow ? below : max(margin, anchor.minY - gap - total)
        let tailX = max(14, min(size.width - 14, anchor.midX - x))
        return (CGPoint(x: x, y: y), fitsBelow ? .top : .bottom, tailX)
    }

    var body: some View {
        VStack(spacing: 0) {
            if tail == .top { tailView.rotationEffect(.degrees(180)) }
            HStack(spacing: 8) {
                Text(text)
                    .font(Font(Self.font))
                    .lineLimit(1)
                    .fixedSize()
                if let shortcut {
                    Text(shortcut)
                        .font(Font(Self.keyFont))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 9)
                        .frame(height: 20)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.bubbleText.opacity(0.16)))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.bubbleText.opacity(0.22), lineWidth: 0.5))
                }
            }
            .foregroundStyle(Theme.bubbleText)
            .padding(.horizontal, 14)
            .frame(height: Self.bodyHeight)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.bubble))
            if tail == .bottom { tailView }
        }
        .fixedSize()
        .compositingGroup()
        .shadow(color: Theme.shadow, radius: 8, y: 3)
    }

    private var tailView: some View {
        GeometryReader { g in
            BubbleTail()
                .fill(Theme.bubble)
                .frame(width: 12, height: Self.tailHeight)
                .offset(x: (tailX.map { tail == .top ? g.size.width - $0 : $0 } ?? g.size.width / 2) - 6)
        }
        .frame(height: Self.tailHeight)
    }
}

/// プルダウンの一覧(カードと同じ面・角丸・影)
private struct PopupList: View {
    @ObservedObject var layer: FloatLayer
    let popup: FloatLayer.Popup
    let container: CGSize

    static let rowHeight: CGFloat = 30
    static let font = NSFont.systemFont(ofSize: 13.5, weight: .medium)

    private static func height(of item: PopupItem) -> CGFloat {
        item.kind == .divider ? 9 : item.kind == .header ? 24 : rowHeight
    }

    private var contentHeight: CGFloat {
        popup.items.reduce(Self.listPadding * 2) { $0 + Self.height(of: $1) }
    }

    /// 選んでいる行の下端(一覧の上端から)。開いたとき、この行が全部見えるならスクロールしない
    private func bottomOfItem(_ index: Int) -> CGFloat {
        Self.listPadding + popup.items.prefix(index + 1).reduce(0) { $0 + Self.height(of: $1) }
    }

    // 行の作り(row と同じ数で足す。前は 2pt 足りず、乗せた行の文字が左へ流れて頭が切れた)
    static let listPadding: CGFloat = 6, rowLeading: CGFloat = 10, rowTrailing: CGFloat = 8
    static let gap: CGFloat = 8, markWidth: CGFloat = 14
    /// 文字の測り方の差(Font(NSFont) と NSString の測りのずれ)を吸う余り
    static let slack: CGFloat = 6

    /// 一番長い項目が切れずに入る幅。窓に入らなければ窓の幅まで(そのときだけフェードで流す)
    private var width: CGFloat {
        let hasSymbol = popup.items.contains { $0.symbol != nil }
        let text = popup.items.map { item -> CGFloat in
            let font = item.kind == .header ? NSFont.systemFont(ofSize: 11.5, weight: .semibold) : Self.font
            return ceil((item.title as NSString).size(withAttributes: [.font: font]).width)
        }.max() ?? 0
        let w = Self.listPadding * 2 + Self.rowLeading + (hasSymbol ? Self.markWidth + Self.gap : 0)
            + text + Self.gap + Self.markWidth + Self.rowTrailing + Self.slack
        return min(max(ceil(w), popup.anchor.width, 150), max(150, container.width - 16))
    }

    var body: some View {
        let margin: CGFloat = 8, gap: CGFloat = 6
        let below = container.height - popup.anchor.maxY - gap - margin
        let above = popup.anchor.minY - gap - margin
        let putBelow = contentHeight <= below || below >= above
        let height = min(contentHeight, max(80, putBelow ? below : above))
        // ボタンが窓の端の外にかかっていても、一覧は窓の中に収める
        let y0 = putBelow ? popup.anchor.maxY + gap : popup.anchor.minY - gap - height
        let y = max(margin, min(container.height - height - margin, y0))
        let x = max(margin, min(container.width - width - margin, popup.anchor.minX))

        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(Array(popup.items.enumerated()), id: \.element.id) { index, item in
                        row(item, index: index).id(item.id)
                    }
                }
                .padding(Self.listPadding)
            }
            .scrollDisabled(contentHeight <= height)
            .scrollIndicators(contentHeight > height ? .automatic : .never)
            .onAppear {
                // 開いたときは先頭から見せる。選んでいる行が下に隠れているときだけ、その行を真ん中へ
                if let i = popup.highlighted, contentHeight > height, DropdownPreview.legacyScroll || bottomOfItem(i) > height - Self.listPadding {
                    proxy.scrollTo(popup.items[i].id, anchor: .center)
                }
            }
            .onChange(of: layer.popup?.highlighted) { _, i in
                if DropdownPreview.legacyScroll, let i, contentHeight > height, let item = layer.popup?.items[i] { proxy.scrollTo(item.id) }
            }
            .onChange(of: layer.keyMoveTick) { _, _ in
                // 上下キーで動かしたときだけ、その行が見えるまでスクロールする(乗せただけでは動かさない)
                if let i = layer.popup?.highlighted, contentHeight > height, let item = layer.popup?.items[i] { proxy.scrollTo(item.id) }
            }
        }
        .frame(width: width, height: height)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.popup))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.stroke.opacity(1.4), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .compositingGroup()
        .shadow(color: Theme.shadow.opacity(1.6), radius: 14, y: 6)
        .offset(x: x, y: y)
        .transition(.opacity)
    }

    @ViewBuilder
    private func row(_ item: PopupItem, index: Int) -> some View {
        switch item.kind {
        case .divider:
            Rectangle().fill(Theme.stroke).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 6)
        case .header:
            Text(item.title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.faint)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(height: 24)
        case .item:
            let lit = (layer.popup?.highlighted ?? popup.highlighted) == index && item.enabled
            // 選んでいる印は右端に(本人の好み)。名前の頭がそろうよう、左は記号から始める
            HStack(spacing: Self.gap) {
                if let symbol = item.symbol {
                    Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold)).frame(width: Self.markWidth)
                }
                // 幅が足りるときは文字を縮めない(縮むと乗せたときに左へ流れて頭が切れる)
                // (Spacer を挟むと間隔が 1 つ増えて幅の計算とずれるので、文字の枠を広げて右の印を押し出す)
                FadeText(item.title, font: Font(Self.font), active: lit)
                    .layoutPriority(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: Self.markWidth)
                    .opacity(item.checked ? 1 : 0)
            }
            .foregroundStyle(!item.enabled ? Theme.faint : item.destructive ? Theme.danger : Theme.text)
            .padding(.leading, Self.rowLeading)
            .padding(.trailing, Self.rowTrailing)
            .frame(height: Self.rowHeight)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.rowFill(selected: item.checked && item.enabled, hover: lit)))
            .contentShape(Rectangle())
            .onHover { h in if h { layer.highlight(index) } }
            .onTapGesture { layer.choose(index) }
            .pointerStyle(item.enabled ? .link : .default)
        }
    }
}
