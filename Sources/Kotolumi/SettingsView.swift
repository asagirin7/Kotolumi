import AppKit
import SwiftUI
import TranslateCore

/// 設定。メインの窓の中に重ねて開く(SettingsOverlay)。
struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var model: AppModel
    /// 見本の描画用: スクロールせず全部を描く
    var scrolls = true
    /// 見本の描画用: 幅を狭くして切れないかを見る
    var width: CGFloat = 660

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("設定")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.subtext)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Theme.chip))
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .tip(L("閉じる"), shortcut: "esc")
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 8)

            if scrolls {
                ScrollViewReader { proxy in
                    ScrollView { content }
                        .scrollIndicators(.automatic)
                        .scrollBounceBehavior(.basedOnSize)
                        .onAppear {
                            // 「モデルを選ぶ…」から開いたら、モデルの所を上に出す
                            guard model.settingsFocus == .models else { return }
                            model.settingsFocus = nil
                            DispatchQueue.main.async { proxy.scrollTo(Self.modelsAnchor, anchor: .top) }
                        }
                }
            } else {
                content
            }
        }
        .frame(width: width)
        // 開くたびに CLI からモデルの一覧を取り直す(裏で。閉じたら新しいモデルの印を消す)
        .onAppear {
            guard scrolls else { return }
            model.refreshModels()
            // 後ろの入力欄に文字が入らないよう、フォーカスを外す
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
        .onDisappear { if scrolls { model.markModelsSeen() } }
        // 窓の上下に 40pt ずつ余白を残して、残りの高さを全部使う(窓の大きさを追いかける)
        .frame(height: scrolls ? max(360, model.windowHeight - 80) : nil)
        .background(Theme.window)
    }

    static let modelsAnchor = "settings.models"

    private func close() {
        model.closeSettings()
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(L("ショートカット"))
            SettingsCard {
                SettingsRow(title: L("クイック翻訳"), detail: L("どのアプリでも、選んだ文字をすぐに訳します。ショートカットか ⌘C 連打を選べます")) {
                    // 右の部品は右寄せのまま縦に重ねる(上にプルダウン、下にキー)。右が細くなり、左の説明が狭く折れない
                    VStack(alignment: .trailing, spacing: 8) {
                        PillMenu(label: settings.quickTrigger.title, items: QuickTrigger.allCases.map { t in
                            .item(t.title, id: t.rawValue, checked: t == settings.quickTrigger) {
                                settings.quickTrigger = t
                                model.registerHotKeys()
                            }
                        }, previewKey: "quickTrigger")
                        if settings.quickTrigger.usesShortcut {
                            ShortcutRecorder(combo: Binding(get: { settings.hotKey }, set: { settings.hotKey = $0 ?? .default }),
                                             defaultCombo: .default, clearable: false)
                        }
                    }
                }
                if !model.hotKeyRegistered {
                    Warning(L("このショートカットはほかのアプリが使っていて登録できませんでした。別のキーにしてください。"))
                }
                RowDivider()
                SettingsRow(title: L("アプリを開く"), detail: L("翻訳の窓を開く / 閉じる")) {
                    ShortcutRecorder(combo: $settings.openHotKey, defaultCombo: nil, clearable: true)
                }
                if !model.openHotKeyRegistered {
                    Warning(L("このショートカットはほかのアプリが使っていて登録できませんでした。"))
                }
                RowDivider()
                SettingsRow(title: L("画像を切り抜いて翻訳"), detail: L("どのアプリでも、押すとすぐ範囲選びになり、切り抜いた画像の文字を訳します")) {
                    ShortcutRecorder(combo: $settings.imageHotKey, defaultCombo: .imageDefault, clearable: true)
                }
                if !model.imageHotKeyRegistered {
                    Warning(L("このショートカットはほかのアプリが使っていて登録できませんでした。"))
                }
                RowDivider()
                SettingsRow(title: L("送るキー"), detail: settings.sendKey == .commandReturn
                            ? L("「別のテキストを翻訳」と「追加で質問する」で、⌘↩ で送ります\n↩ と ⇧↩ は改行")
                            : L("「別のテキストを翻訳」と「追加で質問する」で、↩ で送ります\n⌘↩ と ⇧↩ は改行")) {
                    PillMenu(label: sendKeyTitle(settings.sendKey), items: SendKeyStyle.allCases.map { k in
                        .item(sendKeyTitle(k), id: k.rawValue, checked: k == settings.sendKey) { settings.sendKey = k }
                    }, previewKey: "sendKey")
                }
            }

            SectionTitle(L("翻訳"))
            SettingsCard {
                SettingsRow(title: L("訳す先の言語"), detail: L("選んだ文字をこの言語に訳します")) {
                    PillMenu(label: settings.target.name, items: Language.all.map { lang in
                        .item(lang.name, id: lang.code, checked: lang.code == settings.targetCode) { settings.targetCode = lang.code }
                    }, previewKey: "settingsTarget")
                }
                RowDivider()
                SettingsRow(title: L("原文が同じ言語のとき"), detail: L("原文が訳す先と同じ言語なら、代わりにこの言語へ訳します")) {
                    PillMenu(label: settings.fallback.name, items: Language.all.map { lang in
                        .item(lang.name, id: lang.code, checked: lang.code == settings.fallbackCode) { settings.fallbackCode = lang.code }
                    })
                }
                RowDivider()
                SettingsRow(title: L("モデル"), detail: modelNote) {
                    PillMenu(label: settings.model.name, symbol: settings.model.symbol, items: model.pickerModels.map { choice in
                        .item(choice.name, id: choice.id, symbol: choice.symbol, checked: choice.id == settings.modelID) {
                            settings.modelID = choice.id
                            model.prepareLocalModelIfNeeded()
                        }
                    })
                }
                // 画像を読めないモデル(登録したローカルなど)があるときだけ出す
                if model.allModels.contains(where: { !$0.supportsImages }) {
                    RowDivider()
                    SettingsRow(title: L("画像を訳すモデル"), detail: L("選んだモデルが画像を読めないとき、画像はこのモデルで訳します")) {
                        PillMenu(label: settings.imageModelID.isEmpty ? L("自動(\(model.imageFallback.name))") : model.imageFallback.name,
                                 symbol: model.imageFallback.symbol,
                                 items: [PopupItem.item(L("自動(使えるもののうち左下の並びで上のもの)"), id: "auto", checked: settings.imageModelID.isEmpty) {
                                     settings.imageModelID = ""
                                 }, .divider("auto")] + model.pickerModels.filter { $0.supportsImages && model.isAvailable($0) }.map { choice in
                                     .item(choice.name, id: choice.id, symbol: choice.symbol, checked: choice.id == settings.imageModelID) {
                                         settings.imageModelID = choice.id
                                     }
                                 })
                    }
                }
                RowDivider()
                SettingsRow(title: L("画像の翻訳で最初に出す形"), detail: L("画像を訳したとき、まずこの形で訳して左端のタブに置きます。ほかのタブは押したときに訳します")) {
                    PillMenu(label: settings.imageDefaultMode.title(isImage: true), items: TranslationMode.imageOrder.map { m in
                        .item(m.title(isImage: true), id: m.rawValue, checked: m == settings.imageDefaultMode) { settings.imageDefaultMode = m }
                    }, previewKey: "settingsImageMode")
                }
            }

            SectionTitle(L("モデル"))
                .id(Self.modelsAnchor)
            ModelListCard()

            SectionTitle(L("一般"))
            SettingsCard {
                LoginItemRow()
                RowDivider()
                SettingsRow(title: L("外観"), detail: L("自動なら mac の設定に合わせます")) {
                    PillMenu(label: settings.appearance.title, items: AppearanceMode.allCases.map { m in
                        .item(m.title, id: m.rawValue, checked: m == settings.appearance) { settings.appearance = m }
                    }, previewKey: "appearance")
                }
                RowDivider()
                DisplayLanguageRow()
                RowDivider()
                SettingsRow(title: L("文字を読む許可"), detail: L("選んだ文字を読んだり、⌘C 連打を受けたりするのに使います")) {
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Circle().fill(model.accessibilityTrusted ? Color.green : Color.orange).frame(width: 8, height: 8)
                            Text(model.accessibilityTrusted ? L("許可済み") : L("まだです"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.subtext)
                        }
                        PillButton(title: model.accessibilityTrusted ? L("確かめる") : L("許可の手順を開く")) {
                            model.accessibilityTrusted = SelectionReader.isTrusted
                            if !model.accessibilityTrusted {
                                model.closeSettings()
                                model.requestSetup?(true)
                            }
                        }
                    }
                }
                RowDivider()
                SettingsRow(title: L("セットアップをやり直す"), detail: L("初めて開いたときの案内(許可・AI・言語・ショートカット・試す)をもう一度出します")) {
                    PillButton(title: String(localized: "setup.restart", defaultValue: "やり直す")) {
                        model.closeSettings()
                        model.requestSetup?(false)
                    }
                }
                RowDivider()
                SettingsRow(title: L("メニューバーに表示"), detail: L("オフなら窓はショートカットで出します\nアプリを開き直しても窓が出ます")) {
                    Toggle("", isOn: $settings.showInMenuBar)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .tint(Theme.accent)
                }
                RowDivider()
                SettingsRow(title: L("Dock に表示"), detail: L("オンなら、ふつうのアプリのように Dock にアイコンを出します\nアイコンを押すと窓が出ます")) {
                    Toggle("", isOn: $settings.showInDock)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .tint(Theme.accent)
                }
                RowDivider()
                HistoryRetentionRow()
                RowDivider()
                UpdateRow()
                RowDivider()
                SettingsRow(title: L("Kotolumi を終了"), detail: L("ショートカットも効かなくなります(⌘Q でも終了できます)")) {
                    PillButton(title: L("終了")) { NSApp.terminate(nil) }
                }
            }

            SectionTitle(L("詳しい設定"))
            SettingsCard {
                SettingsRow(title: L("claude の場所"), detail: L("空なら ~/.local/bin/claude などを探します"), fixed: false) {
                    PillTextField(text: $settings.claudePath, placeholder: L("自動で探す"))
                }
                RowDivider()
                SettingsRow(title: L("codex の場所"), detail: L("空なら /opt/homebrew/bin/codex などを探します"), fixed: false) {
                    PillTextField(text: $settings.codexPath, placeholder: L("自動で探す"))
                }
                RowDivider()
                SettingsRow(title: L("mlx_lm.server の場所"), detail: L("ローカルのモデルを動かすサーバー"), fixed: false) {
                    PillTextField(text: $settings.mlxServerPath, placeholder: MLXServer.defaultExecutable)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 26)
    }

    private func sendKeyTitle(_ k: SendKeyStyle) -> String {
        k == .commandReturn ? L("⌘↩ で送る") : L("↩ で送る")
    }

    private var modelNote: String {
        if let local = settings.model.local {
            if local.kind == .server { return L("登録したサーバー(\(local.url))で訳します") }
            return L("この Mac の中で動かします(外に送りません)。最初の 1 回は読み込みで数秒かかり、そのあとは常駐します")
        }
        if settings.model.provider == .codex {
            return L("ChatGPT のサブスクの codex で呼びます。訳は少しずつ出ます(最初の文字まで 2〜3 秒ほど)")
        }
        return L("claude -p で呼びます。Haiku がいちばん速く、Sonnet・Opus は訳がていねいな分だけ遅くなります")
    }
}

