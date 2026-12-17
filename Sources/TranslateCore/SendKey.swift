import Foundation

/// 入力欄で送るキー。もう一方(と ⇧↩)は改行になる
public enum SendKeyStyle: String, CaseIterable, Identifiable, Sendable {
    /// ⌘↩ で送る(既定)。↩ と ⇧↩ は改行
    case commandReturn
    /// ↩ で送る。⌘↩ と ⇧↩ は改行
    case returnKey

    public var id: String { rawValue }
    /// 吹き出しのキーキャップに出す記号
    public var symbol: String { self == .commandReturn ? "⌘↩" : "↩" }
}

/// ↩ を押したときにすること
public enum ReturnKeyAction: Equatable, Sendable {
    case send
    case newline
    /// 何もせず文字の欄に任せる(日本語入力の変換中の確定・⌥↩ など)
    case system
}

public enum ReturnKeyRouter {
    /// ↩(テンキーの Enter も)の振り分け。変換中はどの設定でも送らない
    public static func action(style: SendKeyStyle, command: Bool, shift: Bool, option: Bool, control: Bool,
                              composing: Bool) -> ReturnKeyAction {
        if composing { return .system }
        if option || control { return .system }
        switch style {
        case .commandReturn:
            return command && !shift ? .send : .newline
        case .returnKey:
            return command || shift ? .newline : .send
        }
    }
}
