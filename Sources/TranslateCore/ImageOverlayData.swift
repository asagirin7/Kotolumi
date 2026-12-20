import Foundation

/// 「画像のまま」の訳の中身。文字認識で取った行(位置・色・大きさ)と、行ごとの訳。
/// 履歴には JSON にして outputs["overlay"] に置き、画面に出すたびに元の画像の上へ描く(描いた画像はファイルに残さない)
public struct ImageOverlayData: Codable, Equatable, Sendable {
    public var version = 1
    public var images: [Image]

    public struct Image: Codable, Equatable, Sendable {
        /// 元の画像の画素の幅・高さ(描くときに縮めた画像と合っているかを見る)
        public var width: Int
        public var height: Int
        public var lines: [Line]
        public init(width: Int, height: Int, lines: [Line]) { self.width = width; self.height = height; self.lines = lines }
    }

    /// 1 行。座標は画像の画素で、原点は左下
    public struct Line: Codable, Equatable, Sendable {
        public var id: String
        public var text: String
        public var tr: String = ""
        public var x: Double, y: Double, w: Double, h: Double
        public var bg: [Double]
        public var fg: [Double]
        public var bold: Bool
        public var fontSize: Double
        public var baseline: Double
        /// "left" か "center"
        public var align: String
        /// ボタンなど狭い入れ物の中(はみ出さないよう元の幅までに縮める)
        public var tight: Bool
        public var underlineY: Double?
        public var underlineH: Double?

        public init(id: String, text: String, x: Double, y: Double, w: Double, h: Double, bg: [Double], fg: [Double], bold: Bool,
                    fontSize: Double, baseline: Double, align: String, tight: Bool, underlineY: Double? = nil, underlineH: Double? = nil) {
            self.id = id; self.text = text; self.x = x; self.y = y; self.w = w; self.h = h; self.bg = bg; self.fg = fg; self.bold = bold
            self.fontSize = fontSize; self.baseline = baseline; self.align = align; self.tight = tight
            self.underlineY = underlineY; self.underlineH = underlineH
        }
    }

    public init(images: [Image]) { self.images = images }

    public var allLines: [Line] { images.flatMap(\.lines) }
    public var isEmpty: Bool { allLines.isEmpty }

    /// 訳を上から順に並べた文(履歴の題・追加の質問の前置きに使う)
    public var translatedText: String {
        allLines.map { $0.tr.isEmpty ? $0.text : $0.tr }.joined(separator: "\n")
    }

    public static func decode(_ s: String?) -> ImageOverlayData? {
        guard let s, !s.isEmpty, let d = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(ImageOverlayData.self, from: d)
    }

    public func encoded() -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return (try? e.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// 訳に渡す行(id・文・位置)。y は上からの画素
    public func promptPayload() -> String {
        var items: [[String: Any]] = []
        for (n, img) in images.enumerated() {
            for l in img.lines {
                var item: [String: Any] = ["id": l.id, "text": l.text, "x": Int(l.x), "y": Int(Double(img.height) - (l.y + l.h)), "align": l.align]
                if images.count > 1 { item["image"] = n + 1 }
                items.append(item)
            }
        }
        let data = (try? JSONSerialization.data(withJSONObject: items, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    /// モデルの返事({"id": "訳"} の JSON)を行に入れる。読めなければ nil
    public func applying(response: String) -> ImageOverlayData? {
        var t = response
        if let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}"), a < b { t = String(t[a...b]) } else { return nil }
        guard let obj = (try? JSONSerialization.jsonObject(with: Data(t.utf8))) as? [String: Any] else { return nil }
        var out = self
        for i in out.images.indices {
            for k in out.images[i].lines.indices {
                let id = out.images[i].lines[k].id
                if let s = obj[id] as? String { out.images[i].lines[k].tr = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                else { out.images[i].lines[k].tr = out.images[i].lines[k].text }
            }
        }
        return out
    }
}
