import TranslateCore
import AppKit
import ServiceManagement

/// ログイン時に起動(SMAppService.mainApp。LaunchAgent は自前で置かない)
enum LoginItem {
    enum Status { case enabled, disabled, requiresApproval }

    /// システムが覚えている状態(システム設定の「ログイン項目」で外されたらそれに従う)
    static var status: Status {
        if let previewStatus { return previewStatus }
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        default: return .disabled
        }
    }

    /// オン / オフにする。失敗したら説明を返す
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return (on ? L("ログイン時の起動を設定できませんでした: ") : L("ログイン時の起動を外せませんでした: ")) + error.localizedDescription
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// 見本の描画用(システムの状態を読まずにこの状態で描く)
    nonisolated(unsafe) static var previewStatus: Status?
}
