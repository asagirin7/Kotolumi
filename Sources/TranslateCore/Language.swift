import Foundation
import NaturalLanguage

/// 訳す先・原文の言語。code は BCP 47 に近い形(zh-Hans など)。
public struct Language: Hashable, Codable, Identifiable, Sendable {
    public let code: String
    /// 画面に出す名前(アプリの言語。L で引く)
    public let name: String
    /// プロンプトに書く名前(英語)
    public let englishName: String

    public var id: String { code }

    public init(_ code: String, _ name: String, _ englishName: String) {
        self.code = code
        self.name = name
        self.englishName = englishName
    }

    public static let all: [Language] = [
        Language("ja", L("日本語"), "Japanese"),
        Language("en", L("英語"), "English"),
        Language("zh-Hans", L("中国語(簡体)"), "Simplified Chinese"),
        Language("zh-Hant", L("中国語(繁体)"), "Traditional Chinese"),
        Language("ko", L("韓国語"), "Korean"),
        Language("fr", L("フランス語"), "French"),
        Language("de", L("ドイツ語"), "German"),
        Language("es", L("スペイン語"), "Spanish"),
        Language("it", L("イタリア語"), "Italian"),
        Language("pt", L("ポルトガル語"), "Portuguese"),
        Language("ru", L("ロシア語"), "Russian"),
        Language("vi", L("ベトナム語"), "Vietnamese"),
        Language("th", L("タイ語"), "Thai"),
        Language("id", L("インドネシア語"), "Indonesian"),
    ]

    public static let japanese = Language.all[0]
    public static let english = Language.all[1]

    /// 一覧に無い code は、その code を名前にした言語として返す
    public static func named(_ code: String) -> Language {
        all.first { $0.code == code } ?? Language(code, code, code)
    }

    /// 原文の言語を端末の中で当てる(ネットワークを使わない)
    public static func detect(_ text: String) -> Language? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(2000)))
        guard let lang = recognizer.dominantLanguage else { return nil }
        switch lang {
        case .simplifiedChinese: return named("zh-Hans")
        case .traditionalChinese: return named("zh-Hant")
        case .undetermined: return nil
        default:
            let code = lang.rawValue
            return all.first { $0.code == code } ?? Language(code, Locale(identifier: appLanguageCode).localizedString(forLanguageCode: code) ?? code, Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code)
        }
    }

    /// 原文の言語と訳す先が同じなら、代わりの言語へ訳す
    public static func resolveTarget(source: Language?, preferred: Language, fallback: Language) -> Language {
        guard let source else { return preferred }
        return source.code == preferred.code ? fallback : preferred
    }
}

public enum TranslationMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// そのままの訳
    case literal
    /// 要点をわかりやすくした訳
    case plain
    /// 画像の文字だけを訳に描き替えた画像(画像のときだけ)。出力は ImageOverlayData の JSON
    case overlay

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .literal: return L("そのまま")
        case .plain: return L("やさしく")
        case .overlay: return L("画像のまま")
        }
    }

    /// タブの名前。画像の訳では「そのまま」を「文字だけ」と呼ぶ(「画像のまま」と並ぶので)
    public func title(isImage: Bool) -> String {
        isImage && self == .literal ? L("文字だけ") : title
    }

    /// 画像の訳で選べる並び(設定の既定が左端に来て、残りはこの順)
    public static let imageOrder: [TranslationMode] = [.literal, .overlay, .plain]
    public static let textOrder: [TranslationMode] = [.literal, .plain]
}
