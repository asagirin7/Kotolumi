import AppKit
import ApplicationServices

/// 開発用: ほかのアプリの窓の信号機の位置と大きさを AX で読み、ファイルに書く。
/// アクセシビリティの許可が要るので、署名済みの Kotolumi.app から `--ax-probe <file> <アプリ名...>` で走らせる。
/// 窓は出さない。
enum AXProbe {
    static func run(output: String, appNames: [String]) {
        var lines: [String] = ["trusted: \(AXIsProcessTrusted())"]
        let names = Set(appNames)
        for app in NSWorkspace.shared.runningApplications where names.contains(app.localizedName ?? "") && app.processIdentifier != getpid() {
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(ax, 1.0)
            guard let wins = attr(ax, kAXWindowsAttribute) as? [AXUIElement], !wins.isEmpty else {
                lines.append("\(app.localizedName ?? "") (pid \(app.processIdentifier)): 窓なし")
                continue
            }
            for w in wins.prefix(4) {
                let title = (attr(w, kAXTitleAttribute) as? String) ?? ""
                let wp = point(attr(w, kAXPositionAttribute)) ?? .zero
                let ws = size(attr(w, kAXSizeAttribute)) ?? .zero
                var line = "\(app.localizedName ?? "") [\(title.prefix(24))] win=\(Int(ws.width))x\(Int(ws.height))"
                for (label, key) in [("close", kAXCloseButtonAttribute), ("min", kAXMinimizeButtonAttribute), ("zoom", kAXZoomButtonAttribute)] {
                    guard let b = attr(w, key) else { continue }
                    let btn = b as! AXUIElement
                    let bp = point(attr(btn, kAXPositionAttribute)) ?? .zero
                    let bs = size(attr(btn, kAXSizeAttribute)) ?? .zero
                    line += String(format: " %@=(%.1f,%.1f %.1fx%.1f)", label, bp.x - wp.x, bp.y - wp.y, bs.width, bs.height)
                }
                if let children = attr(w, kAXChildrenAttribute) as? [AXUIElement] {
                    let roles = children.compactMap { attr($0, kAXRoleAttribute) as? String }
                    line += " toolbar=\(roles.contains("AXToolbar"))"
                }
                // 窓の上 70pt にある押せるもの(信号機を除く)を全部挙げる。ツールバーが勝手に出したボタンを見つけるため
                var top: [String] = []
                walk(w, depth: 0) { e in
                    let role = (attr(e, kAXRoleAttribute) as? String) ?? ""
                    guard ["AXButton", "AXMenuButton", "AXPopUpButton", "AXToolbar", "AXCheckBox", "AXRadioButton"].contains(role) else { return }
                    let sub = (attr(e, kAXSubroleAttribute) as? String) ?? ""
                    if ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton"].contains(sub) { return }
                    let p = point(attr(e, kAXPositionAttribute)) ?? .zero
                    let sz = size(attr(e, kAXSizeAttribute)) ?? .zero
                    guard p.y - wp.y < 70 else { return }
                    let desc = (attr(e, kAXDescriptionAttribute) as? String) ?? (attr(e, kAXTitleAttribute) as? String) ?? (attr(e, kAXHelpAttribute) as? String) ?? ""
                    top.append(String(format: "%@'%@'@(%.0f,%.0f %.0fx%.0f)", role, desc, p.x - wp.x, p.y - wp.y, sz.width, sz.height))
                }
                line += "\n    top: " + (top.isEmpty ? "なし" : top.joined(separator: ", "))
                lines.append(line)
            }
        }
        try? lines.joined(separator: "\n").write(toFile: output, atomically: true, encoding: .utf8)
    }

    private static func walk(_ e: AXUIElement, depth: Int, _ visit: (AXUIElement) -> Void) {
        guard depth < 12 else { return }
        visit(e)
        for c in (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(c, depth: depth + 1, visit) }
    }

    private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private static func point(_ v: CFTypeRef?) -> CGPoint? {
        guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        AXValueGetValue(v as! AXValue, .cgPoint, &p)
        return p
    }

    private static func size(_ v: CFTypeRef?) -> CGSize? {
        guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        AXValueGetValue(v as! AXValue, .cgSize, &s)
        return s
    }
}