// MARK: - 部品

/// 画面の言語。Mac に合わせる(既定)か、5 つの言語から選ぶ。変えたら再起動のボタンを添える
private struct DisplayLanguageRow: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let choice = settings.displayLanguage
        let restart = settings.isLive ? DisplayLanguage.needsRestart(for: choice) : DisplayLanguagePreview.forceRestart
        SettingsRow(title: L("表示言語"),
                    detail: restart ? L("再起動すると切り替わります") : L("メニューやセットアップもこの言語になります")) {
            HStack(spacing: 10) {
                if restart {
                    PillButton(title: L("再起動する")) { DisplayLanguage.relaunch() }
                }
                PillMenu(label: choice.map(DisplayLanguage.nativeName) ?? L("Mac に合わせる"),
                         items: [.item(L("Mac に合わせる"), id: "auto", checked: choice == nil) { settings.displayLanguage = nil },
                                 .divider("langs")]
                            + DisplayLanguage.codes.map { code in
                                .item(DisplayLanguage.nativeName(code), id: code, checked: choice == code) { settings.displayLanguage = code }
                            },
                         previewKey: "displayLanguage")
            }
        }
    }
}

enum DisplayLanguagePreview {
    /// 見本用: 再起動のボタンを出した形で描く
    nonisolated(unsafe) static var forceRestart = false
}

