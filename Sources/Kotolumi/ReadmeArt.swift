import AppKit
import SwiftUI

/// README の画像を書き出す(見本のデータで描く。窓は画面に出さない)。
///   --readme-art <出力先> <app-icon.svg>
/// 出来上がり: shot-literal-dark.png・shot-plain-light.png・shot-settings-light.png(窓の角丸と影つき、背景は透明)、
/// hero.png(2560×1280。README の一番上)、social-preview.png(1280×640。GitHub の Social preview)
@MainActor
enum ReadmeArt {
    static func render(to dir: URL, icon iconURL: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // 1. そのまま(ダーク)
        let literal = PreviewRenderer.makeModel(trusted: true)
        guard let litShot = snapshot(PreviewRenderer.main(literal), size: CGSize(width: 1000, height: 680), dark: true) else { return }
        let litFramed = framed(litShot, dark: true)
        write(litFramed, dir.appendingPathComponent("shot-literal-dark.png"))

        // 2. やさしく(ライト)
        let plain = PreviewRenderer.makeModel(trusted: true)
        plain.tab = .plain
        guard let plainShot = snapshot(PreviewRenderer.main(plain), size: CGSize(width: 1000, height: 820), dark: false) else { return }
        let plainFramed = framed(plainShot, dark: false)
        write(plainFramed, dir.appendingPathComponent("shot-plain-light.png"))

        // 3. 設定(ライト。窓の中に重ねて開いたところ)
        let settings = PreviewRenderer.makeModel(trusted: true)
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

/// サムネ(1280×640)。アイコンの紫を地に、ロゴ・ひとこと・「選ぶ → キー → 訳」・傾けた画面 2 枚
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
                .frame(width: 840, height: 840).position(x: 1060, y: 150)
            RadialGradient(colors: [lilac.opacity(0.2), lilac.opacity(0)], center: .center, startRadius: 0, endRadius: 360)
                .frame(width: 720, height: 720).position(x: 110, y: 650)

            // 傾けて重ねた画面(後ろがライトのやさしく、前がダークのそのまま)
            shot(back, width: 560).rotationEffect(.degrees(7)).position(x: 1080, y: 250)
            shot(front, width: 680).rotationEffect(.degrees(-5)).position(x: 960, y: 430)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: 104, height: 104)
                        .padding(-10)
                    Text("Kotolumi")
                        .font(.system(size: 66, weight: .bold, design: .rounded))
                        .foregroundStyle(cream)
                }
                Spacer().frame(height: 46)
                Text("選んで、押すだけ。")
                    .font(.system(size: 60, weight: .heavy))
                    .foregroundStyle(cream)
                Spacer().frame(height: 12)
                Text("Select. Press. Understood.")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(Self.c(0xD7A8FF))
                Spacer().frame(height: 50)
                flow
                Spacer().frame(height: 30)
                Text("Claude Code · Codex · Local LLM   |   macOS 15+ · Free & open source")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(cream.opacity(0.72))
            }
            .padding(.leading, 76)
            .padding(.top, 64)
        }
        .frame(width: 1280, height: 640)
        .clipped()
    }

    /// 選んだ文字 → ⌃⌥T → 訳
    private var flow: some View {
        HStack(spacing: 12) {
            Text("notes now sync")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(cream)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(lilac.opacity(0.45)))
            arrow
            HStack(spacing: 7) {
                ForEach(["⌃", "⌥", "T"], id: \.self) { k in
                    Text(k)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(deep)
                        .frame(width: 44, height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 10).fill(cream)
                                .shadow(color: .black.opacity(0.35), radius: 0, x: 0, y: 3)
                        )
                }
            }
            arrow
            Text("メモが同期")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(cream)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).stroke(lilac, lineWidth: 1.5))
        }
    }

    private var arrow: some View {
        Image(systemName: "arrow.right").font(.system(size: 18, weight: .bold)).foregroundStyle(lilac)
    }

    private func shot(_ img: NSImage, width: CGFloat) -> some View {
        Image(nsImage: img).resizable().interpolation(.high)
            .frame(width: width, height: width * img.size.height / img.size.width)
    }
}
