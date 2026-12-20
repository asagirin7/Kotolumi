import AppKit
import CoreText
import ImageIO
import TranslateCore
import UniformTypeIdentifiers
import Vision

/// 「画像のまま」: 文字認識で行と位置を取り(analyze)、訳をもらったら、元の文字を背景の色で消して同じ所に訳を描く(render)。
/// 色・太さ・下線・揃えは元の画素から推し量る。収まらなければ縮める。画像の外の部分(アイコン・枠)は 1 画素も変えない
enum ImageOverlay {
    /// 太字とみなす線の太さ(縦の線の太さ ÷ 大文字の高さ)。見本の画面で合わせた値
    static let boldThreshold = 0.185

    // MARK: 画素

    /// 画像を元の色空間のまま RGBA8 に描いた画素(原点は左下)
    struct Pixels {
        let width: Int, height: Int
        let data: [UInt8]
        let colorSpace: CGColorSpace

        init?(_ cg: CGImage) {
            width = cg.width; height = cg.height
            let cs = cg.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
            colorSpace = cs
            guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: cs,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let p = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            data = Array(UnsafeBufferPointer(start: p, count: width * height * 4))
        }

        func at(_ x: Int, _ y: Int) -> RGB? {
            guard x >= 0, x < width, y >= 0, y < height else { return nil }
            let i = ((height - 1 - y) * width + x) * 4
            return RGB(r: Double(data[i]), g: Double(data[i + 1]), b: Double(data[i + 2]))
        }

        /// 四角のまわり(幅 t の帯)の色の中央値
        func ring(_ r: CGRect, pad: Double, t: Int = 3) -> RGB {
            var c: [RGB] = []
            let x0 = Int(r.minX - pad), x1 = Int(r.maxX + pad), y0 = Int(r.minY - pad), y1 = Int(r.maxY + pad)
            for k in 0..<t {
                for x in stride(from: x0, through: x1, by: 2) {
                    if let p = at(x, y0 - k) { c.append(p) }
                    if let p = at(x, y1 + k) { c.append(p) }
                }
                for y in stride(from: y0, through: y1, by: 2) {
                    if let p = at(x0 - k, y) { c.append(p) }
                    if let p = at(x1 + k, y) { c.append(p) }
                }
            }
            return RGB.median(c)
        }
    }

    struct RGB {
        var r: Double, g: Double, b: Double
        func dist(_ o: RGB) -> Double { let dr = r - o.r, dg = g - o.g, db = b - o.b; return (dr * dr + dg * dg + db * db).squareRoot() }
        var array: [Double] { [r, g, b] }
        init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
        init(_ a: [Double]) { r = a.count > 0 ? a[0] : 0; g = a.count > 1 ? a[1] : 0; b = a.count > 2 ? a[2] : 0 }
        static func median(_ cs: [RGB]) -> RGB { RGB(r: med(cs.map(\.r)), g: med(cs.map(\.g)), b: med(cs.map(\.b))) }
    }

    static func med(_ a: [Double]) -> Double { let s = a.sorted(); return s.isEmpty ? 0 : s[s.count / 2] }

