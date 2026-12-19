import AppKit
import SwiftUI
import TranslateCore

/// README の画像を書き出す(見本のデータで描く。窓は画面に出さない)。
///   --readme-art <出力先> <app-icon.svg>
/// 出来上がり: shot-literal-dark.png・shot-plain-light.png・shot-settings-light.png(窓の角丸と影つき、背景は透明)、
/// hero.png(2560×1280。README の一番上)、social-preview.png(1280×640。GitHub の Social preview)
@MainActor
enum ReadmeArt {
    static func render(to dir: URL, icon iconURL: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // 1. そのまま(ダーク)
        let literal = sampleModel()
        guard let litShot = snapshot(PreviewRenderer.main(literal), size: CGSize(width: 1000, height: 680), dark: true) else { return }
        let litFramed = framed(litShot, dark: true)
        write(litFramed, dir.appendingPathComponent("shot-literal-dark.png"))

        // 2. やさしく(ライト)
        let plain = sampleModel()
        plain.tab = .plain
        guard let plainShot = snapshot(PreviewRenderer.main(plain), size: CGSize(width: 1000, height: 820), dark: false) else { return }
        let plainFramed = framed(plainShot, dark: false)
        write(plainFramed, dir.appendingPathComponent("shot-plain-light.png"))

        // 3. 設定(ライト。窓の中に重ねて開いたところ)
        let settings = sampleModel()
        settings.showingSettings = true
        guard let setShot = snapshot(PreviewRenderer.main(settings), size: CGSize(width: 1000, height: 680), dark: false) else { return }
        write(framed(setShot, dark: false), dir.appendingPathComponent("shot-settings-light.png"))

        // 4. サムネ
        guard let icon = NSImage(contentsOf: iconURL) else { print("アイコンを読めない: \(iconURL.path)"); return }
        let hero = HeroArt(icon: icon, front: image(litFramed), back: image(plainFramed))
        guard let heroRep = snapshot(hero, size: CGSize(width: 1280, height: 640), dark: true) else { return }
        write(heroRep, dir.appendingPathComponent("hero.png"))
        write(resized(heroRep, to: CGSize(width: 1280, height: 640)), dir.appendingPathComponent("social-preview.png"))
    }

    /// README 用の見本の文。サムネの「選ぶ → キー → 訳」と同じ話(会議が金曜に移った)にそろえる
    enum Sample {
        static let source = """
        Hi all, the meeting has been moved to Friday at 3 p.m. Please take a look at the attached slides before then, and let me know if anything needs to change.
        """
        static let literal = """
        皆さん、会議は金曜日の午後 3 時に変更になりました。それまでに添付のスライドに目を通し、直したほうがよいところがあれば知らせてください。
        """
        static let plain = """
        会議の日時が変わった、というお知らせです。

        ### 変わったこと
        - **金曜の午後 3 時に。** 会議がこの日時に移った。

        ### お願い
        - **スライドを読んでおく。** 添付のスライドに前もって目を通す。
        - **直す所は伝える。** 気になる所があれば知らせる。
        """
        /// 左の列に並べる、前に訳した短い文
        static let history = [
            "Your order has shipped",
            "Tap the gear icon to open settings",
            "Thanks for the quick reply!",
            "The package will arrive in 3-5 business days",
            "Please review the attached draft",
            "Battery life has been improved",
            "Do not leave the door open",
            "Free shipping on orders over $50",
            "Restart the app to apply changes",
        ]
    }

