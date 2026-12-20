import AppKit
import SwiftUI
import TranslateCore

/// 「別のテキストを翻訳」の欄。設定の送るキー(既定は ⌘↩)で翻訳(変換中は送らない)。
/// 上に文字の面(欄の幅いっぱい)、下にボタンの行。行が増えると下へ伸び(下のカードの上に重なる)、上限を超えたら中でスクロールする。
/// 欄の高さは「文字の行数ぶんの高さ + ボタンの行」だけで決まる(文字の面と外枠の大きさを別々に決めない)。
struct InputBar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @State private var textHeight: CGFloat = InputBar.lineHeight

    static let fontSize: CGFloat = 17
    /// 1 行の高さ(17pt の文字の行の高さ。NSTextView の行と合わせる)
    static var lineHeight: CGFloat { ceil(NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: fontSize))) }
    static let buttonSize: CGFloat = 34
    static let horizontalPadding: CGFloat = 20
    static let textTopInset: CGFloat = 14
    static let buttonRowGap: CGFloat = 4
    static let bottomPadding: CGFloat = 9
    /// 文字の面より下(ボタンの行と下の余白)
    static var chromeHeight: CGFloat { textTopInset + buttonRowGap + buttonSize + bottomPadding }
    /// 添えた画像のサムネイルの大きさと、その行の高さ(サムネイル + 下の間)
    static let thumbSize: CGFloat = 64
    static var thumbRowHeight: CGFloat { thumbSize + 16 }
    /// 書いている間の、空のときの高さ(1 行 + ボタンの行)。窓の中で入力欄のために空けておく場所の高さ
    static var collapsedHeight: CGFloat { chromeHeight + lineHeight }
    /// 書いていない・空のときの高さ(文字とボタンを 1 行に並べる)。文字の行の真ん中とボタンの真ん中がそろう値
    static var compactHeight: CGFloat { compactBottomPadding * 2 + buttonSize }
    static var compactBottomPadding: CGFloat { textTopInset + lineHeight / 2 - buttonSize / 2 }

    /// フォーカスがなく、文字も画像も無いときは 1 行に縮める
    @MainActor static func isCompact(_ model: AppModel) -> Bool {
        !model.inputFocused && model.input.isEmpty && model.attachments.isEmpty
    }

    /// 欄の高さ。ここ 1 か所で決める(文字の面とボタンの位置はこの中に並べるだけ)
    @MainActor static func boxHeight(_ model: AppModel, textHeight: CGFloat) -> CGFloat {
        if isCompact(model) { return compactHeight }
        return chromeHeight + textHeight + (model.attachments.isEmpty ? 0 : thumbRowHeight)
    }

    private var maxTextHeight: CGFloat { max(Self.lineHeight * 4, min(360, model.windowHeight * 0.5)) }

    var body: some View {
        let shownHeight = min(max(textHeight, Self.lineHeight), maxTextHeight)
        let hasImages = !model.attachments.isEmpty
        let compact = Self.isCompact(model)
        let focused = model.inputFocused
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                if hasImages {
                    // 添えた画像(文字の上に小さく並べる。× で外す)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(model.attachments) { a in
                                AttachmentThumb(attachment: a) { model.removeAttachment(a.id) }
                            }
                        }
                        .padding(.top, 6)
                        .padding(.trailing, 6)
                    }
                    .frame(height: Self.thumbSize + 6)
                    .padding(.top, Self.textTopInset - 6)
                    .padding(.horizontal, Self.horizontalPadding - 4)
                    // 行の高さ(thumbRowHeight)= 上の余白 + サムネイル(× のはみ出し 6 を含む)+ この下の余白
                    .padding(.bottom, Self.thumbRowHeight - (Self.thumbSize + 6) - (Self.textTopInset - 6))
                }
                ZStack(alignment: .topLeading) {
                    GrowingTextView(text: $model.input, height: $textHeight, focused: $model.inputFocused,
                                    fontSize: Self.fontSize, focusTick: model.focusInputTick,
                                    maxHeight: maxTextHeight, onSubmit: model.submitInput,
                                    onPasteboardImages: { model.addAttachments(from: $0) })
                    if model.input.isEmpty {
                        Text(hasImages ? L("補足があれば書く(なくても訳せます)") : L("訳したい文を入力・貼り付け"))
                            .font(.system(size: Self.fontSize))
                            .foregroundStyle(Theme.faint)
                            .frame(height: Self.lineHeight, alignment: .leading)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: shownHeight)
                .padding(.top, Self.textTopInset)
                .padding(.horizontal, Self.horizontalPadding)
            }

            // ボタンの行は欄の下端に付ける(縮むと文字と同じ行に上がり、広がると下へ降りる)
            HStack(spacing: 10) {
                // 字数は上限に近づいたときだけ、ボタンの行の左に出す(行はもとからあるので、欄の高さは変わらない)
                if !compact, let n = InputLimits.counterValue(model.input) {
                    CharCounter(count: n)
                        .padding(.leading, Self.horizontalPadding - 10)
                }
                Spacer(minLength: 0)
                trailingButtons(compact: compact)
            }
            .frame(height: Self.buttonSize)
            .padding(.trailing, compact ? Self.compactBottomPadding : 10)
            .padding(.bottom, compact ? Self.compactBottomPadding : Self.bottomPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .frame(height: Self.boxHeight(model, textHeight: shownHeight), alignment: .top)
        .inputBoxChrome(focused: focused, highlighted: model.dropTargeted) { model.focusInputTick += 1 }
        // 外をクリックしたらフォーカスを外すために、欄の場所を覚えておく
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.inputBoxFrame = $0 }
        // 縮む・広がるときだけ滑らかに。改行で高さが変わるときはアニメーションを掛けない(揺れの元)
        .animation(.easeOut(duration: 0.2), value: compact)
        .transaction { $0.animation = nil }
    }

    private func trailingButtons(compact: Bool) -> some View {
        HStack(spacing: 10) {
            // ⌘↩ の案内は欄に書かない(送るボタンにマウスを乗せたときの吹き出しで出す)。画像のボタンは送るボタンの隣
            IconButton(symbol: "paperclip", help: L("画像を添える")) {
                model.pickAttachments()
            }
            IconButton(symbol: "text.viewfinder", help: L("画像を切り抜いて翻訳")) {
                model.requestImageCapture?()
            }
            let empty = model.input.isEmpty && model.attachments.isEmpty
            let tooLong = model.inputTooLong
            SendButton(enabled: !empty && !tooLong, hint: tooLong ? InputLimits.tooLongHint : L("翻訳"),
                       shortcut: tooLong ? nil : settings.sendKey.symbol, symbol: SendButton.translateSymbol, action: model.submitInput)
        }
    }
}