    static func loadImage(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func hasCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) }
    }

    // MARK: 1) 文字を探して、行ごとの見た目を推し量る

    /// 画像 1 枚の行。id の頭に imageIndex を付ける(何枚でも 1 回で訳すため)
    static func analyze(url: URL, imageIndex: Int) -> ImageOverlayData.Image? {
        guard let cg = loadImage(url), let px = Pixels(cg) else { return nil }
        let W = Double(px.width), H = Double(px.height)
        var observations: [VNRecognizedTextObservation] = []
        let req = VNRecognizeTextRequest { r, _ in observations = (r.results as? [VNRecognizedTextObservation]) ?? [] }
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.automaticallyDetectsLanguage = true
        if let langs = try? req.supportedRecognitionLanguages(), !langs.isEmpty { req.recognitionLanguages = langs }
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])

        var lines: [ImageOverlayData.Line] = []
        var n = 0
        for o in observations {
            guard let cand = o.topCandidates(1).first else { continue }
            let text = cand.string.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            let b = o.boundingBox
            let r = CGRect(x: b.minX * W, y: b.minY * H, width: b.width * W, height: b.height * H)
            // 画像の縁で切れた行(上半分が隠れているなど)は訳さない
            if r.maxY > H - 4 || r.minY < 4 || r.minX < 2 || r.maxX > W - 2 { continue }
            guard r.width > 2, r.height > 4 else { continue }
            if let line = measure(text: text, rect: r, px: px, id: "\(imageIndex)-\(n)") {
                lines.append(line)
                n += 1
            }
        }
        lines.sort { ($0.y + $0.h) > ($1.y + $1.h) }
        decideAlignment(&lines, px: px)
        return ImageOverlayData.Image(width: px.width, height: px.height, lines: lines)
    }

    /// 行の色・大きさ・並びの線・太さ・下線・入れ物を推し量る
    static func measure(text: String, rect r: CGRect, px: Pixels, id: String) -> ImageOverlayData.Line? {
        let h = r.height
        let bg = px.ring(r, pad: h * 0.12)
        // 文字の色: 背景から遠い画素の上位 1/4
        var inks: [(RGB, Double)] = []
        let step = max(1, Int(r.width * h / 60000))  // 大きな行は間引いて数える
        for y in stride(from: Int(r.minY), through: Int(r.maxY), by: step) {
            for x in stride(from: Int(r.minX), through: Int(r.maxX), by: step) {
                if let p = px.at(x, y) { let d = p.dist(bg); if d > 40 { inks.append((p, d)) } }
            }
        }
        guard !inks.isEmpty else { return nil }
        inks.sort { $0.1 > $1.1 }
        let fg = RGB.median(inks.prefix(max(1, inks.count / 4)).map(\.0))
        let full = max(fg.dist(bg), 1)
        func isInk(_ x: Int, _ y: Int) -> Bool { px.at(x, y).map { $0.dist(bg) > full * 0.5 } ?? false }

        // 行ごとの墨の数(下線は箱の外にはみ出すことがあるので少し下まで)
        var rows: [Int: Int] = [:]
        for y in Int(r.minY - h * 0.25)...Int(r.maxY) {
            var c = 0
            for x in Int(r.minX)...Int(r.maxX) where isInk(x, y) { c += 1 }
            rows[y] = c
        }
        // 下線: 下半分で幅の 6 割以上が墨の、細い帯。すぐ上の行がすいている(字の底ではない)ものだけ
        var ulRows = rows.filter { $0.key < Int(r.midY) && Double($0.value) > r.width * 0.6 }.keys.sorted()
        var underline: (Double, Double)?
        if let lo = ulRows.first, let hi = ulRows.last {
            let above = Double(rows[hi + 1] ?? 0)
            if Double(hi - lo + 1) <= h * 0.12, above < r.width * 0.3 { underline = (Double(lo), Double(hi - lo + 1)) } else { ulRows = [] }
        }
        let textRows = rows.filter { !ulRows.contains($0.key) && $0.key >= Int(r.minY) }
        let maxRow = textRows.values.max() ?? 1
        let inkKeys = textRows.filter { $0.value > 0 }.keys
        let topY = Double(inkKeys.max() ?? Int(r.maxY))
        let cjk = hasCJK(text)
        let fontSize: Double, baseline: Double, capH: Double
        if cjk {
            // 漢字・かなは字の箱がほぼ 1em。底は並びの線より少し下
            let bottom = Double(inkKeys.min() ?? Int(r.minY))
            fontSize = max(topY - bottom, h * 0.5) / 0.92
            baseline = bottom + fontSize * 0.1
            capH = topY - bottom
        } else {
            let base = Double(textRows.filter { $0.value > maxRow * 3 / 10 }.keys.min() ?? Int(r.minY))
            capH = max(topY - base, h * 0.4)
            fontSize = capH / 0.71  // SF の大文字の高さはおよそ 0.71em
            baseline = base
        }
        // 太さ: 字の中ほどの横の墨の長さ(= 縦の線の太さ)の平均 ÷ 字の高さ
        var runs: [Double] = []
        for y in stride(from: Int(baseline + capH * 0.2), through: Int(baseline + capH * 0.6), by: 1) {
            var run = 0
            for x in Int(r.minX)...Int(r.maxX) + 1 {
                if isInk(x, y) { run += 1 } else if run > 0 { runs.append(Double(run)); run = 0 }
            }
        }
        let vert = runs.filter { $0 <= capH * 0.3 }
        let stroke = vert.isEmpty ? 0 : vert.reduce(0, +) / Double(vert.count)
        let bold = stroke / max(capH, 1) > boldThreshold
        // ボタンなど狭い入れ物の中か: 少し外の色が違う
        let tight = px.ring(r, pad: h * 0.12 + 14).dist(bg) > 10
        return ImageOverlayData.Line(id: id, text: text, x: r.minX, y: r.minY, w: r.width, h: r.height, bg: bg.array, fg: fg.array, bold: bold,
                                     fontSize: fontSize, baseline: baseline, align: "center", tight: tight,
                                     underlineY: underline?.0, underlineH: underline?.1)
    }

    /// 揃え: 上下の隣と左端がそろって右端がずれる行・左のすぐ隣に絵がある行は左揃え。ほかは元の箱の真ん中にそろえる
    static func decideAlignment(_ lines: inout [ImageOverlayData.Line], px: Pixels) {
        let W = Double(px.width)
        for k in lines.indices {
            let r = lines[k]
            var leftGroup = false
            for j in lines.indices where j != k {
                let o = lines[j]
                let gap = min(abs(o.y - (r.y + r.h)), abs(r.y - (o.y + o.h)))
                if gap < r.h && abs(o.x - r.x) < W * 0.012 && abs((o.x + o.w) - (r.x + r.w)) > W * 0.02 { leftGroup = true }
            }
            let bg = RGB(r.bg), full = max(RGB(r.fg).dist(bg), 1)
            var n = 0
            for y in Int(r.y)...Int(r.y + r.h) {
                for x in Int(r.x - r.h * 1.6)..<Int(r.x - r.h * 0.25) { if let p = px.at(x, y), p.dist(bg) > full * 0.4 { n += 1 } }
            }
            lines[k].align = leftGroup || Double(n) > r.h * 2 ? "left" : "center"
        }
    }

    // MARK: 2) 描き直す

    static func font(_ size: Double, bold: Bool) -> NSFont { NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular) }

    static func textWidth(_ s: String, size: Double, bold: Bool) -> Double {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font(size, bold: bold)]))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    /// 元の画像の上に訳を描いた画像。大きさが合わない(画像が差し替わった)ときは nil
    static func render(url: URL, data img: ImageOverlayData.Image) -> CGImage? {
        guard let cg = loadImage(url), cg.width == img.width, cg.height == img.height else { return nil }
        let W = Double(img.width)
        let cs = cg.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: img.width * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        func color(_ a: [Double]) -> CGColor { CGColor(colorSpace: cs, components: [RGB(a).r / 255, RGB(a).g / 255, RGB(a).b / 255, 1])! }

        let lines = img.lines
        // まず全部消す
        for l in lines {
            let pad = l.h * 0.12
            var er = CGRect(x: l.x, y: l.y, width: l.w, height: l.h).insetBy(dx: -pad, dy: -pad)
            if let uy = l.underlineY, let uh = l.underlineH { er = er.union(CGRect(x: l.x, y: uy - 1, width: l.w, height: uh + 2)) }
            ctx.setFillColor(color(l.bg))
            ctx.fill(er)
        }
        // 大きさと位置(日本語の字面は欧文の大文字より大きく見えるので少し下げる。収まらなければ縮める)
        var placed: [String: (x: Double, size: Double, width: Double)] = [:]
        for l in lines {
            let s = l.tr.isEmpty ? l.text : l.tr
            var size = l.fontSize * (hasCJK(l.text) ? 1.0 : 0.94)
            let allowed = l.tight ? l.w * 1.05 : max(l.w * 1.15, min(W * 0.82, l.w * 1.7))
            var w = textWidth(s, size: size, bold: l.bold)
            if w > allowed { size *= allowed / w; w = allowed }
            let x = l.align == "left" ? l.x : l.x + l.w / 2 - w / 2
            placed[l.id] = (x, size, w)
        }
        // 左揃えのまとまり(箇条書き)が元で中央付近にあれば、まとまりごと中央に寄せ直す
        let lefts = lines.filter { $0.align == "left" }
        var visited = Set<String>()
        for l in lefts where !visited.contains(l.id) {
            let grp = lefts.filter { abs($0.x - l.x) < W * 0.012 && abs(($0.y + $0.h / 2) - (l.y + l.h / 2)) < l.h * 3 }
            grp.forEach { visited.insert($0.id) }
            let oMin = grp.map(\.x).min() ?? l.x, oMax = grp.map { $0.x + $0.w }.max() ?? l.x
            guard grp.count >= 2, abs((oMin + oMax) / 2 - W / 2) < W * 0.04 else { continue }
            let widest = grp.compactMap { placed[$0.id]?.width }.max() ?? 0
            let nx = (oMin + oMax) / 2 - widest / 2
            for g in grp { placed[g.id]?.x = nx }
        }
        for l in lines {
            guard let p = placed[l.id] else { continue }
            let s = l.tr.isEmpty ? l.text : l.tr
            let attr = NSAttributedString(string: s, attributes: [.font: font(p.size, bold: l.bold), .foregroundColor: NSColor(cgColor: color(l.fg)) ?? .white])
            let line = CTLineCreateWithAttributedString(attr)
            ctx.textPosition = CGPoint(x: p.x, y: l.baseline)
            CTLineDraw(line, ctx)
            if let uy = l.underlineY, let uh = l.underlineH {
                ctx.setFillColor(color(l.fg))
                ctx.fill(CGRect(x: p.x, y: uy, width: p.width, height: uh))
            }
        }
        return ctx.makeImage()
    }

    // MARK: 画面に出す画像(描いたものは覚えておく)

    nonisolated(unsafe) private static var cache: [String: NSImage] = [:]

    /// 訳を描いた画像(何枚でも)。元の画像の pt の大きさ(DPI)をそのまま使う
    @MainActor
    static func images(for entry: HistoryEntry, urls: [URL]) -> [NSImage] {
        guard let raw = entry.output(.overlay), let data = ImageOverlayData.decode(raw) else { return [] }
        let key = "\(entry.id.uuidString)-\(raw.hashValue)"
        var out: [NSImage] = []
        for (i, url) in urls.enumerated() {
            let k = "\(key)-\(i)"
            if let hit = cache[k] { out.append(hit); continue }
            guard i < data.images.count, let src = NSImage(contentsOf: url) else { continue }
            let img: NSImage
            if let cg = render(url: url, data: data.images[i]) {
                img = NSImage(cgImage: cg, size: src.size)
            } else {
                img = src
            }
            if cache.count > 40 { cache.removeAll() }
            cache[k] = img
            out.append(img)
        }
        return out
    }

    /// コピー用: 描いた画像を一時フォルダに PNG で書く
    @MainActor
    static func writeTemporaryPNGs(for entry: HistoryEntry, urls: [URL]) -> [URL] {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Kotolumi-overlay", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var out: [URL] = []
        for (i, img) in images(for: entry, urls: urls).enumerated() {
            guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else { continue }
            let url = dir.appendingPathComponent("\(entry.id.uuidString)-\(i + 1).png")
            if (try? png.write(to: url)) != nil { out.append(url) }
        }
        return out
    }
}
