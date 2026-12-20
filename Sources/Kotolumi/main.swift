import AppKit
import Combine
import SwiftUI
import TranslateCore

// Kotolumi: 選んだ文字をショートカットで訳す常駐アプリ(Dock には出ない。メニューバーは設定で出せる)。
//   --render-preview <dir>  画面を PNG に書き出して終える(窓は出さない)
//   --render-icon <svg> <iconset> <png> [<menubar.svg> <png>]  アプリのアイコンを SVG から各サイズに描いて終える

let arguments = CommandLine.arguments
let app = NSApplication.shared

if let i = arguments.firstIndex(of: "--render-preview"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated {
        PreviewRenderer.renderAll(to: URL(fileURLWithPath: arguments[i + 1]))
    }
    exit(0)
}
if let i = arguments.firstIndex(of: "--menu-test"), i + 1 < arguments.count {
    // --menu-test <出力先>  プルダウンのずれ・更新のボタン・表示言語・メニューの中身を画面に出さずに確かめる
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { MenuChecks.run(to: URL(fileURLWithPath: arguments[i + 1])) }
    exit(0)
}

if let i = arguments.firstIndex(of: "--setup-preview"), i + 1 < arguments.count {
    // --setup-preview <出力先>  初回のセットアップの各画面を PNG に書き出して終える(窓は画面に出さない)
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated {
        PreviewRenderer.renderSetup(to: URL(fileURLWithPath: arguments[i + 1]))
    }
    exit(0)
}
if let i = arguments.firstIndex(of: "--setup-try-test"), i + 1 < arguments.count {
    // --setup-try-test <出力先>  試す画面で本物の翻訳を 1 回流す(窓は画面に出さない)
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated {
        PreviewRenderer.setupTryTest(to: URL(fileURLWithPath: arguments[i + 1]),
                                     image: i + 2 < arguments.count ? URL(fileURLWithPath: arguments[i + 2]) : nil)
    }
    exit(0)
}
if let i = arguments.firstIndex(of: "--overlay-test"), i + 2 < arguments.count {
    // --overlay-test <出力先> <画像>  画像のまま翻訳を本物の翻訳で通し、タブと設定を PNG に書く(窓は画面に出さない)
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { OverlayChecks.run(to: URL(fileURLWithPath: arguments[i + 1]), image: URL(fileURLWithPath: arguments[i + 2])) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--viewer-test"), i + 2 < arguments.count {
    // --viewer-test <出力先> <画像>  拡大表示・上の帯のダブルクリック・慣性のスクロール(窓は画面に出さない)
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { ViewerChecks.run(to: URL(fileURLWithPath: arguments[i + 1]), image: URL(fileURLWithPath: arguments[i + 2])) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--star-test"), i + 1 < arguments.count {
    // --star-test <出力先>  訳した回数の数え方と、感謝と Star の案内の見た目(窓は画面に出さない)
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { StarPromptChecks.run(to: URL(fileURLWithPath: arguments[i + 1])) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--scroll-end-test"), i + 1 < arguments.count {
    // --scroll-end-test <出力ファイル>  指を止めてから離したとき、離した後に一覧を流さない直し(窓は画面に出さない)
    app.setActivationPolicy(.accessory)
    MainActor.assumeIsolated { ScrollEndChecks.run(to: arguments[i + 1]) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--limits-test"), i + 1 < arguments.count {
    // --limits-test <出力先>  訳す文字数と追加の質問の回数の上限(窓は画面に出さない)
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { LimitChecks.run(to: URL(fileURLWithPath: arguments[i + 1])) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--scrollbar-test"), i + 1 < arguments.count {
    // --scrollbar-test <出力ファイル>  窓を出したとき、触っていない一覧にスクロールバーが出るか(窓は透明のまま画面の外、前に出さない)
    app.setActivationPolicy(.accessory)
    MainActor.assumeIsolated { ScrollbarChecks.run(to: arguments[i + 1]) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--hover-test"), i + 1 < arguments.count {
    // --hover-test <出力ファイル>  履歴の行の操作ボタンが乗って 0.2 秒後に出るか(窓は画面に出さない)
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { HoverChecks.run(to: arguments[i + 1]) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--readme-art"), i + 2 < arguments.count {
    // --readme-art <出力先> <app-icon.svg>  README の画像(スクショ・サムネ)を書き出して終える
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated {
        ReadmeArt.render(to: URL(fileURLWithPath: arguments[i + 1]), icon: URL(fileURLWithPath: arguments[i + 2]))
    }
    exit(0)
}
if let i = arguments.firstIndex(of: "--attach-test"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated {
        PreviewRenderer.attachTest(to: URL(fileURLWithPath: arguments[i + 1]))
    }
    exit(0)
}
if let i = arguments.firstIndex(of: "--rich-copy-test"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { PreviewRenderer.richCopyTest(to: arguments[i + 1]) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--tab-width-test"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { PreviewRenderer.tabWidthTest(to: arguments[i + 1]) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--cursor-test"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { PreviewRenderer.cursorTest(to: arguments[i + 1]) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--anim-frames-test"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { PreviewRenderer.animFramesTest(to: URL(fileURLWithPath: arguments[i + 1])) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--expand-frames-test"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated {
        PreviewRenderer.expandFramesTest(to: URL(fileURLWithPath: arguments[i + 1]))
    }
    exit(0)
}
if let i = arguments.firstIndex(of: "--input-layout-test"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated {
        PreviewRenderer.inputLayoutTest(to: arguments[i + 1])
    }
    exit(0)
}
if let i = arguments.firstIndex(of: "--click-test"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { PreviewRenderer.clickTest(to: arguments[i + 1]) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--followup-test"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { PreviewRenderer.followUpTest(to: arguments[i + 1], models: Array(arguments[(i + 2)...])) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--models-test"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated { PreviewRenderer.modelsTest(to: arguments[i + 1]) }
    exit(0)
}
if let i = arguments.firstIndex(of: "--render-icon"), i + 3 < arguments.count {
    // --render-icon <app-icon.svg> <iconset のフォルダ> <1024 の png> [<menubar.svg> <見本の png>]
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated {
        let a = arguments
        PreviewRenderer.renderIcon(svg: URL(fileURLWithPath: a[i + 1]), iconset: URL(fileURLWithPath: a[i + 2]), png: URL(fileURLWithPath: a[i + 3]),
                                   menubarSVG: i + 4 < a.count ? URL(fileURLWithPath: a[i + 4]) : nil,
                                   menubarPreview: i + 5 < a.count ? URL(fileURLWithPath: a[i + 5]) : nil)
    }
    exit(0)
}

if let i = arguments.firstIndex(of: "--ax-probe"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    AXProbe.run(output: arguments[i + 1], appNames: Array(arguments[(i + 2)...]))
    exit(0)
}

if let i = arguments.firstIndex(of: "--ax-input"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    AXCaretProbe.runLayout(output: arguments[i + 1])
    exit(0)
}
if let i = arguments.firstIndex(of: "--ax-caret"), i + 1 < arguments.count {
    app.setActivationPolicy(.prohibited)
    AXCaretProbe.run(output: arguments[i + 1], text: i + 2 < arguments.count ? arguments[i + 2] : nil)
    exit(0)
}

if let i = arguments.firstIndex(of: "--ax-window-experiment"), i + 1 < arguments.count {
    app.setActivationPolicy(.accessory)
    MainActor.assumeIsolated { AXWindowExperiment.run(output: arguments[i + 1]) }
    exit(0)
}

// 窓を出しただけではスクロールバーを出さない(ScrollerFlash.swift)
ScrollerFlash.suppressOnWindowOrderIn()
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
// Dock に出す設定なら、起動しきる前からふつうのアプリにしておく。
// (Info.plist は LSUIElement。起動した後でふつうのアプリに変えると、メニューバーに名前は出ても押しても開かない)
app.setActivationPolicy(UserDefaults.standard.bool(forKey: "showInDock") ? .regular : .accessory)
app.run()

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let settings = AppSettings()
    lazy var model = AppModel(settings: settings, store: HistoryStore(fileURL: HistoryStore.defaultURL))
    private var statusItem: NSStatusItem?
    private var mainWindow: NSWindow?
    private var escMonitor: Any?
    private var clickMonitor: Any?
    private var copyMonitor: Any?
    private var lastCopyAt: Date?
    private var capturing = false
    private var appearanceSink: AnyCancellable?
    private var menuBarSink: AnyCancellable?
    private var dockSink: AnyCancellable?
    /// 初回のセットアップ・許可だけの窓
    private var setup: SetupWindowController?

    /// ログイン項目として起こされた(このときは窓を出さない)
    private var launchedAtLogin = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        if let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication,
           event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            launchedAtLogin = true
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        // メニューバーのアイコンは設定でオンのときだけ。切り替えたらすぐ出し入れする
        menuBarSink = settings.$showInMenuBar.removeDuplicates().sink { [weak self] show in
            self?.setStatusItemVisible(show)
        }
        model.startPurgeTimer()
        model.watchDayChange()
        HotKeyCenter.shared.onPress = { [weak self] id in
            switch id {
            case .translate: self?.hotKeyPressed()
            case .openWindow: self?.toggleMainWindow()
            case .imageTranslate: self?.startImageCapture()
            }
        }
        model.requestImageCapture = { [weak self] in self?.startImageCapture() }
        model.requestSetup = { [weak self] regrantOnly in self?.showSetup(regrantOnly: regrantOnly) }
        // 初回のセットアップを出すのは、許可が無く履歴も無い人だけ。それ以外の人は済んだことにする
        // (以後は許可が外れても、許可だけの窓を出す)
        if !settings.setupDone && !setupPending { settings.setupDone = true }
        // 外観(自動 / ライト / ダーク)はすぐに効かせる
        appearanceSink = settings.$appearanceRaw.sink { raw in
            NSApp.appearance = (AppearanceMode(rawValue: raw) ?? .auto).nsAppearance
        }
        model.registerHotKeys()
        model.prepareLocalModelIfNeeded()
        model.refreshModels()
        AppUpdater.shared.start()

        // Finder や Spotlight から開いたら窓を出す(Dock にもメニューバーにも出ないので、ショートカットを忘れたときの戻り道)。
        // 裏で起こされたとき(open -g・ログイン時)は前に来ないので出さない
        applyActivationPolicy()
        dockSink = settings.$showInDock.dropFirst().removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async { self?.applyActivationPolicy() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, !self.launchedAtLogin else { return }
            // セットアップの途中で開き直されたら(前に出ていなくても)続きを出す
            if self.setupPending, NSApp.isActive || self.settings.setupStep != nil {
                self.showSetup(regrantOnly: false)
            } else if DisplayLanguage.takeReopenSettings() {
                // 表示言語を変えて再起動したときは、設定を開いたところに戻す
                self.showSettings()
            } else if NSApp.isActive {
                self.showMainWindow()
            }
        }

        // ⌘C 連打: ほかのアプリで ⌘C を 2 回続けて押したら、コピーされた文字を訳す(アクセシビリティの許可が要る)
        copyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 8, !event.isARepeat,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command
            else { return }
            Task { @MainActor in self?.copyPressed() }
        }

        // 入力欄の外をクリックしたら、入力欄のフォーカスを外す(押したものの動きはそのまま)
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, let w = event.window, w === self.mainWindow, w.firstResponder is SubmitTextView,
                  let content = w.contentView else { return event }
            let p = content.convert(event.locationInWindow, from: nil)
            let top = CGPoint(x: p.x, y: content.isFlipped ? p.y : content.bounds.height - p.y)
            // 上の入力欄・追加で質問する欄の外を押したら外す。押した先が別の入力欄ならそちらに移るだけ
            if !self.model.inputBoxFrame.contains(top), !self.model.followUpBoxFrame.contains(top) {
                let before = w.firstResponder
                DispatchQueue.main.async {
                    if w.firstResponder === before { w.makeFirstResponder(nil) }
                }
            }
            return event
        }

        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // セットアップの「試してみる」で見本の文に ⌘C 連打(自分の窓のキーは上の見張りに来ないので、ここで受ける)
            if event.keyCode == 8, !event.isARepeat, let self, self.setupTrying != nil,
               event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command {
                self.copyPressed()
                return event
            }
            // プルダウンの一覧が開いていれば、キーはその一覧が受ける(上下・↩・esc)
            if FloatLayer.anyPopupOpen { return event }
            // 感謝と Star の案内: esc で閉じる。ほかのキーは後ろの入力欄に届けない
            if let self, self.model.showingStarPrompt, let w = self.mainWindow, w.isKeyWindow,
               !event.modifierFlags.contains(.command) {
                if event.keyCode == 53 { self.model.dismissStarPrompt() }
                return nil
            }
            // 何にもフォーカスが無いときに Enter を押したら、上の入力欄に移る
            // 設定を開いているときの esc は設定を閉じる(ショートカットの記録中なら記録だけやめる。記録の側が受ける)
            // 画像の拡大表示: esc で閉じる、⌘+ ⌘− ⌘0 ⌘1 で倍率、← → で前後の画像
            if let self, self.model.viewer != nil, let w = self.mainWindow, w.isKeyWindow,
               let handled = Self.viewerKey(event, model: self.model) {
                return handled ? nil : event
            }
            if event.keyCode == 53, let self, self.model.showingSettings, let w = self.mainWindow, w.isKeyWindow {
                if self.model.recordingShortcut { return event }
                self.model.closeSettings()
                return nil
            }
            if event.keyCode == 36 || event.keyCode == 76, let self, let w = self.mainWindow, w.isKeyWindow, w.attachedSheet == nil,
               !self.model.showingSettings,
               event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
               !(w.firstResponder is NSText), !(w.firstResponder is NSTextView) {
                self.model.focusInputTick += 1
                return nil
            }
            if event.keyCode == 53, let self, let w = self.mainWindow, w.isKeyWindow {
                // 書いている途中なら、まずフォーカスだけ外す。もう一度で窓をしまう
                if w.firstResponder is SubmitTextView {
                    if let tv = w.firstResponder as? SubmitTextView, tv.hasMarkedText() { return event }
                    w.makeFirstResponder(nil)
                } else {
                    self.hideMainWindow()
                }
                return nil
            }
            return event
        }
    }

    /// 拡大表示のキー。受けたら true、そのまま流すなら false、関係なければ nil
    static func viewerKey(_ event: NSEvent, model: AppModel) -> Bool? {
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let chars = event.charactersIgnoringModifiers ?? ""
        let zoom = model.viewerZoom
        if event.keyCode == 53 { model.closeViewer(); return true }
        if mods == .command || mods == [.command, .shift] {
            switch chars {
            case "+", "=", ";": zoom.zoomIn(); return true
            case "-": zoom.zoomOut(); return true
            case "0": zoom.fit(); return true
            case "1": zoom.actualSize(); return true
            default: return false
            }
        }
        if mods.isEmpty {
            // ← → は 原文 / 訳 の切り替え(画面の切り替えの並びと同じ向き)。訳が無ければ前後の画像へ。
            // ↑ ↓ は前後の画像(前の版で何枚か添えた履歴のとき)
            switch event.keyCode {
            case 123: if model.viewerCanToggle { model.setViewerTranslated(false) } else { model.moveViewer(by: -1) }; return true
            case 124: if model.viewerCanToggle { model.setViewerTranslated(true) } else { model.moveViewer(by: 1) }; return true
            case 126: model.moveViewer(by: -1); return true
            case 125: model.moveViewer(by: 1); return true
            default: break
            }
        }
        // 拡大表示の後ろの入力欄などにキーを届けない
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.persist()
        model.shutdown()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if setupPending || setup?.isVisible == true { showSetup(regrantOnly: false) } else { showMainWindow() }
        return true
    }

    // MARK: セットアップ

    /// 初回のセットアップがまだ(終えておらず、許可も履歴も無い)
    private var setupPending: Bool {
        !settings.setupDone && (settings.setupStep != nil || (!SelectionReader.isTrusted && model.entries.isEmpty))
    }

    /// セットアップの窓を出している間と、設定で Dock に出すときは、ふつうのアプリとして Dock にアイコンを出す
    private func applyActivationPolicy() {
        setPolicy((setup?.isVisible == true || settings.showInDock) ? .regular : .accessory)
    }

    /// 次に前に来たとき、メニューバーを効かせ直す
    private var menuBarNeedsRefresh = false

    private func setPolicy(_ want: NSApplication.ActivationPolicy) {
        guard NSApp.activationPolicy() != want else { return }
        NSApp.setActivationPolicy(want)
        if want == .regular { refreshMenuBar() }
    }

    /// LSUIElement のアプリを動いている途中でふつうのアプリに変えると、メニューバーに名前は出るのに押しても開かない
    /// (AppKit の昔からの不具合。ほかのアプリに切り替えて戻ると直る)。そこで一度 Dock に前を譲り、すぐ自分に戻す
    /// (Electron の app.dock.show() と同じ手当て)。前にいないときは、次に前に来たときに行う
    private func refreshMenuBar() {
        guard NSApp.isActive else { menuBarNeedsRefresh = true; return }
        menuBarNeedsRefresh = false
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return }
        let front = NSApp.keyWindow
        NSApp.yieldActivation(to: dock)
        dock.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            NSApp.activate(ignoringOtherApps: true)
            (front?.isVisible == true ? front : NSApp.windows.first { $0.isVisible && $0.canBecomeKey })?.makeKeyAndOrderFront(nil)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if menuBarNeedsRefresh, NSApp.activationPolicy() == .regular {
            DispatchQueue.main.async { self.refreshMenuBar() }
        }
    }

    /// セットアップの窓を出す。regrantOnly なら許可の手順だけの細い窓
    func showSetup(regrantOnly: Bool) {
        if let s = setup, s.isVisible {
            // 全部の手順を出しているときに許可だけを頼まれたら、そのまま前に出す
            if s.flow.regrantOnly == regrantOnly || !s.flow.regrantOnly {
                s.show()
                return
            }
            s.onClosed = nil
            s.window.close()
        }
        let s = SetupWindowController(settings: settings, model: model, regrantOnly: regrantOnly)
        // 開き直した後(画面収録の「終了して再度開く」など)は、前の手順から続ける
        if !regrantOnly, !settings.setupDone, let n = settings.setupStep, let st = SetupStep(rawValue: n), st != .welcome {
            s.flow.resume(at: st)
        }
        s.onClosed = { [weak self] flow in
            guard let self else { return }
            self.setup = nil
            self.applyActivationPolicy()
            self.model.accessibilityTrusted = SelectionReader.isTrusted
            // 終えたら翻訳の窓を出す(試した訳がそのまま並んでいる)
            if flow.finished { self.showMainWindow() }
        }
        setup = s
        if !regrantOnly { mainWindow?.orderOut(nil) }
        setPolicy(.regular)
        s.show()
    }

    /// セットアップの「試してみる」を出している
    private var setupTrying: SetupFlow? {
        guard let s = setup, s.isVisible, !s.flow.regrantOnly, s.flow.step == .tryIt else { return nil }
        return s.flow
    }

    // MARK: 貼り付け

    /// どの入力欄にもフォーカスが無いときの ⌘V(responder chain の最後にここへ来る)。
    /// 画像なら上の入力欄に添え、文字なら上の入力欄に移って貼る
    @objc func paste(_ sender: Any?) {
        guard let w = mainWindow, w.isKeyWindow else { return }
        if model.addAttachments(from: .general) { return }
        model.focusInputTick += 1
        DispatchQueue.main.async {
            if let tv = w.firstResponder as? SubmitTextView { tv.paste(sender) }
        }
    }

    // MARK: ショートカット

    private func hotKeyPressed() {
        // セットアップの「試してみる」なら、選んだ文字を訳して結果をその画面に出す
        if let flow = setupTrying, let s = setup {
            Task { @MainActor in
                guard SelectionReader.isTrusted else { flow.tryState = .cannotRead; s.show(); return }
                if s.window.isKeyWindow && NSApp.isActive {
                    flow.tryTranslate(flow.sampleSelection())
                } else {
                    // ほかのアプリで選んだ文字でも試せる
                    let text = await SelectionReader.readSelectedText()
                    s.show()
                    flow.tryTranslate(text)
                }
            }
            return
        }
        // セットアップの途中は、その窓を前に出すだけ
        if let s = setup, s.isVisible, !s.flow.regrantOnly {
            s.show()
            return
        }
        // 許可が外れていたら、許可の手順だけの窓を出す
        if !SelectionReader.isTrusted {
            model.accessibilityTrusted = false
            showSetup(regrantOnly: settings.setupDone)
            return
        }
        // 窓が一番前にあるときに押したら、しまって前のアプリに戻す(後ろにあるだけなら、ほかのアプリで選んだ文字を訳す)
        if isMainWindowFrontmost {
            hideMainWindow()
            return
        }
        Task { @MainActor in
            // 前のアプリが前にいるうちに選ばれた文字を読む
            await model.translateSelection()
            showMainWindow()
        }
    }

    private func copyPressed() {
        guard settings.quickTrigger.usesDoubleCopy else { return }
        let now = Date()
        if let last = lastCopyAt, now.timeIntervalSince(last) < 0.45 {
            lastCopyAt = nil
            Task { @MainActor in
                // 2 回目の ⌘C がクリップボードに入るのを少し待つ
                try? await Task.sleep(nanoseconds: 150_000_000)
                let text = NSPasteboard.general.string(forType: .string)
                // セットアップの「試してみる」なら、結果をその画面に出す
                if let flow = setupTrying {
                    setup?.show()
                    flow.tryTranslate(text)
                    return
                }
                if let text { model.translate(text) }
                showMainWindow()
            }
        } else {
            lastCopyAt = now
        }
    }

    // MARK: 画像翻訳

    /// 窓を隠して ⌘⇧4 と同じ範囲選びで撮り、撮れたら訳して窓を戻す。esc ならファイルができないので何もしない
    @objc func startImageCapture() {
        guard !capturing else { return }
        capturing = true
        let wasVisible = mainWindow?.isVisible ?? false
        mainWindow?.orderOut(nil)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Kotolumi-capture-\(UUID().uuidString).png")
        // 窓が出ていたら消えきってから撮り始める。出ていなければすぐ範囲選びに入る
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasVisible ? 0.2 : 0)) { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-i", "-x", file.path]
            p.terminationHandler = { _ in
                Task { @MainActor in self?.captureFinished(file: file, wasVisible: wasVisible) }
            }
            do {
                try p.run()
            } catch {
                self?.captureFinished(file: file, wasVisible: wasVisible)
            }
        }
    }

    @objc func startImageCaptureFromMenu() {
        DispatchQueue.main.async { self.startImageCapture() }
    }

    private func captureFinished(file: URL, wasVisible: Bool) {
        capturing = false
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        // セットアップの「試してみる」から撮ったら、結果をその画面に出す
        if let flow = setupTrying {
            if size > 0 {
                flow.tryTranslateImage(file)
                try? FileManager.default.removeItem(at: file)
            }
            setup?.show()
            return
        }
        if size > 0 {
            model.translateImage(at: file)
            try? FileManager.default.removeItem(at: file)
            showMainWindow()
        } else if wasVisible {
            showMainWindow()
        }
    }

    private func toggleMainWindow() {
        if isMainWindowFrontmost {
            hideMainWindow()
        } else {
            showMainWindow()
        }
    }

    /// Kotolumi の窓が一番前(key)にあるか。ほかのアプリの後ろにあるだけなら false
    private var isMainWindowFrontmost: Bool {
        guard let w = mainWindow, w.isVisible, NSApp.isActive else { return false }
        return w.isKeyWindow || w.attachedSheet != nil
    }

    /// 窓をしまい、直前のアプリにフォーカスを戻す(履歴や書きかけの文字はそのまま)
    private func hideMainWindow() {
        // しまう前に入力欄のフォーカスを外す(次に出したとき、前の欄に戻らないように。書きかけの文字は残る)
        if let w = mainWindow, w.firstResponder is SubmitTextView, !((w.firstResponder as? NSTextView)?.hasMarkedText() ?? false) {
            w.makeFirstResponder(nil)
        }
        NSApp.hide(nil)
        model.windowClosed()
    }

    // MARK: 窓

    @objc func showMainWindow() {
        // 眠っている間に日をまたいでいても、出すときに今日・昨日の見出しをそろえる
        if !Calendar.current.isDate(model.today, inSameDayAs: Date()) { model.today = Date() }
        if mainWindow == nil {
            let w = MainWindow.make(content: NSHostingView(rootView:
                MainView()
                    .environmentObject(model)
                    .environmentObject(settings)))
            // 上の入力欄は信号機の帯に重なる。帯の中でも押したら欄に届ける
            w.passThrough = { [weak self] in self.map { [$0.model.inputBoxFrame] } ?? [] }
            w.blockTitlebarZoom = { [weak self] in self.map { $0.model.viewer != nil || $0.model.showingSettings || $0.model.showingStarPrompt } ?? false }
            // 感謝と Star の案内は、窓が出ていて一番前にあるときだけ出す
            model.starPromptPresentable = { [weak self] in self?.isMainWindowFrontmost ?? false }
            w.setFrameAutosaveName("KotolumiMain")
            if !w.setFrameUsingName("KotolumiMain") { w.center() }
            mainWindow = w
            // 「残さない」のときは窓を閉じたら履歴を消す
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if w.firstResponder is SubmitTextView { w.makeFirstResponder(nil) }
                    self?.model.windowClosed()
                }
            }
            model.accessibilityTrusted = SelectionReader.isTrusted
            bringToFront(w)
            dropAutoFocus(w)
            model.mainWindowShown()
            return
        }
        model.accessibilityTrusted = SelectionReader.isTrusted
        if let w = mainWindow {
            bringToFront(w)
            dropAutoFocus(w)
            model.mainWindowShown()
        }
    }

    /// 窓を出したときは、どの入口でも入力欄にフォーカスを置かない(入力欄は本人が押したときだけ)。
    /// AppKit が最初の入力欄や前回の欄に戻すので、窓そのものを最初の応答者にする。
    /// Enter・⌘V など、本人の操作で欄に移るときは tick が進むので、その後は外さない
    private func dropAutoFocus(_ w: NSWindow) {
        let ticks = (model.focusInputTick, model.focusFollowUpTick)
        let drop = { [weak self] in
            guard let self, (self.model.focusInputTick, self.model.focusFollowUpTick) == ticks else { return }
            if w.firstResponder is SubmitTextView { w.makeFirstResponder(nil) }
        }
        drop()
        DispatchQueue.main.async(execute: drop)
    }

    /// 設定はメインの窓の中に sheet で開く
    @objc func showSettings() {
        showMainWindow()
        model.openSettings()
    }

    /// メニューバーのメニューから: メニューが閉じてから前に出す(閉じる前だと前に出ないことがある)
    @objc func showMainWindowFromMenu() {
        DispatchQueue.main.async { self.showMainWindow() }
    }

    @objc func showSettingsFromMenu() {
        DispatchQueue.main.async { self.showSettings() }
    }

    /// メニューバー常駐のアプリは NSApp.activate() だけでは前に出ないことがあるので、強めに前へ出す
    private func bringToFront(_ w: NSWindow) {
        if NSApp.isHidden { NSApp.unhide(nil) }
        if w.isMiniaturized { w.deminiaturize(nil) }
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
    }

    // MARK: メニュー

    private func setStatusItemVisible(_ show: Bool) {
        if show {
            if statusItem == nil { buildStatusItem() }
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // アプリのアイコンと同じ形の単色テンプレート(明るい・暗いメニューバーで色が自動で変わる)
        if let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg"), let glyph = NSImage(contentsOf: url) {
            glyph.size = NSSize(width: 18, height: 18)
            glyph.isTemplate = true
            glyph.accessibilityDescription = "Kotolumi"
            item.button?.image = glyph
        } else {
            item.button?.image = NSImage(systemSymbolName: "translate", accessibilityDescription: "Kotolumi")
        }
        let menu = NSMenu()
        menu.addItem(withTitle: L("翻訳の窓を開く"), action: #selector(showMainWindowFromMenu), keyEquivalent: "")
        menu.addItem(withTitle: L("画像を切り抜いて翻訳…"), action: #selector(startImageCaptureFromMenu), keyEquivalent: "")
        menu.addItem(withTitle: L("設定…"), action: #selector(showSettingsFromMenu), keyEquivalent: ",")
        menu.addItem(withTitle: L("アップデートを確認…"), action: #selector(checkForUpdates), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Kotolumi を終了"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for i in menu.items where i.action != #selector(NSApplication.terminate(_:)) { i.target = self }
        item.menu = menu
        statusItem = item
    }

    @objc private func checkForUpdates() { AppUpdater.shared.checkForUpdates() }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    /// ⌘C・⌘V・⌘W などを効かせるためのメニュー。Dock に出すときは画面上のメニューバーにもこれが出る
    func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Kotolumi")
        appMenu.addItem(withTitle: L("Kotolumi について"), action: #selector(showAbout), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("アップデートを確認…"), action: #selector(checkForUpdates), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: L("設定…"), action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("Kotolumi を隠す"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: L("ほかを隠す"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: L("すべてを表示"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("Kotolumi を終了"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: L("編集"))
        edit.addItem(withTitle: L("取り消す"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L("やり直す"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: L("カット"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("コピー"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("ペースト"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("すべてを選択"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: L("ウインドウ"))
        windowMenu.addItem(withTitle: L("しまう"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: L("閉じる"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: L("すべてを手前に移動"), action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
        // 開いている窓の一覧を AppKit が足す
        NSApp.windowsMenu = windowMenu
    }
}
