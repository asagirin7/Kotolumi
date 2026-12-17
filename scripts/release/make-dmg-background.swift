// 配布用 dmg の背景を作る(scripts/release/dmg-background.png と @2x)。mac の上で動かす(システムのフォントを使う)。
//   swift scripts/release/make-dmg-background.swift                         … 背景を書き出す
//   swift scripts/release/make-dmg-background.swift mock out.png <icon.png>  … 確かめ用に、アイコンと名前を重ねた見本(@2x)を書く
// 窓は 600x540pt(下 110pt は、Finder のパスバー・下のバーが出て中が狭くなっても案内が隠れないための余白で、字は置かない)。
// アイコン(128pt)は dmg-settings.py が上の段 (150,112)・(450,112) と、下の段の「Kotolumi を開く」を (300,334) に置く。
// 名前は Finder が描くので背景には入れない。色はアプリのアイコン(濃い紫・クリーム・薄紫)に合わせる
import AppKit

let W = 600.0, H = 540.0
let sumi = NSColor(srgbRed: 0x2A / 255, green: 0x14 / 255, blue: 0x33 / 255, alpha: 1)   // 字: 濃い紫
let shu = NSColor(srgbRed: 0x7C / 255, green: 0x44 / 255, blue: 0xD9 / 255, alpha: 1)    // 矢印・縁: アプリの差し色の紫
let paper = NSColor(srgbRed: 0xF7 / 255, green: 0xF4 / 255, blue: 0xF9 / 255, alpha: 1)
let well = NSColor(srgbRed: 0xEC / 255, green: 0xE5 / 255, blue: 0xF2 / 255, alpha: 1)
let muted = NSColor(srgbRed: 0x87 / 255, green: 0x7E / 255, blue: 0x90 / 255, alpha: 1)

func render(scale s: CGFloat, _ draw: () -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * s), pixelsHigh: Int(H * s), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

/// 中心 (cx, cy) に字を置く(座標は上が 0)
func text(_ str: String, font: NSFont, color: NSColor, cx: Double, cy: Double, kern: Double = 0) {
    let a = NSAttributedString(string: str, attributes: [.font: font, .foregroundColor: color, .kern: kern])
    let size = a.size()
    a.draw(at: NSPoint(x: cx - size.width / 2, y: H - cy - size.height / 2))
}

func rr(_ x: Double, _ yTop: Double, _ w: Double, _ h: Double, _ r: Double) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: H - yTop - h, width: w, height: h), xRadius: r, yRadius: r)
}

func background() {
    paper.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    let ja = NSFont(name: "HiraginoSans-W6", size: 15) ?? NSFont.boldSystemFont(ofSize: 15)
    let en = NSFont.systemFont(ofSize: 11.5, weight: .regular)
    // ① 上の段: Kotolumi → 「アプリケーション」
    text("①  Kotolumi を「アプリケーション」フォルダにドラッグ", font: ja, color: sumi, cx: W / 2, cy: 22)
    text("Drag Kotolumi to Applications", font: en, color: muted, cx: W / 2, cy: 40)
    // アイコンの下敷き(名前まで入る高さ)
    well.setFill()
    for cx in [150.0, 450.0] { rr(cx - 82, 46, 164, 166, 24).fill() }
    // 矢印: 紫の帯と矢じり
    shu.setFill()
    let y = H - 112
    NSBezierPath(roundedRect: NSRect(x: 252, y: y - 3, width: 76, height: 6), xRadius: 3, yRadius: 3).fill()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: 322, y: y + 17))
    head.line(to: NSPoint(x: 350, y: y))
    head.line(to: NSPoint(x: 322, y: y - 17))
    head.line(to: NSPoint(x: 328, y: y))
    head.close()
    head.fill()
    // ② 下の段: 入れた後に開く入り口(「Kotolumi を開く」のアイコンの後ろに、紫の縁どりの敷き)
    text("②  コピーしたら、ここをダブルクリックして開く", font: ja, color: sumi, cx: W / 2, cy: 236)
    text("Then double-click here to open", font: en, color: muted, cx: W / 2, cy: 254)
    let button = rr(W / 2 - 100, 264, 200, 166, 26)
    NSColor.white.setFill(); button.fill()
    shu.setStroke(); button.lineWidth = 2; button.stroke()
}

func write(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let args = CommandLine.arguments
let dir = (args[0] as NSString).deletingLastPathComponent
if args.count >= 3, args[1] == "mock" {
    // 見本: 背景(@2x)に本物のアイコンと、Finder と同じ大きさの名前を重ね、上に題の帯(28pt)を付けた窓の形にする
    let iconPath = args.count >= 4 ? args[3] : "build/icon-1024.png"
    let bar = 28.0
    let content = render(scale: 2) {
        background()
        let appIcon = NSImage(contentsOfFile: iconPath)!
        let folder = NSWorkspace.shared.icon(forFile: "/Applications")
        // シンボリックリンクは Finder がエイリアスの印(左下の曲がった矢印)を付けて描く
        let alias = NSImage(size: NSSize(width: 128, height: 128), flipped: false) { r in
            appIcon.draw(in: r)
            if let sym = NSImage(systemSymbolName: "arrowshape.turn.up.right.fill", accessibilityDescription: nil) {
                let b = r.width * 0.3
                let badge = NSRect(x: r.minX + 4, y: r.minY + 4, width: b, height: b)
                NSColor.white.setFill(); NSBezierPath(ovalIn: badge.insetBy(dx: -1, dy: -1)).fill()
                sym.withSymbolConfiguration(.init(pointSize: b * 0.8, weight: .bold))?.draw(in: badge.insetBy(dx: b * 0.1, dy: b * 0.1))
            }
            return true
        }
        for (cx, cy, img, name) in [(150.0, 112.0, appIcon, "Kotolumi"), (450.0, 112.0, folder, "アプリケーション"),
                                    (300.0, 334.0, alias, "Kotolumi を開く")] {
            img.draw(in: NSRect(x: cx - 64, y: H - cy - 64, width: 128, height: 128))
            text(name, font: NSFont.systemFont(ofSize: 13), color: .black, cx: cx, cy: cy + 64 + 14)
        }
    }
    let total = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * 2), pixelsHigh: Int((H + bar) * 2), bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    total.size = NSSize(width: W, height: H + bar)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: total)
    let img = NSImage(); img.addRepresentation(content)
    img.draw(in: NSRect(x: 0, y: 0, width: W, height: H))
    NSColor(white: 0.92, alpha: 1).setFill(); NSRect(x: 0, y: H, width: W, height: bar).fill()
    NSColor(white: 0.75, alpha: 1).setFill(); NSRect(x: 0, y: H, width: W, height: 0.5).fill()
    for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
        c.setFill(); NSBezierPath(ovalIn: NSRect(x: 12 + Double(i) * 20, y: H + 8, width: 12, height: 12)).fill()
    }
    let t = NSAttributedString(string: "Kotolumi", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)])
    t.draw(at: NSPoint(x: W / 2 - t.size().width / 2, y: H + bar / 2 - t.size().height / 2))
    NSGraphicsContext.restoreGraphicsState()
    write(total, args[2])
} else {
    write(render(scale: 1, background), dir + "/dmg-background.png")
    write(render(scale: 2, background), dir + "/dmg-background@2x.png")
}
