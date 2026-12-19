import Foundation

/// 画面に出す文を、アプリの言語(mac の言語設定)に合わせて引く。
/// 鍵は日本語の元の文。訳は Resources/Localizable.xcstrings にあり、build-app.sh が各言語の .lproj にしてアプリに入れる。
/// 数や文字を差し込む文(L("画像は \\(n) 枚まで"))は %lld・%@ の形の鍵になる。
public func L(_ key: String.LocalizationValue) -> String {
    String(localized: key)
}

/// アプリの画面の言語(ja・en・zh-Hans・zh-Hant・ko のどれか。ほかの言語の mac では en)。
/// 訳の .lproj が無い所(テスト・qt コマンド)では L が日本語の鍵をそのまま返すので、日付なども日本語にそろえて ja
public var appLanguageCode: String {
    let bundle = Bundle.main
    guard bundle.localizations.contains("ja") else { return "ja" }
    return bundle.preferredLocalizations.first ?? "en"
}