    /// 見本の文を入れたモデル(履歴の先頭を選んだところ)
    static func sampleModel() -> AppModel {
        let model = PreviewRenderer.makeModel(trusted: true)
        let now = Date()
        let first = HistoryEntry(createdAt: now, sourceText: Sample.source, sourceLanguage: "en", targetLanguage: "ja", model: "haiku",
                                 outputs: ["literal": Sample.literal, "plain": Sample.plain])
        var entries = [first]
        for (n, t) in Sample.history.enumerated() {
            entries.append(HistoryEntry(createdAt: now.addingTimeInterval(Double(-(n + 1) * 3600 * 9)), sourceText: t, sourceLanguage: "en",
                                        targetLanguage: "ja", model: "haiku", outputs: ["literal": "…"]))
        }
        entries[5].pinned = true
        model.entries = entries
        model.selectedID = first.id
        model.states = [first.id: [
            .literal: ModeState(phase: .done, firstTokenAfter: 0.9, elapsed: 1.8),
            .plain: ModeState(phase: .done, firstTokenAfter: 1.1, elapsed: 2.6),
        ]]
        return model
    }

    /// 画面に出さない窓で描いて、その画素(Retina なら 2 倍)を返す
    static func snapshot<V: View>(_ view: V, size: CGSize, dark: Bool) -> NSBitmapImageRep? {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: AnyView(view.environment(\.colorScheme, dark ? .dark : .light)))
        host.appearance = appearance
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        window.contentView = nil
        return rep
    }

    /// 窓の形にする: 角を丸め、信号機と細い縁を描き、下に影を落とす(まわりは透明)
    static func framed(_ shot: NSBitmapImageRep, dark: Bool, pad: CGFloat = 64, radius: CGFloat = 14) -> NSBitmapImageRep {
        let size = shot.size
        let canvas = CGSize(width: size.width + pad * 2, height: size.height + pad * 2)
        let rep = blank(canvas, scale: CGFloat(shot.pixelsWide) / size.width)
        draw(into: rep) {
            let rect = CGRect(x: pad, y: pad, width: size.width, height: size.height)
            let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 34
            shadow.shadowOffset = NSSize(width: 0, height: -14)
            shadow.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.5 : 0.25)
            shadow.set()
            NSColor.black.setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()

            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            shot.draw(in: rect)
            for (i, hex) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
                let d: CGFloat = 12
                let dot = CGRect(x: rect.minX + 18 + CGFloat(i) * 20, y: rect.maxY - 18 - d, width: d, height: d)
                nsColor(hex).setFill()
                NSBezierPath(ovalIn: dot).fill()
                NSColor.black.withAlphaComponent(0.12).setStroke()
                let ring = NSBezierPath(ovalIn: dot.insetBy(dx: 0.25, dy: 0.25))
                ring.lineWidth = 0.5
                ring.stroke()
            }
            NSGraphicsContext.restoreGraphicsState()

            (dark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.14)).setStroke()
            let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: radius, yRadius: radius)
            border.lineWidth = 0.5
            border.stroke()
        }
        return rep
    }

    static func resized(_ src: NSBitmapImageRep, to size: CGSize) -> NSBitmapImageRep {
        let rep = blank(size, scale: 1)
        draw(into: rep) {
            NSGraphicsContext.current?.imageInterpolation = .high
            src.draw(in: CGRect(origin: .zero, size: size))
        }
        return rep
    }

    static func image(_ rep: NSBitmapImageRep) -> NSImage {
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }

    private static func blank(_ size: CGSize, scale: CGFloat) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int((size.width * scale).rounded()), pixelsHigh: Int((size.height * scale).rounded()),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32)!
        rep.size = size
        return rep
    }

    private static func draw(into rep: NSBitmapImageRep, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        body()
        NSGraphicsContext.current?.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func write(_ rep: NSBitmapImageRep, _ url: URL) {
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: url)
        print("wrote \(url.lastPathComponent) \(rep.pixelsWide)x\(rep.pixelsHigh) \(data.count / 1024)KB")
    }

    static func nsColor(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// サムネ(1280×640)。アイコンの紫を地に、ロゴと「Mac 用の AI 翻訳アプリ」・ひとこと・「英文を選ぶ → キー → 日本語の訳」・傾けた画面 2 枚
private struct HeroArt: View {
    let icon: NSImage
    let front: NSImage
    let back: NSImage

    private static func c(_ hex: Int) -> Color { Color(nsColor: ReadmeArt.nsColor(hex)) }
    private let deep = c(0x3B0A45)
    private let lilac = c(0xC27BFF)
    private let cream = c(0xFFF6E5)

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Self.c(0x1F0526), deep, Self.c(0x4A1456)], startPoint: .topLeading, endPoint: .bottomTrailing)
            // 光のにじみ(blur は画面に出さない描画に写らないので、円の放射グラデーションで描く)
            RadialGradient(colors: [lilac.opacity(0.42), lilac.opacity(0)], center: .center, startRadius: 0, endRadius: 420)
                .frame(width: 840, height: 840).position(x: 1080, y: 150)
            RadialGradient(colors: [lilac.opacity(0.2), lilac.opacity(0)], center: .center, startRadius: 0, endRadius: 360)
                .frame(width: 720, height: 720).position(x: 110, y: 650)

            // 傾けて重ねた画面(後ろがライトのやさしく、前がダークのそのまま)。左の文字にかからないよう右へ寄せる
            shot(back, width: 540).rotationEffect(.degrees(7)).position(x: 1130, y: 235)
            shot(front, width: 640).rotationEffect(.degrees(-5)).position(x: 1035, y: 445)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 16) {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: 96, height: 96)
                        .padding(-8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kotolumi")
                            .font(.system(size: 56, weight: .bold, design: .rounded))
                            .foregroundStyle(cream)
                        Text("Mac 用の AI 翻訳アプリ")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Self.c(0xD7A8FF))
                    }
                }
                Spacer().frame(height: 40)
                Text("選んだ文を、すぐ翻訳。")
                    .font(.system(size: 54, weight: .heavy))
                    .foregroundStyle(cream)
                Spacer().frame(height: 10)
                Text("Select text. Press a key. Translated.")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(Self.c(0xD7A8FF))
                Spacer().frame(height: 40)
                flow
                Spacer().frame(height: 34)
                Text("Claude Code · Codex · ローカル LLM   |   macOS 15+ · 無料 · オープンソース")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(cream.opacity(0.72))
            }
            .padding(.leading, 76)
            .padding(.top, 88)
        }
        .frame(width: 1280, height: 640)
        .clipped()
    }

    /// 英文を選ぶ → ⌃⌥T → 日本語の訳(縦に並べる)
    private var flow: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 選んだ英文(選択の色)
            Text("The meeting has been moved to Friday.")
                .font(.system(size: 23, weight: .semibold))
                .foregroundStyle(cream)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(Self.c(0x7B4FD6).opacity(0.75)))
            HStack(spacing: 10) {
                Image(systemName: "arrow.down").font(.system(size: 18, weight: .bold)).foregroundStyle(lilac)
                    .frame(width: 28)
                HStack(spacing: 6) {
                    ForEach(["⌃", "⌥", "T"], id: \.self) { k in
                        Text(k)
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .foregroundStyle(deep)
                            .frame(width: 38, height: 38)
                            .background(
                                RoundedRectangle(cornerRadius: 9).fill(cream)
                                    .shadow(color: .black.opacity(0.35), radius: 0, x: 0, y: 3)
                            )
                    }
                }
                Text("を押すと")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(cream.opacity(0.8))
            }
            .padding(.leading, 4)
            // 訳(アプリのカード風)
            HStack(spacing: 10) {
                Image(nsImage: icon).resizable().interpolation(.high).frame(width: 30, height: 30)
                    .padding(-3)
                Text("会議は金曜日に変更になりました。")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(cream)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12).fill(Self.c(0x2A0C33).opacity(0.9))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(lilac.opacity(0.8), lineWidth: 1.5))
            )
        }
    }

    private func shot(_ img: NSImage, width: CGFloat) -> some View {
        Image(nsImage: img).resizable().interpolation(.high)
            .frame(width: width, height: width * img.size.height / img.size.width)
    }
}
