import TranslateCore
import AppKit
import SwiftUI

/// セットアップの窓(大きさは固定。信号機は閉じるだけ)
@MainActor
final class SetupWindowController: NSObject, NSWindowDelegate {
    let flow: SetupFlow
    let window: NSWindow
    /// 閉じた(終えた・あとで・×)。AppDelegate が入れる
    var onClosed: ((SetupFlow) -> Void)?

    init(settings: AppSettings, model: AppModel, regrantOnly: Bool) {
        let flow = SetupFlow()
        flow.settings = settings
        flow.model = model
        flow.regrantOnly = regrantOnly
        if regrantOnly { flow.step = .access }
        self.flow = flow
        let size = regrantOnly ? SetupView.regrantSize : SetupView.size
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.title = regrantOnly ? L("Kotolumi の許可") : L("Kotolumi のセットアップ")
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.backgroundColor = Theme.nsWindow
        w.collectionBehavior = [.moveToActiveSpace]
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.contentView = NSHostingView(rootView:
            SetupView()
                .environmentObject(flow)
                .environmentObject(settings)
                .environmentObject(model))
        w.center()
        window = w
        super.init()
        w.delegate = self
        flow.close = { [weak self] in self?.window.close() }
    }

    func show() {
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        flow.start()
    }

    var isVisible: Bool { window.isVisible }

    func windowWillClose(_ notification: Notification) {
        flow.stop()
        onClosed?(flow)
    }
}