/// 入力欄の字数「8,123 / 10,000」。上限を超えたら警告の色
struct CharCounter: View {
    let count: Int

    var body: some View {
        let over = count > InputLimits.maxCharacters
        HStack(spacing: 4) {
            if over {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            Text(verbatim: "\(InputLimits.formatted(count)) / \(InputLimits.maxText)")
                .font(.system(size: 12.5, weight: over ? .semibold : .regular).monospacedDigit())
        }
        .foregroundStyle(over ? Theme.danger : Theme.faint)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// NSTextView を包んだ入力欄。中身の高さを height に返す
struct GrowingTextView: NSViewRepresentable {
    @EnvironmentObject var settings: AppSettings
    @Binding var text: String
    @Binding var height: CGFloat
    @Binding var focused: Bool
    var fontSize: CGFloat
    var focusTick: Int
    /// これより高くなったら中でスクロールする
    var maxHeight: CGFloat
    var onSubmit: () -> Void
    /// 貼り付け・ドロップの中身に画像があれば添えて true を返す(文字としては貼らない)
    var onPasteboardImages: ((NSPasteboard) -> Bool)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> GrowingScrollView {
        let scroll = GrowingScrollView()
        scroll.drawsBackground = false
        scroll.documentCursor = .iBeam
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.hasHorizontalScroller = false
        scroll.verticalScrollElasticity = .none

        let font = NSFont.systemFont(ofSize: fontSize)
        let lineHeight = InputBar.lineHeight
        // 空でも 1 行分の高さを持たせる(高さ 0 だとキャレットが枠の外に描かれて見えない)
        let tv = SubmitTextView(frame: NSRect(x: 0, y: 0, width: 400, height: lineHeight))
        tv.minSize = NSSize(width: 0, height: lineHeight)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.containerSize = NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainerInset = .zero
        tv.delegate = context.coordinator
        tv.onSubmit = { context.coordinator.parent.onSubmit() }
        tv.sendStyle = settings.sendKey
        if onPasteboardImages != nil {
            tv.onPasteboardImages = { context.coordinator.parent.onPasteboardImages?($0) ?? false }
        }
        tv.onFocusChange = { f in DispatchQueue.main.async { context.coordinator.parent.focused = f } }
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.font = font
        tv.textColor = .labelColor
        tv.insertionPointColor = .controlAccentColor
        tv.typingAttributes = [.font: font, .foregroundColor: NSColor.labelColor]
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.string = text
        tv.maxVisibleHeight = maxHeight
        scroll.documentView = tv
        context.coordinator.textView = tv
        // 幅が変わったら(窓の幅を変えた・最初に置かれた)折り返しが変わるので高さを測り直す
        scroll.onWidthChange = { [weak coordinator = context.coordinator] in coordinator?.recalcHeight(sync: false) }
        DispatchQueue.main.async { context.coordinator.recalcHeight(sync: false) }
        if UserDefaults.standard.bool(forKey: "debugInput") {
            // 開発用: キャレットの見え方を 0.3 秒ごとに書き出す
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak scroll] t in
                guard let scroll else { t.invalidate(); return }
                MainActor.assumeIsolated { GrowingScrollView.debugDump(scroll) }
            }
        }
        return scroll
    }

    func updateNSView(_ scroll: GrowingScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = context.coordinator.textView else { return }
        tv.maxVisibleHeight = maxHeight
        tv.sendStyle = settings.sendKey
        if tv.string != text, !tv.hasMarkedText() {
            tv.string = text
            tv.typingAttributes = [.font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: NSColor.labelColor]
            context.coordinator.recalcHeight(sync: false)
        }
        if context.coordinator.lastFocusTick != focusTick {
            context.coordinator.lastFocusTick = focusTick
            DispatchQueue.main.async { tv.window?.makeFirstResponder(tv) }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: GrowingTextView
        weak var textView: SubmitTextView?
        var lastFocusTick: Int

        init(_ parent: GrowingTextView) {
            self.parent = parent
            self.lastFocusTick = parent.focusTick
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            parent.text = tv.string
            // 打った同じ流れの中で高さを変える(一拍遅れると、その間に中がスクロールして揺れる)
            recalcHeight(sync: true)
        }

        /// 中身の高さを測る。sync なら今すぐ、そうでなければ次の周回で返す(SwiftUI の更新中に呼ばれたとき)
        func recalcHeight(sync: Bool) {
            guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
            lm.ensureLayout(for: tc)
            let used = lm.usedRect(for: tc).height
            // 最後が改行のときは、その次の空の行も 1 行として数える
            let extra = lm.extraLineFragmentRect.height
            let h = ceil(max(used, InputBar.lineHeight, extra > 0 ? lm.extraLineFragmentRect.maxY : 0))
            guard abs(h - parent.height) > 0.5 else { return }
            if sync {
                parent.height = h
            } else {
                DispatchQueue.main.async { self.parent.height = h }
            }
        }
    }
}

/// 中身が欄に収まっている間は、いつも一番上を見せる(伸びる前の一瞬にスクロールして揺れないよう)
final class GrowingScrollView: NSScrollView {
    var onWidthChange: (() -> Void)?

    // 文字の面の外(行の高さに満たない所など)を押しても、窓を動かさずに書けるようにする
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let tv = documentView as? NSTextView else { return super.mouseDown(with: event) }
        window?.makeFirstResponder(tv)
        tv.mouseDown(with: event)
    }
    // カーソルは窓が決める(この枠の上にボタンが重なっても I 字にしない)
    override func resetCursorRects() {}
    /// 最後に高さを測ったときの幅(文字の面は自動で幅が追従するので、面の幅ではなくこちらで変化を見る)
    private var measuredWidth: CGFloat = 0

    override func tile() {
        super.tile()
        guard let tv = documentView as? NSTextView else { return }
        let width = contentSize.width
        if abs(tv.frame.width - width) > 0.5 { tv.setFrameSize(NSSize(width: width, height: tv.frame.height)) }
        if abs(measuredWidth - width) > 0.5 {
            measuredWidth = width
            onWidthChange?()
        }
        // 見えている高さまでは文字の面を広げる(どこを押しても入力でき、キャレットも面の中に描かれる)
        tv.minSize = NSSize(width: 0, height: max(InputBar.lineHeight, contentSize.height))
        pinToTopIfFits()
        Self.debugDump(self)
    }

    /// 開発用: defaults の debugInput が入っていれば、欄・文字の面・キャレットの実際の位置を書き出す
    static func debugDump(_ scroll: NSScrollView) {
        guard UserDefaults.standard.bool(forKey: "debugInput"), let tv = scroll.documentView as? NSTextView, let win = scroll.window else { return }
        let inWin = scroll.convert(scroll.bounds, to: nil)
        let tvInWin = tv.convert(tv.bounds, to: nil)
        let sel = tv.selectedRange()
        var caret = NSRect.zero
        if let lm = tv.layoutManager, let tc = tv.textContainer {
            let gi = lm.glyphIndexForCharacter(at: min(sel.location, max(0, (tv.string as NSString).length)))
            if (tv.string as NSString).length == 0 || sel.location >= (tv.string as NSString).length {
                caret = lm.extraLineFragmentRect
                if caret.isEmpty, (tv.string as NSString).length > 0 { caret = lm.lineFragmentRect(forGlyphAt: max(0, gi - 1), effectiveRange: nil) }
            } else {
                caret = lm.lineFragmentRect(forGlyphAt: gi, effectiveRange: nil)
            }
            _ = tc
        }
        let caretInWin = tv.convert(caret, to: nil)
        let h = win.contentView?.bounds.height ?? 0
        func top(_ r: NSRect) -> String { String(format: "(%.0f,%.0f %.0fx%.0f)", r.minX, h - r.maxY, r.width, r.height) }
        let indicator = tv.subviews.first { String(describing: type(of: $0)).contains("Insertion") }
        let ind = indicator.map { v -> String in
            let mode = (v as? NSTextInsertionIndicator).map { "\($0.displayMode.rawValue)" } ?? "?"
            return top(v.convert(v.bounds, to: nil)) + " hidden=\(v.isHidden) mode=\(mode) alpha=\(String(format: "%.2f", v.alphaValue)) layerOpacity=\(v.layer.map { String(format: "%.2f", $0.presentation()?.opacity ?? $0.opacity) } ?? "-")"
        } ?? L("なし")
        // NSTextView が入力の位置として返す矩形(画面座標)を窓の上からの座標に直す
        let fr = tv.firstRect(forCharacterRange: NSRange(location: sel.location, length: 0), actualRange: nil)
        let frWin = win.convertFromScreen(fr)
        let line = "scroll=\(top(inWin)) textview=\(top(tvInWin)) caretLine=\(top(caretInWin)) firstRect=\(top(frWin)) indicator=\(ind) fr=\(win.firstResponder === tv) key=\(win.isKeyWindow) active=\(NSApp.isActive) win=\(Int(win.frame.width))x\(Int(win.frame.height)) min=\(Int(win.minSize.width)) cmin=\(Int(win.contentMinSize.width)) fit=\(Int(win.contentView?.fittingSize.width ?? -1)) screen=\(Int(win.screen?.frame.width ?? -1))\n"
        if let fh = FileHandle(forWritingAtPath: "/tmp/qt-input-debug.txt") {
            fh.seekToEndOfFile(); fh.write(Data(line.utf8)); fh.closeFile()
        } else {
            try? line.write(toFile: "/tmp/qt-input-debug.txt", atomically: true, encoding: .utf8)
        }
    }

    func pinToTopIfFits() {
        guard let tv = documentView else { return }
        if tv.frame.height <= contentSize.height + 0.5, contentView.bounds.origin.y != 0 {
            contentView.scroll(to: .zero)
            reflectScrolledClipView(contentView)
        }
    }
}

/// 設定の送るキー(⌘↩ か ↩)で送る NSTextView。変換中(下線の付いた文字があるとき)は送らない
final class SubmitTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var sendStyle: SendKeyStyle = .commandReturn
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: カーソル
    // フォーカスがあると、窓のどこでマウスを動かしても NSTextView が I 字にしてしまう(ボタンの上でも)。
    // カーソルは窓(MainWindow.updateCursor)がマウスの下の物で決めるので、ここでは何もしない
    override func resetCursorRects() {}
    override func cursorUpdate(with event: NSEvent) {}
    override func mouseMoved(with event: NSEvent) {}
    var onPasteboardImages: ((NSPasteboard) -> Bool)?

