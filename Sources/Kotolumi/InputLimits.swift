import Foundation
import TranslateCore

/// 訳す文の文字数と、1 件の訳への追加の質問の回数の上限(設定には出さない)
enum InputLimits {
    /// 1 回に訳せる文字数(文字 = 見た目の 1 字。絵文字や結合文字も 1 字)
    static let maxCharacters = 10_000
    /// この字数を超えたら入力欄に「◯ / 10,000」を出す(いつも出すとうるさいので、近づいたときだけ)
    static let counterThreshold = 8_000
    /// 1 件の訳に続けて聞ける質問の数(答えが出たものだけ数える)
    static let maxFollowUps = 10
    /// 残りがこの数以下になったら、質問の欄に残りを出す
    static let followUpHintRemaining = 2
    /// これより長い文は、最初に「やさしく」で開く(要点から読めるように)
    static let plainFirstCharacters = 1_500

    static func opensPlainFirst(_ text: String) -> Bool {
        text.utf16.count > plainFirstCharacters && count(text) > plainFirstCharacters
    }

    /// 数える字数(前後の空白・改行は送らないので数えない)
    static func count(_ text: String) -> Int {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    /// 入力欄に字数を出すか。UTF-16 の長さは字数より短くならないので、短い文は数えずに済ませる
    static func counterValue(_ text: String) -> Int? {
        guard text.utf16.count > counterThreshold else { return nil }
        let n = count(text)
        return n > counterThreshold ? n : nil
    }

    static func isTooLong(_ text: String) -> Bool {
        text.utf16.count > maxCharacters && count(text) > maxCharacters
    }

    /// 3 桁ごとに区切った数(10,000)
    static func formatted(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.locale = Locale(identifier: "en_US_POSIX")
        f.groupingSeparator = ","
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    static var maxText: String { formatted(maxCharacters) }

    /// ⌃⌥T などで渡された文が長すぎたときの知らせ
    static var tooLongNotice: String { L("選んだ文が長すぎます(\(maxText) 字まで)。短く分けて訳してください。") }
    /// 送るボタンの吹き出し(長すぎて押せないとき)
    static var tooLongHint: String { L("\(maxText) 字までです") }
    /// 質問が上限に達したときの案内
    static var followUpLimitNotice: String { L("この訳への質問は \(maxFollowUps) 回までです。新しく訳し直してください") }
}
