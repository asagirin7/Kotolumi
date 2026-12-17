import Foundation

/// 訳の Markdown を、画面で描き分けるための塊に分ける。
/// 見出し・箇条書き・段落・コード・引用を扱う(表などはそのまま段落になる)。
/// ストリーミングの途中(閉じていない ** や ```)でも崩れないようにする。
public enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    /// marker は番号付きなら "1." など、ただの箇条書きなら nil。indent は入れ子の深さ
    case bullet(text: String, marker: String?, indent: Int)
    case paragraph(String)
    case code(String)
    /// > で始まる引用(続く行はまとめる)
    case quote(String)

    public static func parse(_ source: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?
        var quote: [String] = []

        func flushQuote() {
            guard !quote.isEmpty else { return }
            blocks.append(.quote(closeInline(quote.joined(separator: "\n"))))
            quote.removeAll()
        }
        func flushParagraph() {
            flushQuote()
            guard !paragraph.isEmpty else { return }
            blocks.append(.paragraph(closeInline(paragraph.joined(separator: "\n"))))
            paragraph.removeAll()
        }

        for rawLine in source.components(separatedBy: "\n") {
            let line = rawLine.replacingOccurrences(of: "\r", with: "")
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if var c = code {
                if trimmed.hasPrefix("```") {
                    blocks.append(.code(c.joined(separator: "\n")))
                    code = nil
                } else {
                    c.append(line)
                    code = c
                }
                continue
            }
            if trimmed.hasPrefix("```") {
                flushParagraph()
                code = []
                continue
            }
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }
            if trimmed.hasPrefix(">") {
                if !paragraph.isEmpty { let q = quote; quote = []; flushParagraph(); quote = q }
                quote.append(trimmed.dropFirst().trimmingCharacters(in: .whitespaces))
                continue
            }
            flushQuote()
            if let h = heading(trimmed) {
                flushParagraph()
                blocks.append(h)
                continue
            }
            if let b = bullet(line) {
                flushParagraph()
                blocks.append(b)
                continue
            }
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                continue
            }
            paragraph.append(trimmed)
        }
        flushParagraph()
        if let c = code { blocks.append(.code(c.joined(separator: "\n"))) }
        return blocks
    }

    private static func heading(_ trimmed: String) -> MarkdownBlock? {
        var level = 0
        for ch in trimmed {
            if ch == "#" { level += 1 } else { break }
        }
        if level > 0, level <= 6 {
            let rest = trimmed.dropFirst(level)
            guard rest.isEmpty || rest.first == " " else { return nil }
            let text = rest.trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : .heading(level: level, text: stripBold(text))
        }
        // 1 行まるごと太字の行は小見出しとして扱う(「**設定ファイルの内容**」など)
        if trimmed.count > 4, trimmed.hasPrefix("**"), trimmed.hasSuffix("**") {
            let inner = String(trimmed.dropFirst(2).dropLast(2))
            if !inner.contains("**"), inner.count <= 40 {
                return .heading(level: 3, text: inner.trimmingCharacters(in: CharacterSet(charactersIn: ":：").union(.whitespaces)))
            }
        }
        return nil
    }

    private static func bullet(_ line: String) -> MarkdownBlock? {
        let leading = line.prefix { $0 == " " || $0 == "\t" }
        let indent = leading.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } / 2
        let body = line.dropFirst(leading.count)
        for marker in ["- ", "* ", "+ ", "• ", "・"] where body.hasPrefix(marker) {
            let text = body.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
            return .bullet(text: closeInline(text), marker: nil, indent: min(indent, 3))
        }
        // 1. / 1) の番号付き
        let digits = body.prefix { $0.isNumber }
        if !digits.isEmpty, digits.count <= 3 {
            let after = body.dropFirst(digits.count)
            if after.hasPrefix(". ") || after.hasPrefix(") ") {
                let text = after.dropFirst(2).trimmingCharacters(in: .whitespaces)
                return .bullet(text: closeInline(text), marker: "\(digits).", indent: min(indent, 3))
            }
        }
        return nil
    }

    private static func stripBold(_ s: String) -> String {
        s.replacingOccurrences(of: "**", with: "")
    }

    /// 流れている途中で ** や ` が閉じていなければ、描くときだけ閉じる
    static func closeInline(_ s: String) -> String {
        var out = s
        if out.components(separatedBy: "**").count % 2 == 0 { out += "**" }
        let ticks = out.filter { $0 == "`" }.count
        if ticks % 2 == 1 { out += "`" }
        return out
    }
}
