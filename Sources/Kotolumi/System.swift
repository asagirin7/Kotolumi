import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum HotKeyID: UInt32 {
    /// 選んだ文字を訳す
    case translate = 1
    /// 窓を開く / 閉じる
    case openWindow = 2
    /// 範囲を選んで撮った画像を訳す
    case imageTranslate = 3
}

/// Carbon の RegisterEventHotKey で全体ショートカットを受ける(この部分は許可が要らない)
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlerRef: EventHandlerRef?
    var onPress: ((HotKeyID) -> Void)?

    /// combo が nil なら外すだけ。登録できなければ false
    @discardableResult
    func register(_ combo: HotKeyCombo?, for id: HotKeyID) -> Bool {
        unregister(id)
        guard let combo else { return true }
        installHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x5154_5231), id: id.rawValue) // "QTR1"
        let status = RegisterEventHotKey(combo.keyCode, combo.carbonModifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs[id.rawValue] = ref
        return true
    }

    func unregister(_ id: HotKeyID) {
        if let ref = refs.removeValue(forKey: id.rawValue) { UnregisterEventHotKey(ref) }
    }

    func unregisterAll() {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let id = HotKeyID(rawValue: hotKeyID.id) ?? .translate
            DispatchQueue.main.async { HotKeyCenter.shared.onPress?(id) }
            return noErr
        }, 1, &spec, nil, &handlerRef)
    }
}

/// 前のアプリで選ばれている文字を読む。アクセシビリティの許可が要る。
enum SelectionReader {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// システムの許可の問い合わせを出す(一度だけ呼ぶ)
    @discardableResult
    static func requestTrust() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    static func readSelectedText() async -> String? {
        guard isTrusted else { return nil }
        if let text = accessibilitySelectedText(), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text
        }
        return await copyViaKeystroke()
    }

    /// まず AX で読む(クリップボードを触らない)。読めないアプリも多い
    private static func accessibilitySelectedText() -> String? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let element = focused, CFGetTypeID(element) == AXUIElementGetTypeID()
        else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element as! AXUIElement, kAXSelectedTextAttribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    /// ⌘C を送ってクリップボードから読み、元の中身に戻す
    @MainActor
    private static func copyViaKeystroke() async -> String? {
        // ショートカットの修飾キーが離れるのを少し待つ(押されたままだと ⌘C に混ざるアプリがある)
        for _ in 0..<15 {
            let flags = NSEvent.modifierFlags.intersection([.control, .option, .shift])
            if flags.isEmpty { break }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        let pasteboard = NSPasteboard.general
        let saved = snapshot(pasteboard)
        let before = pasteboard.changeCount

        let source = CGEventSource(stateID: .privateState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)

        for _ in 0..<30 {
            try? await Task.sleep(nanoseconds: 15_000_000)
            if pasteboard.changeCount != before { break }
        }
        guard pasteboard.changeCount != before else { return nil }
        let text = pasteboard.string(forType: .string)
        restore(saved, to: pasteboard)
        return text
    }

    private static func snapshot(_ pb: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (pb.pasteboardItems ?? []).map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { dict[type] = data }
            }
            return dict
        }
    }

    private static func restore(_ saved: [[NSPasteboard.PasteboardType: Data]], to pb: NSPasteboard) {
        pb.clearContents()
        guard !saved.isEmpty else { return }
        let items = saved.map { dict -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in dict { item.setData(data, forType: type) }
            return item
        }
        pb.writeObjects(items)
    }
}