    // MARK: 画像の貼り付け・ドロップ

    override func paste(_ sender: Any?) {
        if handlePaste(from: .general) { return }
        super.paste(sender)
    }

    /// 文字だけの欄は、クリップボードに画像しか無いと「ペースト」を押せなくする(⌘V が鳴るだけ)。
    /// 画像を添えられる欄では押せるようにする
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), canPasteImages(from: .general) { return true }
        return super.validateUserInterfaceItem(item)
    }

    /// この欄に画像を貼れるか(画像を添えられる欄で、中身に画像がある)
    func canPasteImages(from pb: NSPasteboard) -> Bool {
        onPasteboardImages != nil && PasteboardImages.hasImages(pb)
    }

    /// 文字の欄としてそのまま貼れる中身か(画像だけなら false。ふつうの NSTextView はこのとき「ペースト」を押せない)
    func canPasteAsText(from pb: NSPasteboard) -> Bool {
        !Set(readablePasteboardTypes).isDisjoint(with: pb.types ?? [])
    }

    /// 貼り付けの中身に画像があれば添える(試しでは専用の NSPasteboard を渡す)
    @discardableResult
    func handlePaste(from pb: NSPasteboard) -> Bool {
        onPasteboardImages?(pb) ?? false
    }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        super.acceptableDragTypes + [.fileURL, .png, .tiff]
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        PasteboardImages.hasImages(sender.draggingPasteboard) ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        PasteboardImages.hasImages(sender.draggingPasteboard) ? .copy : super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        if PasteboardImages.hasImages(pb), handlePaste(from: pb) { return true }
        return super.performDragOperation(sender)
    }
    var onFocusChange: ((Bool) -> Void)?
    /// これより中身が低い間は、欄の方が伸びるので中でスクロールしない
    var maxVisibleHeight: CGFloat = .greatestFiniteMagnitude

    /// ↩ のときだけ、送る・改行・欄に任せる、を決める(振り分けは ReturnKeyRouter)
    private func returnAction(_ event: NSEvent) -> ReturnKeyAction? {
        guard event.keyCode == 36 || event.keyCode == 76 else { return nil }
        let f = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        return ReturnKeyRouter.action(style: sendStyle, command: f.contains(.command), shift: f.contains(.shift),
                                      option: f.contains(.option), control: f.contains(.control), composing: hasMarkedText())
    }

    /// 送るか改行したら true
    private func handleReturn(_ event: NSEvent) -> Bool {
        switch returnAction(event) {
        case .send?: onSubmit?(); return true
        case .newline?: insertNewlineIgnoringFieldEditor(nil); return true
        case .system?, nil: return false
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // ⌘↩ はここに先に来る
        if window?.firstResponder === self, event.modifierFlags.contains(.command), handleReturn(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if handleReturn(event) { return }
        super.keyDown(with: event)
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        // 欄が伸びて収まる間は動かさない。上限を超えたらふつうにキャレットまでスクロールする
        if let lm = layoutManager, let tc = textContainer, lm.usedRect(for: tc).height + lm.extraLineFragmentRect.height <= maxVisibleHeight + 0.5 {
            (enclosingScrollView as? GrowingScrollView)?.pinToTopIfFits()
            return
        }
        super.scrollRangeToVisible(range)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocusChange?(true) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onFocusChange?(false) }
        return ok
    }
}