/// CLI から取れたモデルを種類ごとに並べ、左下の選択肢に出すものをチェックで選ぶ
/// 押している間も見た目を変えないボタン(開け閉めの見出しなど、押した手応えは中身の動きで足りるもの)
struct StillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

struct ModelListCard: View {
    @EnvironmentObject var model: AppModel
    /// チェックの中身は設定の側にあるので、こちらも見て描き直す
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let enabled = Set(model.enabledModelIDs)
        let fresh = Set(model.newModelIDs)
        SettingsCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("チェックしたモデルが左下のモデルの選択肢に出ます。一覧は CLI から取り、設定を開くたびに取り直します")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    if model.refreshingModels {
                        ProgressView().controlSize(.small)
                    }
                }
                .padding(.vertical, 14)
                ForEach(groups, id: \.provider) { g in
                    RowDivider()
                    let open = expanded.contains(g.provider)
                    let shownCount = g.models.filter { enabled.contains($0.id) }.count
                    let freshCount = g.models.filter { fresh.contains($0.id) }.count
                    VStack(alignment: .leading, spacing: 0) {
                        // 見出しの行。押すと広がる・たたむ(はじめはたたんでおく)
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) {
                                if open { expanded.remove(g.provider) } else { expanded.insert(g.provider) }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(Theme.subtext)
                                    .rotationEffect(.degrees(open ? 90 : 0))
                                    .frame(width: 12)
                                Image(systemName: g.models.first?.symbol ?? "cpu").font(.system(size: 12, weight: .bold))
                                Text(g.title).font(.system(size: 14, weight: .bold))
                                Text(g.models.isEmpty ? L("未登録") : L("\(shownCount) / \(g.models.count) 個を表示中"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.subtext)
                                if freshCount > 0 {
                                    NewBadge(text: freshCount == 1 ? L("新しい") : L("新しい \(freshCount)"))
                                }
                                Spacer()
                                FadeText(sourceNote(g.provider), font: .system(size: 11.5))
                                    .foregroundStyle(sourceError(g.provider) == nil ? Theme.faint : Theme.danger)
                                    .tip(sourceError(g.provider))
                            }
                            .foregroundStyle(Theme.text)
                            .contentShape(Rectangle())
                        }
                        // .plain は押している間だけ見出し全体が薄くなり、離すと戻る(これがチラつきに見える)。押しても見た目は変えない
                        .buttonStyle(StillButtonStyle())
                        .pointerStyle(.link)
                        // 開く中身は自分の枠で切る(見出しの後ろを通って出てこないよう、見出しの下の線から下へ出す)
                        VStack(alignment: .leading, spacing: 0) {
                        if open {
                            VStack(alignment: .leading, spacing: 8) {
                                if g.provider == .local, g.models.isEmpty {
                                    Text("mlx_lm.server で動かすモデルか、手元で動いている OpenAI 互換のサーバーを登録すると、ここと左下の選択肢に出ます")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(Theme.subtext)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                ForEach(g.models) { m in
                                  HStack(spacing: 8) {
                                    Toggle(isOn: Binding(get: { enabled.contains(m.id) }, set: { model.setModel(m.id, enabled: $0) })) {
                                        HStack(spacing: 8) {
                                            Text(m.shortName).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.text)
                                            if let r = m.resolved, r != m.id {
                                                Text(r).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.faint)
                                            } else if let local = m.local {
                                                FadeText(local.detail, font: .system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.faint)
                                            } else if m.provider != .local {
                                                Text(m.cliModel).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.faint)
                                            }
                                            if !m.supportsImages {
                                                Text("文字だけ").font(.system(size: 11)).foregroundStyle(Theme.faint)
                                            }
                                            if fresh.contains(m.id) {
                                                NewBadge(text: L("新しい"))
                                            }
                                        }
                                    }
                                    .toggleStyle(.checkbox)
                                    if let local = m.local {
                                        Spacer(minLength: 8)
                                        Button { model.removeLocalModel(local.id) } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundStyle(Theme.faint)
                                                .frame(width: 26, height: 26)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .pointerStyle(.link)
                                        .tip(L("この登録を消す"))
                                    }
                                  }
                                }
                                if g.provider == .local {
                                    LocalModelForm(draft: $draft)
                                }
                            }
                            .padding(.leading, 20)
                            .padding(.top, 12)
                            // 中身は動かさず、囲みの高さが伸びるのに合わせて上から見えてくる(滑らせると下の行が見出しの下を流れてチラつく)
                            .transition(.opacity.animation(.easeOut(duration: 0.18)))
                        }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .clipped()
                    }
                    .padding(.vertical, 14)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Self.previewToggle)) { note in
            guard let p = note.object as? ModelChoice.Provider else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                if expanded.contains(p) { expanded.remove(p) } else { expanded.insert(p) }
            }
        }
    }

    /// 開発用: 画面に出さない窓で、開く動きのコマを撮るときに種類を開け閉めする
    static let previewToggle = Notification.Name("kotolumi.preview.toggleGroup")

    /// 広げている種類(はじめは全部たたむ。見本では開いた形も描く)
    @State private var expanded: Set<ModelChoice.Provider> = ModelListCard.initialExpanded
    nonisolated(unsafe) static var initialExpanded: Set<ModelChoice.Provider> = []
    /// 書きかけのローカルモデルの登録(nil なら閉じている。見本では開いた形も描く)
    @State private var draft: LocalModel? = ModelListCard.initialDraft
    nonisolated(unsafe) static var initialDraft: LocalModel?

    private struct Group { let provider: ModelChoice.Provider; let title: String; let models: [ModelChoice] }

    private var groups: [Group] {
        let all = model.allModels
        return [
            Group(provider: .claude, title: "Claude", models: all.filter { $0.provider == .claude }),
            Group(provider: .codex, title: "Codex", models: all.filter { $0.provider == .codex }),
            Group(provider: .local, title: L("ローカル"), models: all.filter { $0.provider == .local }),
        ].filter { !$0.models.isEmpty || $0.provider == .local }
    }

    private func source(_ p: ModelChoice.Provider) -> ModelCatalogSnapshot.Source? {
        switch p {
        case .claude: return model.catalog.claude
        case .codex: return model.catalog.codex
        case .local: return nil
        }
    }

    private func sourceError(_ p: ModelChoice.Provider) -> String? { source(p)?.error }

    private func sourceNote(_ p: ModelChoice.Provider) -> String {
        guard let src = source(p) else { return L("自分で登録したもの") }
        if src.error != nil { return src.fetchedAt == nil ? L("CLI から取れませんでした(手で書いた一覧)") : L("取り直せませんでした(前回の一覧)") }
        guard let at = src.fetchedAt else { return L("まだ取っていません") }
        let f = DateFormatter()
        f.dateFormat = "M/d H:mm"
        return L("\(p == .claude ? "claude" : "codex") CLI から \(f.string(from: at))")
    }
}

