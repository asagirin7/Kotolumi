import AppKit
import SwiftUI
import TranslateCore

/// 訳の Markdown を、見出し・太字の頭の箇条書き・段落に描き分ける。
/// 本文全体を 1 つの選べる面に描くので、段落をまたいで選んでコピーできる(RichTextSurface)
struct RichText: View {
    let text: String
    var fontSize: CGFloat = 18

    var body: some View {
        RichTextSurface(text: text, fontSize: fontSize)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 押すとチェックに変わり、上に「コピーしました」の吹き出しを 1.5 秒出すコピーボタン。
/// 吹き出しは重ねて出すので、まわりの並びは動かない
struct CopyButton: View {
    let help: String
    let text: () -> String
    /// 画像をコピーするときの画像ファイル
    var image: (() -> [URL])? = nil
    var previewCopied = false
    @State private var copied = false
    @State private var hover = false
    @Environment(\.floatLayer) private var layer
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        Button {
            if let urls = image?(), case let imgs = urls.compactMap(NSImage.init(contentsOf:)), !imgs.isEmpty {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects(imgs)
            } else {
                copy(text())
            }
            layer?.hideTip()
            withAnimation(.easeOut(duration: 0.18)) { copied = true }
            resetTask?.cancel()
            resetTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.3)) { copied = false }
            }
        } label: {
            Image(systemName: shown ? "checkmark" : "doc.on.doc")
                .font(.system(size: 15, weight: shown ? .bold : .medium))
                .foregroundStyle(shown ? Theme.success : (hover ? Theme.text : Theme.subtext))
                .frame(width: 20, height: 20)
                .contentTransition(.symbolEffect(.replace))
                .padding(.horizontal, 5)
                .frame(height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { hover = $0 }
        .tip(shown ? nil : help)
        .overlay(alignment: .top) {
            if shown {
                // 説明の吹き出しと同じ部品・同じ見た目(尾の先をボタンの上 2pt に置く)
                TipBubble(text: L("コピーしました"), tail: .bottom)
                    .offset(y: -(TipBubble.bodyHeight + TipBubble.tailHeight + 2))
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
                    .allowsHitTesting(false)
            }
        }
    }

    private var shown: Bool { copied || previewCopied }
}

struct BubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