/// 添えた画像の小さな見本。右上の × で外す
struct AttachmentThumb: View {
    let attachment: Attachment
    let remove: () -> Void
    @State private var hover = false

    var body: some View {
        Image(nsImage: attachment.thumbnail)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fill)
            .frame(width: InputBar.thumbSize, height: InputBar.thumbSize)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.stroke.opacity(1.6), lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                Button(action: remove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.black.opacity(hover ? 0.85 : 0.65)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .offset(x: 6, y: -6)
                .tip(L("この画像を外す"))
                .accessibilityLabel("この画像を外す")
            }
            .onHover { hover = $0 }
    }
}

// MARK: 2 つの入力欄(上の「別のテキストを翻訳」と下の「追加で質問する」)で共通の部品

/// 入力欄の角丸の面・枠・影と、中のどこを押しても書けて窓は動かない下敷き。欄の中はどこでも I 字のカーソル
struct InputBoxChrome: ViewModifier {
    static let cornerRadius: CGFloat = 16
    let focused: Bool
    var highlighted = false
    let onClick: () -> Void

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    // 影は角丸の形に沿うものだけ(後ろの入れ物は透明)
                    RoundedRectangle(cornerRadius: Self.cornerRadius, style: .circular)
                        .fill(Theme.input)
                        .shadow(color: Theme.shadow, radius: focused ? 14 : 6, y: focused ? 6 : 2)
                    RoundedRectangle(cornerRadius: Self.cornerRadius, style: .circular)
                        .strokeBorder(highlighted ? Theme.accent : (focused ? Theme.accent.opacity(0.55) : Theme.stroke.opacity(1.6)),
                                      lineWidth: highlighted ? 2 : 1.1)
                    // ボタンの行の空いたところ・文字の左右を押しても書ける(窓の移動にしない)
                    FocusBackdrop(cornerRadius: Self.cornerRadius, onClick: onClick)
                }
            }
            // 欄の中はどこでも I 字(ボタンは中で指マークにしている)
            .pointerStyle(.horizontalText)
    }
}