/// ログイン時に起動(SMAppService.mainApp)。状態はシステムから読み、システム設定で外されても追いかける。
/// 試しでは register() を呼ばない(本人の mac に「バックグラウンドで実行できます」の通知が出るため)
private struct LoginItemRow: View {
    @State private var status = LoginItem.status
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            SettingsRow(title: L("ログイン時に起動"), detail: L("Mac にログインしたら裏で起動して、ショートカットを待ちます(窓は出しません)")) {
                Toggle("", isOn: Binding(get: { status == .enabled || status == .requiresApproval }, set: { on in
                    error = LoginItem.set(on)
                    status = LoginItem.status
                }))
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(Theme.accent)
            }
            if status == .requiresApproval {
                HStack(spacing: 10) {
                    Label("システム設定の「ログイン項目」で Kotolumi を許可してください", systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.subtext)
                    Spacer()
                    PillButton(title: L("システム設定を開く")) { LoginItem.openSystemSettings() }
                }
                .padding(.bottom, 14)
            }
            if let error {
                Warning(error)
            }
        }
        .onAppear { status = LoginItem.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = LoginItem.status
        }
    }
}

/// ローカルモデルの登録の欄。閉じているときは「ローカルモデルを追加」のボタンだけ
private struct LocalModelForm: View {
    @EnvironmentObject var model: AppModel
    @Binding var draft: LocalModel?
    @State private var tried = false

