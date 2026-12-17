import AppKit
import SwiftUI
import TranslateCore

/// 訳・回答の本文を 1 つの選べる面に描く(見出し・太字・箇条書きの丸・段落の余白を 1 つの NSTextView に載せる)。
/// 段落をまたいでドラッグで選べ、コピーした文字は普通の文章になる(箇条書きは「・」、改行付き)
struct RichTextSurface: NSViewRepresentable {
    let text: String
    var fontSize: CGFloat

    final class Coordinator {
        var text: String?
        var fontSize: CGFloat = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> RichTextView {
        let view = RichTextView.make()
        apply(to: view, context: context)
        return view
    }

    func updateNSView(_ view: RichTextView, context: Context) {
        apply(to: view, context: context)
    }

    private func apply(to view: RichTextView, context: Context) {
        let c = context.coordinator
        guard c.text != text || c.fontSize != fontSize else { return }
        c.text = text
        c.fontSize = fontSize
        view.textStorage?.setAttributedString(RichTextBuilder.build(MarkdownBlock.parse(text), fontSize: fontSize))
        view.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: RichTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 480
        guard width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: nsView.height(forWidth: width))
    }
}

/// 選べる・書き換えられない本文の面
final class RichTextView: NSTextView {
    /// 文字を選んでフォーカスがあると、窓のどこでも I 字にしてしまうので、マウスが自分の上にあるときだけ任せる
    override func mouseMoved(with event: NSEvent) {
        guard let window, let content = window.contentView, let parent = content.superview,
              content.hitTest(parent.convert(event.locationInWindow, from: nil)) === self else { return }
        super.mouseMoved(with: event)
    }