extension View {
    func inputBoxChrome(focused: Bool, highlighted: Bool = false, onClick: @escaping () -> Void) -> some View {
        modifier(InputBoxChrome(focused: focused, highlighted: highlighted, onClick: onClick))
    }
}

/// 欄の下敷き。押されたら書く面にフォーカスを移す。窓の背景として窓を動かさない
struct FocusBackdrop: NSViewRepresentable {
    let cornerRadius: CGFloat
    let onClick: () -> Void

    final class V: NSView {
        var cornerRadius: CGFloat = 0
        var onClick: (() -> Void)?
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let sv = superview else { return nil }
            let p = convert(point, from: sv)
            return NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).contains(p) ? self : nil
        }
        override func mouseDown(with event: NSEvent) { onClick?() }
        // カーソルは窓が決める(下敷きの上の送る・添付ボタンでは指マークにするため、ここで I 字の範囲を取らない)
    }

    func makeNSView(context: Context) -> V {
        let v = V()
        v.cornerRadius = cornerRadius
        v.onClick = onClick
        return v
    }
    func updateNSView(_ v: V, context: Context) {
        v.cornerRadius = cornerRadius
        v.onClick = onClick
    }
}

/// 入力欄の右下の送るボタン(上下どちらの欄も同じ大きさ・同じ見た目)
struct SendButton: View {
    let enabled: Bool
    let hint: String
    var shortcut: String?
    /// 印(翻訳の欄は訳す印、追加の質問は送る印)
    var symbol: String = SendButton.translateSymbol
    let action: () -> Void

    /// 翻訳の欄の印と、追加の質問の欄の印(見本では候補に差し替えて描く)
    nonisolated(unsafe) static var translateSymbol = "translate"
    nonisolated(unsafe) static var followUpSymbol = "paperplane.fill"

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(enabled ? .white : Theme.faint)
                .frame(width: InputBar.buttonSize, height: InputBar.buttonSize)
                .background(Circle().fill(enabled ? Theme.accent : Theme.chip))
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .disabled(!enabled)
        .tip(hint, shortcut: shortcut)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { SendButton.debugFrames[hint] = $0 }
    }

    /// 試し用: 送るボタンの位置(欄の真ん中とそろっているかを測る)
    nonisolated(unsafe) static var debugFrames: [String: CGRect] = [:]
}