    var body: some View {
        if let d = draft {
            form(d)
                .transition(.opacity.animation(.easeOut(duration: 0.2)))
        } else {
            Button {
                tried = false
                withAnimation(.easeOut(duration: 0.2)) { draft = LocalModel(name: "", kind: .mlx, model: "") }
            } label: {
                PillLabel(text: L("ローカルモデルを追加"), symbol: "plus")
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .padding(.top, 6)
        }
    }

    private func bind<T>(_ kp: WritableKeyPath<LocalModel, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { draft?[keyPath: kp] ?? fallback }, set: { draft?[keyPath: kp] = $0 })
    }

    private func form(_ d: LocalModel) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("ローカルモデルを追加")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.text)
            Picker("", selection: bind(\.kind, .mlx)) {
                Text("mlx_lm.server で動かす").tag(LocalModel.Kind.mlx)
                Text("動いているサーバーにつなぐ").tag(LocalModel.Kind.server)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            field(L("表示名")) { PillTextField(text: bind(\.name, ""), placeholder: L("選択肢に出る名前")) }
            if d.kind == .mlx {
                field(L("モデル"), note: L("mlx_lm.server に渡すリポジトリ名かフォルダのパス。初めてのものは最初の訳でダウンロードします")) {
                    PillTextField(text: bind(\.model, ""), placeholder: "org/model-name")
                }
            } else {
                field("URL", note: L("OpenAI 互換の API(/v1/chat/completions)を持つサーバー")) {
                    PillTextField(text: bind(\.url, ""), placeholder: "http://127.0.0.1:1234/v1")
                }
                field(L("モデル名"), note: L("空なら、サーバーの一覧の最初のモデルを使います")) {
                    PillTextField(text: bind(\.model, ""), placeholder: L("空なら自動"))
                }
            }
            Toggle(isOn: bind(\.images, false)) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("画像を読める").font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.text)
                    Text("オフなら、画像は「画像を訳すモデル」(いまは \(model.imageFallback.name))で訳します").font(.system(size: 12)).foregroundStyle(Theme.subtext)
                }
            }
            .toggleStyle(.checkbox)
            if tried, let problem = d.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.danger)
            }
            HStack(spacing: 10) {
                Spacer()
                PillButton(title: L("やめる")) { withAnimation(.easeOut(duration: 0.2)) { draft = nil } }
                Button(action: add) {
                    Text("追加")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .frame(height: 38)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent))
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.window.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
        .padding(.top, 6)
    }

    private func field<F: View>(_ title: String, note: String? = nil, @ViewBuilder _ content: () -> F) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.subtext)
                .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                content()
                if let note {
                    Text(note)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func add() {
        tried = true
        guard var d = draft, d.problem == nil else { return }
        d.name = d.name.trimmingCharacters(in: .whitespacesAndNewlines)
        d.model = d.model.trimmingCharacters(in: .whitespacesAndNewlines)
        d.url = d.url.trimmingCharacters(in: .whitespacesAndNewlines)
        model.addLocalModel(d)
        withAnimation(.easeOut(duration: 0.2)) { draft = nil }
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(Theme.subtext)
            .padding(.leading, 6)
            .padding(.top, 14)
    }
}