    static func make() -> RichTextView {
        let storage = NSTextStorage()
        let layout = RichLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: CGSize(width: 480, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        layout.addTextContainer(container)
        let view = RichTextView(frame: .zero, textContainer: container)
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.isRichText = true
        view.textContainerInset = .zero
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.linkTextAttributes = [.foregroundColor: NSColor(Theme.accent), .cursor: NSCursor.pointingHand]
        view.setAccessibilityRole(.staticText)
        return view
    }

    private var measured: (width: CGFloat, length: Int, hash: Int, height: CGFloat)?

    /// この幅で描いたときの高さ。SwiftUI はいろいろな幅で尋ねてくるので、描いている面とは別の写しで測る
    func height(forWidth width: CGFloat) -> CGFloat {
        guard let storage = textStorage else { return 0 }
        let hash = storage.string.hashValue
        if let m = measured, abs(m.width - width) < 0.5, m.length == storage.length, m.hash == hash { return m.height }
        let copy = NSTextStorage(attributedString: storage)
        let layout = NSLayoutManager()
        copy.addLayoutManager(layout)
        let container = NSTextContainer(size: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)
        var h = layout.usedRect(for: container).height
        if copy.length > 0 {
            // 最後の行の下に付く行間は要らない(SwiftUI の Text と同じく、最後の行で終える)
            if let style = copy.attribute(.paragraphStyle, at: copy.length - 1, effectiveRange: nil) as? NSParagraphStyle {
                h -= style.lineSpacing
            }
            // コードの塊が最後なら、塊の下の余白まで含める
            if copy.attribute(.yakCode, at: copy.length - 1, effectiveRange: nil) != nil { h += RichTextBuilder.codePadding }
        }
        let result = ceil(max(0, h))
        measured = (width, storage.length, hash, result)
        return result
    }

    /// 描く面の幅はいつも枠の幅に合わせる
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if let container = textContainer, abs(container.size.width - newSize.width) > 0.5 {
            container.size = CGSize(width: newSize.width, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }

    /// コピーは普通の文章にする(箇条書きの丸は「・」、番号はそのまま、行の区切りは改行)
    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard let storage = textStorage else { return false }
        let ranges = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        guard !ranges.isEmpty else { return false }
        let text = ranges.map { RichTextBuilder.plain(storage, range: $0) }.joined(separator: "\n")
        pboard.clearContents()
        return pboard.setString(text, forType: .string)
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
}

extension NSAttributedString.Key {
    /// コピーするときに置き換える文字(箇条書きの印)
    static let yakCopy = NSAttributedString.Key("kotolumi.copy")
    /// 丸の箇条書きの印(値は入れ子の深さ)
    static let yakBullet = NSAttributedString.Key("kotolumi.bullet")
    static let yakQuote = NSAttributedString.Key("kotolumi.quote")
    static let yakCode = NSAttributedString.Key("kotolumi.code")
}

/// 塊を 1 つの文字列に組む。段落の中の改行は行の区切り(U+2028)にして、段落の余白は塊の間にだけ付ける
enum RichTextBuilder {
    static let codePadding: CGFloat = 12
    static let lineBreak = "\u{2028}"

    static func build(_ blocks: [MarkdownBlock], fontSize: CGFloat) -> NSAttributedString {
        let out = NSMutableAttributedString()
        var prev: MarkdownBlock?
        var prevLineSpacing: CGFloat = 0
        let text = NSColor(Theme.text)
        let accent = NSColor(Theme.accent)

        for block in blocks {
            if prev != nil { out.append(NSAttributedString(string: "\n")) }
            let start = out.length
            let style = NSMutableParagraphStyle()
            var gap: CGFloat = prev.map { spacing(before: block, after: $0) } ?? 0
            if case .code? = prev { gap += codePadding }

            switch block {
            case .heading(let level, let t):
                let font = NSFont.systemFont(ofSize: level <= 2 ? fontSize + 3 : fontSize + 1, weight: .bold)
                style.lineSpacing = 6
                out.append(inline(t, font: font, color: text))
            case .paragraph(let t):
                style.lineSpacing = 9
                out.append(inline(t, font: .systemFont(ofSize: fontSize), color: text))
            case .bullet(let t, let marker, let indent):
                style.lineSpacing = 9
                let x0 = CGFloat(indent) * 22 + 2
                let font = NSFont.systemFont(ofSize: fontSize)
                let copyPrefix = String(repeating: "  ", count: indent)
                if let marker {
                    // 番号は右に揃え(幅 18)、12 空けて本文
                    let textX = x0 + 18 + 12
                    style.tabStops = [NSTextTab(textAlignment: .right, location: x0 + 18), NSTextTab(textAlignment: .left, location: textX)]
                    style.firstLineHeadIndent = 0
                    style.headIndent = textX
                    let digits = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)
                    out.append(NSAttributedString(string: "\t\(marker)\t", attributes: [
                        .font: digits, .foregroundColor: accent, .yakCopy: copyPrefix + marker + " ",
                    ]))
                } else {
                    // 丸(幅 7)は描くときに置く。ここでは場所だけ空けておく
                    let textX = x0 + 7 + 12
                    style.tabStops = [NSTextTab(textAlignment: .left, location: textX)]
                    style.firstLineHeadIndent = x0
                    style.headIndent = textX
                    out.append(NSAttributedString(string: "•\t", attributes: [
                        .font: font, .foregroundColor: NSColor.clear, .yakCopy: copyPrefix + "・", .yakBullet: indent,
                    ]))
                }
                out.append(inline(t, font: font, color: text))
            case .quote(let t):
                style.lineSpacing = 8
                style.firstLineHeadIndent = 14
                style.headIndent = 14
                out.append(inline(t, font: .systemFont(ofSize: fontSize - 1), color: NSColor(Theme.subtext)))
            case .code(let t):
                gap += codePadding
                style.lineSpacing = 2
                style.firstLineHeadIndent = codePadding
                style.headIndent = codePadding
                style.tailIndent = -codePadding
                out.append(NSAttributedString(string: t.replacingOccurrences(of: "\n", with: lineBreak), attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: fontSize - 3, weight: .regular),
                    .foregroundColor: fade(text, 0.9),
                ]))
            }
            // 前の塊の最後の行に付いた行間のぶんを引いて、塊の間を今までの見た目と同じにする
            style.paragraphSpacingBefore = max(0, gap - prevLineSpacing)
            let range = NSRange(location: start, length: out.length - start)
            out.addAttribute(.paragraphStyle, value: style, range: range)
            if case .quote = block { out.addAttribute(.yakQuote, value: true, range: range) }
            if case .code = block { out.addAttribute(.yakCode, value: true, range: range) }
            prevLineSpacing = style.lineSpacing
            prev = block
        }
        return out
    }

    private static func spacing(before block: MarkdownBlock, after prev: MarkdownBlock) -> CGFloat {
        switch (prev, block) {
        case (_, .heading): return 26
        case (.heading, _): return 14
        case (.bullet, .bullet): return 12
        default: return 16
        }
    }

    /// 1 行の中の Markdown(InlineMarkdown が読む。日本語の中の **…** も太字にする)
    private static func inline(_ s: String, font: NSFont, color: NSColor) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for span in InlineMarkdown.parse(s.replacingOccurrences(of: "\n", with: lineBreak)) {
            var f = font
            if span.bold { f = NSFont.systemFont(ofSize: font.pointSize, weight: .bold) }
            if span.italic { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
            if span.code { f = NSFont.monospacedSystemFont(ofSize: font.pointSize * 0.92, weight: span.bold ? .bold : .regular) }
            var attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color]
            if span.code { attrs[.backgroundColor] = NSColor(Theme.hover) }
            if span.strike { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = span.link, let url = URL(string: link) {
                attrs[.link] = url
                attrs[.foregroundColor] = NSColor(Theme.accent)
            }
            out.append(NSAttributedString(string: span.text, attributes: attrs))
        }
        return out
    }

    /// 色を薄める(ライト・ダークの切り替えに付いていく)
    static func fade(_ color: NSColor, _ k: CGFloat) -> NSColor {
        NSColor(name: nil) { ap in
            var c = color
            ap.performAsCurrentDrawingAppearance { c = color.usingColorSpace(.sRGB) ?? color }
            return c.withAlphaComponent(c.alphaComponent * k)
        }
    }

    /// 範囲の文字を普通の文章にする(印は置き換え、行の区切りは改行)
    static func plain(_ storage: NSAttributedString, range: NSRange) -> String {
        var out = ""
        var lastCopyRun: NSRange?
        storage.enumerateAttribute(.yakCopy, in: range) { value, sub, _ in
            if let rep = value as? String {
                // 印の一部だけ選んでいても、印は 1 回だけ書く
                var full = NSRange()
                _ = storage.attribute(.yakCopy, at: sub.location, effectiveRange: &full)
                if lastCopyRun != full { out += rep }
                lastCopyRun = full
            } else {
                out += (storage.string as NSString).substring(with: sub)
            }
        }
        return out.replacingOccurrences(of: lineBreak, with: "\n")
    }
}

