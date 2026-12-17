import Foundation

/// 1 行の中の Markdown(太字・斜体・コード・打ち消し・リンク)を読む。
/// CommonMark の決まりでは「**「…」**と」のように記号と日本語が続くと太字にならないので、
/// 前後の文字の種類は見ずに、閉じる印があるかだけで決める(日本語の文で崩れない)
public struct InlineSpan: Equatable, Sendable {
    public var text: String
    public var bold = false
    public var italic = false
    public var code = false
    public var strike = false
    public var link: String?

    public init(text: String, bold: Bool = false, italic: Bool = false, code: Bool = false, strike: Bool = false, link: String? = nil) {
        self.text = text; self.bold = bold; self.italic = italic; self.code = code; self.strike = strike; self.link = link
    }
}

public enum InlineMarkdown {
    public static func parse(_ s: String) -> [InlineSpan] {
        let chars = Array(s)
        var spans: [InlineSpan] = []
        var buf = ""
        var bold = false, italic = false, strike = false

        func flush() {
            guard !buf.isEmpty else { return }
            spans.append(InlineSpan(text: buf, bold: bold, italic: italic, strike: strike))
            buf = ""
        }
        func has(_ token: [Character], from i: Int) -> Bool {
            guard i + token.count <= chars.count else { return false }
            return Array(chars[i..<(i + token.count)]) == token
        }
        /// i より後ろに token が(コードの外で)あるか
        func closes(_ token: [Character], after i: Int) -> Bool {
            var j = i
            var inCode = false
            while j < chars.count {
                if chars[j] == "\\" { j += 2; continue }
                if chars[j] == "`" { inCode.toggle() }
                else if !inCode, has(token, from: j) {
                    // ** を探しているときに * 1 つ、* を探しているときに ** は別物
                    if token == ["*"], has(["*", "*"], from: j) { j += 2; continue }
                    return true
                }
                j += 1
            }
            return false
        }

        var i = 0
        while i < chars.count {
            let c = chars[i]
            // \* などはそのままの文字
            if c == "\\", i + 1 < chars.count, "*_`~[]()\\#".contains(chars[i + 1]) {
                buf.append(chars[i + 1]); i += 2; continue
            }
            if c == "`" {
                if let end = chars[(i + 1)...].firstIndex(of: "`") {
                    flush()
                    spans.append(InlineSpan(text: String(chars[(i + 1)..<end]), code: true))
                    i = end + 1
                    continue
                }
            }
            if has(["*", "*"], from: i) {
                if bold || closes(["*", "*"], after: i + 2) {
                    flush(); bold.toggle(); i += 2; continue
                }
                // 閉じない ** はそのままの文字(斜体の印 2 つとは読まない)
                buf += "**"; i += 2; continue
            }
            if has(["~", "~"], from: i) {
                if strike || closes(["~", "~"], after: i + 2) {
                    flush(); strike.toggle(); i += 2; continue
                }
            }
            if c == "*" {
                // 斜体: 開くときは次が空白でなく、後ろに閉じる * があるとき(「a * b」は掛け算のまま)
                let next = i + 1 < chars.count ? chars[i + 1] : " "
                if italic || (!next.isWhitespace && closes(["*"], after: i + 1)) {
                    flush(); italic.toggle(); i += 1; continue
                }
            }
            if c == "[", let close = chars[(i + 1)...].firstIndex(of: "]"),
               close + 1 < chars.count, chars[close + 1] == "(",
               let paren = chars[(close + 2)...].firstIndex(of: ")") {
                let label = String(chars[(i + 1)..<close])
                let url = String(chars[(close + 2)..<paren]).trimmingCharacters(in: .whitespaces)
                if !label.isEmpty, !url.isEmpty, !url.contains(" ") {
                    flush()
                    for var sp in parse(label) {
                        sp.bold = sp.bold || bold; sp.italic = sp.italic || italic; sp.strike = sp.strike || strike
                        sp.link = url
                        spans.append(sp)
                    }
                    i = paren + 1
                    continue
                }
            }
            buf.append(c)
            i += 1
        }
        flush()
        return spans
    }
}