/// 履歴を残す期間と、すべて消すボタン。短くしたらその場で古い履歴を消す(ピン留めは残す)
private struct HistoryRetentionRow: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @State private var removedNote: String?
    @State private var confirmClear = false
    @State private var noteTask: Task<Void, Never>?

    var body: some View {
        let unpinned = model.entries.filter { !$0.pinned }.count
        SettingsRow(title: L("履歴を残す期間"), detail: detail(unpinned: unpinned)) {
            HStack(spacing: 8) {
                PillMenu(label: settings.historyRetention.title, items: HistoryRetention.allCases.map { r in
                    let n = HistoryStore.removalCount(model.entries, retention: r)
                    let title = r == .session ? L("残さない(窓を閉じたら消す)") : r.title
                    return .item(n > 0 ? L("\(title) — いまの \(n) 件が消えます") : title, id: r.rawValue, checked: r == settings.historyRetention) {
                        settings.historyRetention = r
                        let removed = model.applyRetention()
                        show(removed > 0 ? L("古い履歴を \(removed) 件消しました") : nil)
                    }
                }, previewKey: "retention")
                PillButton(title: confirmClear ? L("もう一度押すと消えます") : L("履歴をすべて消す"), destructive: true) {
                    if confirmClear {
                        let n = unpinned
                        model.clearHistory()
                        confirmClear = false
                        show(L("\(n) 件消しました"))
                    } else {
                        withAnimation(.easeOut(duration: 0.15)) { confirmClear = true }
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                            withAnimation(.easeOut(duration: 0.15)) { confirmClear = false }
                        }
                    }
                }
                .disabled(unpinned == 0)
            }
        }
    }

    private func detail(unpinned: Int) -> String {
        if let removedNote { return removedNote }
        let pinned = model.entries.count - unpinned
        let count = L("いま \(unpinned) 件") + (pinned > 0 ? L("・ピン留め \(pinned) 件") : "")
        let rule = settings.historyRetention == .session
            ? L("窓を閉じたら消します。ファイルには書きません")
            : L("短くすると、それより古い履歴はその場で消えます")
        return L("\(count)。ピン留めはどの期間でも消えません。\(rule)")
    }

    private func show(_ note: String?) {
        noteTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { removedNote = note }
        guard note != nil else { return }
        noteTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { removedNote = nil }
        }
    }
}

private struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 20)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.sidebar))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
    }
}

private struct SettingsRow<Accessory: View>: View {
    let title: String
    let detail: String?
    /// 右のものを中身の幅で固める(ボタン・キー)。入力欄は false で、残りの幅に合わせる
    var fixed = true
    @ViewBuilder var accessory: Accessory

    var body: some View { row }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.text)
            if let detail {
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.subtext)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var row: some View {
        HStack(alignment: .center, spacing: 20) {
            labels
            // 右のボタンは中身の幅のまま(狭くなったら左の説明が折り返す。ボタンの文字は切らない)
            if fixed {
                accessory.fixedSize()
            } else {
                accessory
            }
        }
        .padding(.vertical, 16)
    }
}

private struct RowDivider: View {
    var body: some View {
        Rectangle().fill(Theme.stroke).frame(height: 1)
    }
}

private struct Warning: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.system(size: 12))
            .foregroundStyle(Theme.danger)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 12)
    }
}

/// 角丸のボタンの見た目
private struct PillLabel: View {
    let text: String
    var symbol: String?
    var chevron = false
    var dim = false
    var destructive = false

    var body: some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
            FadeText(text, font: .system(size: 14, weight: .medium))
            if chevron {
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.subtext)
            }
        }
        .foregroundStyle(destructive ? Theme.danger : (dim ? Theme.faint : Theme.text))
        .padding(.horizontal, 16)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.controlStroke, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// 設定のプルダウン(アプリ独自の一覧を出す)
struct PillMenu: View {
    let label: String
    var symbol: String?
    let items: [PopupItem]
    var previewKey: String?

    var body: some View {
        Dropdown(items: { items }, label: {
            PillLabel(text: label, symbol: symbol, chevron: true)
        }, previewKey: previewKey)
        .fixedSize()
    }
}

private struct PillButton: View {
    let title: String
    var destructive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { PillLabel(text: title, destructive: destructive) }
            .buttonStyle(.plain)
                .pointerStyle(.link)
    }
}

private struct PillTextField: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Theme.faint))
            .textFieldStyle(.plain)
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 14)
            .frame(minWidth: 150, idealWidth: 280, maxWidth: 280)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.stroke.opacity(1.2), lineWidth: 1))
    }
}