/// コードの塊の面・引用の縦線・箇条書きの丸を描く
final class RichLayoutManager: NSLayoutManager {
    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        // 選んだ範囲の色が上に乗るよう、先に描く
        if let storage = textStorage, let container = textContainers.first {
            let chars = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
            storage.enumerateAttribute(.yakCode, in: chars) { value, range, _ in
                guard value != nil else { return }
                var rect = usedRect(forCharacters: range)
                rect.origin.x = 0
                rect.size.width = container.size.width
                rect = rect.insetBy(dx: 0, dy: -RichTextBuilder.codePadding).offsetBy(dx: origin.x, dy: origin.y)
                NSColor(Theme.codeBackground).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
            }
            storage.enumerateAttribute(.yakQuote, in: chars) { value, range, _ in
                guard value != nil else { return }
                var rect = usedRect(forCharacters: range)
                rect.origin.x = 0
                rect.size.width = 3
                rect = rect.offsetBy(dx: origin.x, dy: origin.y)
                fade(NSColor(Theme.stroke), 3).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage else { return }
        let chars = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(.yakBullet, in: chars) { value, range, _ in
            guard let indent = value as? Int else { return }
            let glyph = glyphIndexForCharacter(at: range.location)
            let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let loc = location(forGlyphAt: glyph)
            let font = (storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont) ?? .systemFont(ofSize: 16)
            let style = storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            let x = (style?.firstLineHeadIndent ?? 0) + origin.x
            // 丸の中心を 1 行目の文字の真ん中あたりに置く(今までの見た目と同じ)
            let cy = line.minY + loc.y - font.pointSize * 0.36 + origin.y
            let d: CGFloat = 7
            (indent == 0 ? NSColor(Theme.accent) : fade(NSColor(Theme.accent), 0.55)).setFill()
            NSBezierPath(ovalIn: CGRect(x: x, y: cy - d / 2, width: d, height: d)).fill()
        }
    }

    private func usedRect(forCharacters range: NSRange) -> CGRect {
        let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rect = CGRect.null
        enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in rect = rect.union(used) }
        return rect.isNull ? .zero : rect
    }

    private func fade(_ c: NSColor, _ k: CGFloat) -> NSColor { RichTextBuilder.fade(c, k) }
}
