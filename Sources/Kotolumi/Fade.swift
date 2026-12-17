import SwiftUI

/// 1 行の文字。収まらないときは「…」で切らず、行の端まで流して右端を透明へフェードさせる。
/// active(行にマウスが乗っている)の間は 0.4 秒待ってから左へ一定の速さで滑らせ、末尾が見えたら止める。
/// 外れたら先頭へ戻す。フェードの濃さは先頭・末尾からの距離で付ける(流れている間は左右、末尾では左だけ)。
/// 「視差効果を減らす」がオンなら動かさない。
/// leading(画像・ピンの印など)は題と 1 つの塗りとして一緒に流す
struct FadeText<Leading: View>: View {
    let text: String
    var font: Font = .body
    var active = false
    let leading: Leading

    /// 右のフェードの幅(端は透明)
    static var fadeWidth: CGFloat { FadeMetrics.right }
    /// 滑らせる速さ(pt/秒)
    static var speed: CGFloat { FadeMetrics.speed }

    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var offset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ text: String, font: Font = .body, active: Bool = false, @ViewBuilder leading: () -> Leading) {
        self.text = text
        self.font = font
        self.active = active
        self.leading = leading()
    }

    private var line: some View {
        HStack(spacing: 4) {
            leading
            Text(text).font(font).lineLimit(1)
        }
    }

    private var overflow: CGFloat { max(0, textWidth - boxWidth) }

    var body: some View {
        // 並びの中では普通の 1 行の Text と同じ大きさになる(見えない Text で場所を取る)
        line
            .hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            .overlay(alignment: .leading) {
                line
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
                    .modifier(MarqueeFade(offset: active ? (FadeMetrics.previewProgress.map { $0 * overflow } ?? offset) : offset, overflow: overflow, boxWidth: boxWidth))
            }
            .task(id: active) {
                if active {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    // ピン・削除のボタンが出て幅が狭まった後の幅で決める
                    guard !Task.isCancelled, !reduceMotion, overflow > 0.5 else { return }
                    withAnimation(.linear(duration: Double((overflow - offset) / Self.speed))) { offset = overflow }
                } else if offset != 0 {
                    withAnimation(.easeOut(duration: min(0.45, 0.2 + Double(offset) / 600))) { offset = 0 }
                }
            }
            .onChange(of: text) { offset = 0 }
            .accessibilityLabel(text)
    }
}

extension FadeText where Leading == EmptyView {
    init(_ text: String, font: Font = .body, active: Bool = false) {
        self.init(text, font: font, active: active) { EmptyView() }
    }
}

/// フェードの形。右は末尾の続きを知らせる分だけ(本人の好みで弱め)、左は流した後の頭を読めるよう狭く薄めに留める
enum FadeMetrics {
    static let speed: CGFloat = 36
    static let right: CGFloat = 20
    /// 右端の濃さ(透明まで落とさず、うっすら残す)
    static let rightEdgeOpacity: Double = 0.15
    static let left: CGFloat = 14
    /// 左端の濃さ(0 にしない)
    static let leftEdgeOpacity: Double = 0.3
    /// 見本用: active の行を、滑らせる途中のこの割合(0〜1)で止めて描く
    nonisolated(unsafe) static var previewProgress: CGFloat?
}

/// 文字を滑らせ、左右のフェードを位置に合わせて付ける(アニメーションの途中の位置で濃さを決める)
private struct MarqueeFade: ViewModifier, Animatable {
    var offset: CGFloat
    let overflow: CGFloat
    let boxWidth: CGFloat

    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    func body(content: Content) -> some View {
        let rw = FadeMetrics.right, lw = FadeMetrics.left
        // 先頭・末尾からの距離で濃さを付ける(位置に合わせて滑らかに出入りする)
        let left = min(1, max(0, offset / lw)) * (1 - FadeMetrics.leftEdgeOpacity)
        let right = min(1, max(0, (overflow - offset) / (rw / 2))) * (1 - FadeMetrics.rightEdgeOpacity)
        let w = max(boxWidth, 1)
        let leftEdge = min(0.5, lw / w), rightEdge = min(0.5, rw / w)
        content
            .offset(x: -offset)
            .frame(width: w, alignment: .leading)
            .mask {
                LinearGradient(stops: [
                    .init(color: .black.opacity(1 - left), location: 0),
                    .init(color: .black, location: leftEdge),
                    .init(color: .black, location: 1 - rightEdge),
                    .init(color: .black.opacity(1 - right), location: 1),
                ], startPoint: .leading, endPoint: .trailing)
            }
    }
}