/// 押してからキーを押すと、そのキーをショートカットにする。esc でやめる、⌫ で外す(clearable のとき)
struct ShortcutRecorder: View {
    @Binding var combo: HotKeyCombo?
    let defaultCombo: HotKeyCombo?
    let clearable: Bool
    @EnvironmentObject var model: AppModel
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button {
                recording ? stop() : start()
            } label: {
                Group {
                    if !recording, let combo {
                        KeyCaps(combo: combo)
                    } else {
                        PillLabel(text: recording ? L("キーを押す") : L("未設定"), dim: !recording)
                    }
                }
                    .overlay {
                        if recording {
                            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent, lineWidth: 1.5)
                        }
                    }
            }
            .buttonStyle(.plain)
                .pointerStyle(.link)
            .tip(clearable ? L("押してからキーを押す。⌫ で外す") : L("押してからキーを押す"))
            if clearable, combo != nil, !recording {
                Button {
                    combo = nil
                    model.registerHotKeys()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.faint)
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .tip(L("外す"))
            } else if let d = defaultCombo, combo != d, !recording {
                Button {
                    combo = d
                    model.registerHotKeys()
                } label: {
                    Image(systemName: "arrow.uturn.backward.circle.fill").foregroundStyle(Theme.faint)
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .tip(L("元に戻す"))
            }
        }
        .onDisappear { stop() }
        // 外のクリック・esc で記録をやめる(設定の側が recordingShortcut を下ろす)
        .onChange(of: model.recordingShortcut) { _, on in if !on, recording { stop() } }
    }

    private func start() {
        recording = true
        model.recordingShortcut = true
        HotKeyCenter.shared.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch Int(event.keyCode) {
            case 53: // esc
                stop()
            case 51 where clearable: // ⌫
                combo = nil
                stop()
            default:
                if let c = HotKeyCombo.from(event: event) {
                    combo = c
                    stop()
                } else {
                    NSSound.beep()
                }
            }
            return nil
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        if recording {
            recording = false
        }
        if model.recordingShortcut { model.recordingShortcut = false }
        model.registerHotKeys()
    }
}

/// ショートカットをキーごとの小さなキーキャップで見せる(⌃ ⌥ T)。角丸のボタンの中に並べる
struct KeyCaps: View {
    let combo: HotKeyCombo

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(combo.symbolKeys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .frame(minWidth: 24)
                    .padding(.horizontal, key.count > 1 ? 6 : 0)
                    .frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.chip))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.stroke.opacity(1.4), lineWidth: 1))
            }
        }
        .fixedSize()
        .padding(.horizontal, 7)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.stroke.opacity(1.2), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityLabel(combo.display)
    }
}

extension HotKeyCombo {
    /// キーキャップに分けた記号(mac の並び ⌃ ⌥ ⇧ ⌘ の順 + キー)
    var symbolKeys: [String] {
        var keys: [String] = []
        if carbonModifiers & UInt32(1 << 12) != 0 { keys.append("⌃") }   // controlKey
        if carbonModifiers & UInt32(1 << 11) != 0 { keys.append("⌥") }   // optionKey
        if carbonModifiers & UInt32(1 << 9) != 0 { keys.append("⇧") }    // shiftKey
        if carbonModifiers & UInt32(1 << 8) != 0 { keys.append("⌘") }    // cmdKey
        keys.append(keyLabel)
        return keys
    }

    /// 参考の画面と同じく、修飾キーを control ⌘ ⇧ ⌥ の順に書く
    var spokenDisplay: String {
        var parts: [String] = []
        if carbonModifiers & UInt32(1 << 12) != 0 { parts.append("control") }   // controlKey
        if carbonModifiers & UInt32(1 << 8) != 0 { parts.append("⌘") }          // cmdKey
        if carbonModifiers & UInt32(1 << 9) != 0 { parts.append("⇧") }          // shiftKey
        if carbonModifiers & UInt32(1 << 11) != 0 { parts.append("⌥") }         // optionKey
        parts.append(keyLabel)
        return parts.joined(separator: " ")
    }
}

/// 「新しい」の札
struct NewBadge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(height: 17)
            .background(Capsule().fill(Theme.accent))
    }
}

/// 設定の「アップデート」の行: 版の表示・自動で確かめる・いま確かめる
struct UpdateRow: View {
    @ObservedObject private var updater = AppUpdater.shared

    var body: some View {
        SettingsRow(title: L("アップデート"), detail: L("いまの版 \(AppUpdater.versionText)")) {
            HStack(spacing: 10) {
                Toggle("自動で確認", isOn: $updater.automaticallyChecks)
                    .toggleStyle(.checkbox)
                    .disabled(!updater.isRunning)
                PillButton(title: L("今すぐ確認")) { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
        }
    }
}
