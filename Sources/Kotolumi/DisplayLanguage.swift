import AppKit
import TranslateCore

/// 画面の言語の選択(設定の「表示言語」)。
/// macOS の「システム設定 > 一般 > 言語と地域 > アプリケーション」と同じく、アプリの defaults の AppleLanguages に書く。
/// 画面の文は起動したときの言語で引くので、変えたら再起動して切り替える
enum DisplayLanguage {
    /// 対応している言語(Info.plist の CFBundleLocalizations と同じ並び)
    static let codes = ["ja", "en", "zh-Hans", "zh-Hant", "ko"]

    /// その言語の名前を、その言語で
    static func nativeName(_ code: String) -> String {
        switch code {
        case "ja": return "日本語"
        case "en": return "English"
        case "zh-Hans": return "简体中文"
        case "zh-Hant": return "繁體中文"
        case "ko": return "한국어"
        default: return code
        }
    }

    /// 言語の指定(ja-JP・zh-Hans-CN・zh-TW など)を対応している言語に寄せる。対応していなければ nil
    static func match(_ tag: String) -> String? {
        let t = tag.lowercased()
        if t == "zh" || t.hasPrefix("zh-") {
            return t.contains("hant") || t.hasSuffix("-tw") || t.hasSuffix("-hk") || t.hasSuffix("-mo") ? "zh-Hant" : "zh-Hans"
        }
        return ["ja", "en", "ko"].first { t == $0 || t.hasPrefix($0 + "-") }
    }

    /// アプリに書いてある言語(無ければ Mac に合わせる = nil)
    static var saved: String? {
        guard let id = Bundle.main.bundleIdentifier,
              let langs = UserDefaults.standard.persistentDomain(forName: id)?["AppleLanguages"] as? [String],
              let first = langs.first else { return nil }
        return match(first)
    }

    static func save(_ code: String?) {
        if let code {
            UserDefaults.standard.set([code], forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        }
    }

    /// Mac の言語の設定(アプリごとの指定を除いた、全体の並び)で選ばれる言語
    static var macLanguage: String {
        let global = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication,
                                            kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? Locale.preferredLanguages
        return Bundle.preferredLocalizations(from: codes, forPreferences: global).first ?? "en"
    }

    /// いま画面に使っている言語(起動したときに決まる)
    static let current: String = appLanguageCode

    /// 選んだ言語にするのに再起動が要るか
    static func needsRestart(for choice: String?) -> Bool {
        (choice ?? macLanguage) != current
    }

    private static let reopenSettingsKey = "reopenSettingsAfterRelaunch"

    /// 開き直したら設定を出す(言語を変えて再起動したとき)。一度読んだら消す
    static func takeReopenSettings() -> Bool {
        let d = UserDefaults.standard
        guard d.bool(forKey: reopenSettingsKey) else { return false }
        d.removeObject(forKey: reopenSettingsKey)
        return true
    }

    /// 終了して、終わりきったら開き直す
    @MainActor static func relaunch() {
        UserDefaults.standard.set(true, forKey: reopenSettingsKey)
        UserDefaults.standard.synchronize()
        let pid = ProcessInfo.processInfo.processIdentifier
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.1; done; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        do {
            try p.run()
        } catch {
            UserDefaults.standard.removeObject(forKey: reopenSettingsKey)
            return
        }
        NSApp.terminate(nil)
    }
}
