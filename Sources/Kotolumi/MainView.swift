import AppKit
import SwiftUI
import TranslateCore

/// 色はライトとダークで切り替わる(macOS の外観か、設定の「外観」に合わせる)
enum Theme {
    /// 地の色を紫に寄せる(アイコンの紫となじませる)。false にすると灰色の地に紫の差し色だけになる
    nonisolated(unsafe) static var tinted = true
    /// 角丸の大きさ(カード・入力欄)
    static let cardRadius: CGFloat = 16

    static let window = tone(light: (0.957, 0.957, 0.965), dark: (0.118, 0.122, 0.137),
                             tintedLight: (0.9647, 0.9569, 0.9804), tintedDark: (0.106, 0.090, 0.122))
    static let sidebar = tone(light: (0.925, 0.925, 0.937), dark: (0.090, 0.094, 0.106),
                              tintedLight: (0.9333, 0.9176, 0.9647), tintedDark: (0.078, 0.063, 0.094))
    static let card = tone(light: (1, 1, 1), dark: (0.149, 0.153, 0.173),
                           tintedLight: (1, 1, 1), tintedDark: (0.145, 0.125, 0.169))
    static let cardRaised = tone(light: (0.871, 0.875, 0.894), dark: (0.180, 0.184, 0.207),
                                 tintedLight: (0.8745, 0.8392, 0.9490), tintedDark: (0.180, 0.157, 0.208))
    /// 履歴・プルダウン・設定の行。地の色を透かしつつ、選択はホバーより濃くする。
    static func rowFill(selected: Bool, hover: Bool, sidebar: Bool = false) -> Color {
        guard selected || hover else { return .clear }
        let strength: CGFloat = selected ? (hover ? 0.25 : 0.17) : 0.075
        let light = rgb(0.4392, 0.2314, 0.7804).withAlphaComponent(strength)
        // ダークの履歴は既存のカード・選択色を保つ。
        let dark: NSColor
        if sidebar {
            dark = selected ? (hover ? rgb(0.231, 0.196, 0.278) : NSColor(cardRaised)) : NSColor(card)
        } else {
            dark = rgb(0.725, 0.561, 1).withAlphaComponent(strength)
        }
        return dyn(light: light, dark: dark)
    }

    static let chip = tone(light: (0.910, 0.912, 0.925), dark: (0.200, 0.204, 0.231),
                           tintedLight: (0.8196, 0.7490, 0.9647), tintedDark: (0.204, 0.180, 0.235))
    /// 押せるボタン・プルダウンの地(細い縁と弱い影で浮かせる)。ライトの値は chip と同じ
    static let control = tone(light: (0.910, 0.912, 0.925), dark: (0.231, 0.235, 0.262),
                              tintedLight: (0.8196, 0.7490, 0.9647), tintedDark: (0.235, 0.208, 0.275))
    static let controlStroke = dyn(light: NSColor.black.withAlphaComponent(0.13), dark: NSColor.white.withAlphaComponent(0.11))
    /// プルダウンの一覧の面
    static let popup = tone(light: (1, 1, 1), dark: (0.180, 0.184, 0.207),
                            tintedLight: (1, 1, 1), tintedDark: (0.196, 0.173, 0.231))
    /// 入力欄の面(背景より一段明るい)
    static let input = tone(light: (1, 1, 1), dark: (0.176, 0.180, 0.204),
                            tintedLight: (1, 1, 1), tintedDark: (0.169, 0.149, 0.196))
    static let stroke = dyn(light: rgb(0.3137, 0.1961, 0.4588).withAlphaComponent(0.15), dark: NSColor.white.withAlphaComponent(0.08))
    static let text = dyn(light: rgb(0.2510, 0.2118, 0.3137), dark: NSColor.white.withAlphaComponent(0.92))
    static let subtext = dyn(light: rgb(0.3882, 0.3451, 0.4510), dark: NSColor.white.withAlphaComponent(0.55))
    static let faint = dyn(light: rgb(0.5137, 0.4706, 0.5686), dark: NSColor.white.withAlphaComponent(0.32))
    /// マウスを乗せたときの薄い面
    static let hover = dyn(light: rgb(0.3137, 0.1961, 0.4588).withAlphaComponent(0.07), dark: NSColor.white.withAlphaComponent(0.08))
    static let codeBackground = dyn(light: rgb(0.3137, 0.1961, 0.4588).withAlphaComponent(0.06), dark: NSColor.black.withAlphaComponent(0.25))
    static let shadow = dyn(light: rgb(0.2235, 0.1412, 0.3373).withAlphaComponent(0.10), dark: NSColor.black.withAlphaComponent(0.35))
    /// 差し色はアイコンの紫
    static let accent = dyn(light: rgb(0.4392, 0.2314, 0.7804), dark: rgb(0.725, 0.561, 1.0))
    static let success = dyn(light: rgb(0.13, 0.62, 0.30), dark: rgb(0.25, 0.82, 0.45))
    static let danger = dyn(light: rgb(0.85, 0.20, 0.18), dark: rgb(1.0, 0.45, 0.42))
    /// 吹き出しの面(本文の色を反転させて目立たせる)
    static let bubble = dyn(light: rgb(0.2706, 0.2118, 0.3725), dark: rgb(0.925, 0.906, 0.976))
    static let bubbleText = dyn(light: NSColor.white, dark: rgb(0.149, 0.110, 0.212))
    /// 自分の質問の吹き出し
    static let userBubble = tone(light: (0.886, 0.906, 0.941), dark: (0.247, 0.278, 0.325),
                                 tintedLight: (0.9216, 0.8902, 0.9882), tintedDark: (0.259, 0.220, 0.329))
    static let nsWindow = toneNS(light: (0.957, 0.957, 0.965), dark: (0.118, 0.122, 0.137),
                                 tintedLight: (0.9647, 0.9569, 0.9804), tintedDark: (0.106, 0.090, 0.122))

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }

    static func dynNS(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { ap in ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }

    static func dyn(light: NSColor, dark: NSColor) -> Color { Color(nsColor: dynNS(light: light, dark: dark)) }

    typealias RGB = (CGFloat, CGFloat, CGFloat)
    /// 地の色: tinted で紫寄りの色に替わる(描くときに読むので、見本では切り替えて描ける)
    static func toneNS(light: RGB, dark: RGB, tintedLight: RGB, tintedDark: RGB) -> NSColor {
        NSColor(name: nil) { ap in
            let isDark = ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = tinted ? (isDark ? tintedDark : tintedLight) : (isDark ? dark : light)
            return rgb(c.0, c.1, c.2)
        }
    }

    static func tone(light: RGB, dark: RGB, tintedLight: RGB, tintedDark: RGB) -> Color {
        Color(nsColor: toneNS(light: light, dark: dark, tintedLight: tintedLight, tintedDark: tintedDark))
    }
}

struct MainView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let openSettings = { model.openSettings() }
        HStack(spacing: 0) {
            SidebarView(openSettings: openSettings)
                .frame(width: 270)
            Rectangle().fill(Theme.stroke).frame(width: 1)
            DetailView()
        }
        // 設定を開いている間は後ろを押させない(外のクリックは閉じるだけ)
        .allowsHitTesting(!model.showingSettings && model.viewer == nil && !model.showingStarPrompt)
        .disabled(model.showingSettings || model.viewer != nil || model.showingStarPrompt)
        .background(Theme.window)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { model.windowHeight = g.size.height }
                .onChange(of: g.size.height) { _, h in model.windowHeight = h }
        })
        // ツールバーの下まで中身を広げる(信号機は左の列の上に重なる)
        .ignoresSafeArea()
        // 設定は窓の中の重ね表示(薄い幕+パネル)。標準の sheet は外のクリックを取れないため
        .overlay { SettingsOverlay() }
        // 画像の拡大表示も窓の中の重ね表示
        .overlay { ImageViewerOverlay() }
        // 累計 5 回訳した人への感謝と Star の案内(一生に 1 回)
        .overlay { StarPromptOverlay() }
        .floatLayer()
    }
}

/// 設定の重ね表示。幕をクリックしたら閉じる(プルダウンが開いていれば、浮かぶ層が先にそれだけ閉じる)
struct SettingsOverlay: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            if model.showingSettings {
                Color.black.opacity(0.22)
                    .contentShape(Rectangle())
                    .onTapGesture { model.closeSettings() }
                    .transition(.opacity)
                SettingsView()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
                    .compositingGroup()
                    .shadow(color: Color.black.opacity(0.22), radius: 24, y: 10)
                    .transition(.opacity.combined(with: .offset(y: 10)))
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - 左の列

struct SidebarView: View {
    /// 言語の選択を左下(歯車の右)、モデルの選択を上の端に置く(本人の案。false で前の並びに戻す)
    nonisolated(unsafe) static var languageAtBottom = true
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    var openSettings: () -> Void

    var body: some View {
        let swapped = Self.languageAtBottom
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if swapped {
                    // 左は信号機(約 80pt)の場所
                    ModelMenu()
                        .titlebarControl("model")
                        .layoutPriority(1)
                        .padding(.leading, 66)
                } else {
                    TargetMenu()
                        .titlebarControl("target")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 52)

            Color.clear.frame(height: 6)

            if model.entries.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("まだ履歴はありません").foregroundStyle(Theme.subtext)
                    Text("訳したものがここに並びます。").font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
                .padding(.horizontal, 22)
                .padding(.top, 6)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        // ピン留めを一番上に、残りは使った日ごとに見出しと細い線で区切る(日をまたいだら model.today で描き直す)
                        let sections = HistoryStore.sections(model.entries, now: model.today)
                        ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                            HistorySectionHeader(title: section.title, first: index == 0)
                        ForEach(section.entries) { entry in
                            HistoryRow(entry: entry, selected: entry.id == model.selectedID)
                                .contextMenu {
                                    Button(entry.pinned ? L("ピン留めを外す") : L("ピン留めする")) { model.togglePin(entry.id) }
                                    Divider()
                                    if !entry.isImage { Button("原文をコピー") { copy(entry.sourceText) } }
                                    if let t = entry.output(.literal) { Button("訳をコピー") { copy(t) } }
                                    Divider()
                                    Button("履歴から消す", role: .destructive) { model.delete(entry.id) }
                                        .disabled(entry.pinned)
                                }
                        }
                        }
                    }
                    .padding(.horizontal, 10)
                }
            }

            Rectangle().fill(Theme.stroke).frame(height: 1).padding(.horizontal, 14)
            // 歯車は左端、モデルのボタンは右端。モデル名が長ければ歯車に重ならないよう省略する
            HStack(spacing: 6) {
                IconButton(symbol: "gearshape", help: L("設定(⌘,)"), action: openSettings)
                // 新しい版があるときだけ歯車の右に出す(右の言語・モデルのボタンは Spacer の先なので動かない)
                UpdateButton()
                Spacer(minLength: 8)
                if swapped {
                    TargetMenu()
                } else {
                    ModelMenu()
                        .layoutPriority(1)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
        }
        .background(Theme.sidebar)
    }
}

/// 履歴のまとまりの見出し(「今日」「昨日」「12月15日(火)」「ピン留め」)と、その右に伸びる細い線
struct HistorySectionHeader: View {
    let title: String
    let first: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.faint)
                .fixedSize()
            Rectangle().fill(Theme.stroke).frame(height: 1)
        }
        .padding(.horizontal, 12)
        .padding(.top, first ? 2 : 14)
        .padding(.bottom, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

struct HistoryRow: View {
    @EnvironmentObject var model: AppModel
    let entry: HistoryEntry
    let selected: Bool
    @State private var hoverState = false
    /// 右端の操作ボタン(ピン・ゴミ箱)は、乗って 0.2 秒たってから出す(行の色はすぐ変える)
    @State private var actionsState = false

    private var hover: Bool { hoverState || model.previewHoverID == entry.id }
    private var actionsShown: Bool { actionsState || model.previewHoverID == entry.id }

    var body: some View {
        HStack(spacing: 4) {
            // 収まらない題は右端をフェード。ホバーで末尾まで滑らせる(ピン留め・画像の印も題と一緒に流す)
            FadeText(entry.title, font: .system(size: 14, weight: selected ? .semibold : .regular), active: hover) {
                // ピン留めの印は常に出す
                if entry.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .rotationEffect(.degrees(45))
                        .frame(width: 14)
                }
                if entry.isImage {
                    Image(systemName: "photo")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.subtext)
                        .frame(width: 16)
                }
            }
            .foregroundStyle(selected ? Theme.text : Theme.text.opacity(0.78))
            .frame(maxWidth: .infinity, alignment: .leading)
            if actionsShown {
                // 吹き出しは短い文だけ(括弧の補足は長くて窓の左で切れていた)
                RowIconButton(symbol: entry.pinned ? "pin.slash" : "pin",
                              help: entry.pinned ? L("ピン留めを外す") : L("ピン留めする")) {
                    model.togglePin(entry.id)
                }
                if !entry.pinned {
                    RowIconButton(symbol: "trash", help: L("履歴から消す")) {
                        withAnimation(.easeOut(duration: 0.18)) { model.delete(entry.id) }
                    }
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, actionsShown ? 6 : 12)
        .frame(height: 40)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.rowFill(selected: selected, hover: hover, sidebar: true))
        )
        .contentShape(Rectangle())
        .onTapGesture { model.select(entry.id) }
        .pointerStyle(.link)
        .onHover { hoverState = $0 }
        .delayedHover($actionsState)
    }
}

/// 履歴の行の右に出す小さなボタン
struct RowIconButton: View {
    let symbol: String
    /// 吹き出しの文(nil なら出さない)
    let help: String?
    /// 読み上げの名前(省けば help)
    var label: String? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(hover ? Theme.text : Theme.subtext)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? Theme.hover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { hover = $0 }
        .tip(help)
        .accessibilityLabel(label ?? help ?? "")
    }
}

struct TargetMenu: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Dropdown(items: {
            Language.all.map { lang in
                .item(lang.name, id: lang.code, checked: lang.code == settings.targetCode) { settings.targetCode = lang.code }
            }
        }, tip: L("訳す先の言語"), label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.left.arrow.right").font(.system(size: 11, weight: .bold))
                Text(settings.target.name).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.control))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.controlStroke, lineWidth: 1))
            .shadow(color: Theme.shadow, radius: 1.5, y: 0.5)
        }, previewKey: "target")
        .fixedSize()
    }
}

struct ModelMenu: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var model: AppModel
    static func textWidth(_ s: String) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width) + 1
    }


    var body: some View {
        Dropdown(items: {
            let fresh = model.newModelIDs
            return model.pickerModels.map { m in
                PopupItem.item(m.name, id: m.id, symbol: m.symbol, checked: m.id == settings.modelID) { settings.modelID = m.id }
            } + [
                .divider("models"),
                .item(fresh.isEmpty ? L("モデルを選ぶ…") : L("新しいモデルがあります(\(fresh.count))…"), id: "open-settings") { model.openSettings(focus: .models) },
            ]
        }, tip: L("翻訳に使うモデル"), label: {
            HStack(spacing: 6) {
                Image(systemName: settings.model.symbol).font(.system(size: 11, weight: .bold))
                // 名前は文字の幅まで。行に入りきらなければ右端をフェードする(歯車に重ならない)
                FadeText(settings.model.shortName, font: .system(size: 12, weight: .semibold))
                    .frame(maxWidth: Self.textWidth(settings.model.shortName), alignment: .leading)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.subtext)
                if !model.newModelIDs.isEmpty {
                    // 新しいモデルが出たら小さな点で知らせる(設定を開くと消える)
                    Circle().fill(Theme.accent).frame(width: 6, height: 6)
                }
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 14, style: .circular).fill(Theme.accent.opacity(0.22)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .circular).strokeBorder(Theme.accent.opacity(0.45), lineWidth: 1))
        }, previewKey: "model")
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: settings.modelID) { _, _ in model.prepareLocalModelIfNeeded() }
    }
}

// MARK: - 右側

struct DetailView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    static let inputTop: CGFloat = 18

    var body: some View {
        let compact = InputBar.isCompact(model)
        // 入力欄の下に空けておく場所(入力欄が 1 行・2 行のときの高さ。行が増えたぶんはカードの上に重なって伸びる)
        let slot = compact ? InputBar.compactHeight : InputBar.collapsedHeight
        ZStack(alignment: .top) {
            Theme.window.allowsHitTesting(false)
            // カードは入力欄の後ろまで続く(入力欄の後ろに箱を置かない。角丸の面だけがカードの上に乗る)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !model.accessibilityTrusted {
                        AccessibilityBanner()
                    }
                    if let notice = model.notice {
                        Label(notice, systemImage: "info.circle")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.subtext)
                    }
                    if let entry = model.selectedEntry {
                        SourceCard(entry: entry)
                        StatusLine(entry: entry)
                        // 訳の最初の文字が届くまではカードを出さない(上の行のアイコンの横で動く印を出す)
                        if entry.outputs.values.contains(where: { !$0.isEmpty }) {
                            ResultCard(entry: entry)
                                .transition(.opacity.combined(with: .offset(y: 6)))
                            // 訳し終えたら、続けて質問できる(どのタブでも同じやり取り)
                            if !model.isRunning(entry.id, model.firstTab(for: entry)) {
                                FollowUpThread(entry: entry)
                                    .padding(.top, 12)
                                    .transition(.opacity)
                            }
                        }
                    } else {
                        EmptyState()
                    }
                }
                .padding(.horizontal, 30)
                .padding(.top, Self.inputTop + slot + 14)
                .padding(.bottom, 30)
                .offset(y: -model.previewScrollY)
            }
            .scrollIndicators(.never)
            // 上へ流れたカードは、入力欄の上(信号機のあたり)で薄く消す
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.inputTop + 20)
                    Color.black
                }
            }
            .animation(.easeOut(duration: 0.2), value: compact)

            InputBar()
                .padding(.horizontal, 28)
                .padding(.top, Self.inputTop)
        }
        // 窓のどこに画像を落としても入力欄に添える
        .onDrop(of: [.fileURL, .image], isTargeted: $model.dropTargeted) { model.handleDrop($0) }
    }
}

struct AccessibilityBanner: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.raised.fill").foregroundStyle(Color.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text("選んだ文字を読むには、macOS の許可が要ります")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                Text("手順を図で案内します。上の欄に貼り付ければ、許可が無くても訳せます。")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("許可の手順を開く") { model.requestSetup?(true) }
                    Button("許可したので確かめる") { model.accessibilityTrusted = SelectionReader.isTrusted }
                }
                .controlSize(.small)
                .pointerStyle(.link)
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.orange.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.orange.opacity(0.35), lineWidth: 1))
    }
}

struct EmptyState: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "character.bubble")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Theme.accent)
            Text("文字を選んで \(settings.hotKey.display)")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text("どのアプリでも、文字を選んでショートカットを押すと、\(settings.target.name)に訳してここに出します。\n上の欄に書いたり貼り付けたりしても訳せます。")
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.subtext)
                .lineSpacing(4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 90)
    }
}

struct SourceCard: View {
    @EnvironmentObject var model: AppModel
    let entry: HistoryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text(entry.isImage ? L("画像") : (entry.sourceLanguage.map { Language.named($0).name } ?? L("自動")))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.subtext)
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.faint)
                Dropdown(items: {
                    Language.all.map { lang in
                        .item(lang.name, id: lang.code, checked: lang.code == entry.targetLanguage) { model.retranslate(entry.id, to: lang) }
                    }
                }, tip: L("訳す先を変えて訳し直す"), label: {
                    HStack(spacing: 6) {
                        Text(Language.named(entry.targetLanguage).name).font(.system(size: 13, weight: .semibold))
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.accent.opacity(0.8))
                    }
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.accent.opacity(0.13)))
                })
                .fixedSize()
                Spacer()
            }

            if entry.isImage {
                SourceImage(entry: entry)
                if !entry.sourceText.isEmpty {
                    // 画像に添えた補足
                    Label(entry.sourceText, systemImage: "text.bubble")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.subtext)
                        .lineLimit(3)
                        .textSelection(.enabled)
                }
            } else {
                HStack(alignment: .top, spacing: 10) {
                    SourceText(text: entry.sourceText)
                    ExpandButton(expanded: $model.sourceExpanded)
                }
            }

            CardActions {
                if entry.isImage {
                    CopyButton(help: L("画像をコピー"), text: { "" }, image: { model.imageURLs(entry) }, previewCopied: model.previewCopied)
                } else {
                    CopyButton(help: L("原文をコピー"), text: { entry.sourceText }, previewCopied: model.previewCopied)
                }
                HintIconButton(symbol: "arrow.clockwise", hint: L("訳し直す")) { model.retranslate(entry.id) }
            } trailing: {
                Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.faint)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
    }
}

struct StatusLine: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    let entry: HistoryEntry

    /// 画像は、選んでいるモデルが読めないとき Claude で読む。そのときはそう書く
    private var modelLabel: String {
        let used = ModelChoice.find(entry.model)
        if entry.isImage, used.id != settings.modelID, !settings.model.supportsImages {
            return L("\(used.name)(画像は \(settings.model.shortName) で読めないため)")
        }
        return entry.isImage ? L("\(used.name)・画像") : used.shortName
    }

    var body: some View {
        let st = model.state(entry.id, model.tab)
        HStack(spacing: 8) {
            let running = model.isRunning(entry.id, model.tab)
            // 訳している間は、印のまわりを虹色の光が回る(訳し終えたら何も動かさない)
            AppGlyph(size: 17)
                .foregroundStyle(Theme.accent)
                .frame(width: 30, height: 30)
                .overlay {
                    if running {
                        AIGlow(shape: RoundedRectangle(cornerRadius: 9, style: .continuous), lineWidth: 1.2)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.5), value: running)
            switch st?.phase {
            case .waiting?, .streaming?:
                Text(model.tab == .plain ? L("やさしく書き直しています…") : model.tab == .overlay ? L("画像の文字を訳しています…") : L("訳しています…"))
                    .foregroundStyle(Theme.subtext)
            case .failed(let message)?:
                Text("訳せませんでした").foregroundStyle(Theme.danger)
                Text(message).font(.system(size: 12)).foregroundStyle(Theme.subtext).lineLimit(2).textSelection(.enabled)
            case .done?, nil:
                Text(modelLabel).foregroundStyle(Theme.subtext)
                if let s = st?.elapsed {
                    Text("·").foregroundStyle(Theme.faint)
                    // 数字だけが静かに替わる(等幅の数字・動きなし)
                    Text(String(format: L("%.1f 秒"), s)).foregroundStyle(Theme.faint)
                        .monospacedDigit()
                        .contentTransition(.identity)
                }
            }
            Spacer()
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 6)
    }
}

/// カードの左下の操作(コピー → 訳し直す → その他 の順)。右にはそのカードの状態(日時など)を置ける。
/// 訳のカード・原文・追加の質問の答えはどれもこれを使う
struct CardActions<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 4) {
            leading
            Spacer(minLength: 12)
            trailing
        }
        .padding(.leading, -5)  // ボタンの当たりの余白のぶん、左の線を本文とそろえる
    }
}

extension CardActions where Trailing == EmptyView {
    init(@ViewBuilder leading: () -> Leading) {
        self.leading = leading()
        self.trailing = EmptyView()
    }
}

struct ResultCard: View {
    @EnvironmentObject var model: AppModel
    let entry: HistoryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            TabSwitcher(entry: entry)

            let text = entry.output(model.tab) ?? ""
            let phase = model.state(entry.id, model.tab)?.phase
            if model.tab == .overlay, !text.isEmpty {
                OverlayImages(entry: entry)
                    .transition(.opacity)
                CardActions {
                    CopyButton(help: L("訳した画像をコピー"), text: { "" }, image: { ImageOverlay.writeTemporaryPNGs(for: entry, urls: model.imageURLs(entry)) },
                               previewCopied: model.previewCopied)
                    HintIconButton(symbol: "arrow.clockwise", hint: L("訳し直す")) { model.retranslate(entry.id) }
                }
            } else if text.isEmpty {
                // 訳している間は中身を出さない(タブの横と上の行で動く印を出す)
                if case .failed(let m)? = phase {
                    Text(m).foregroundStyle(Theme.danger).font(.system(size: 14))
                }
            } else {
                RichText(text: text)
                    .transition(.opacity)
                // 同じ文を前の結果で出したとき用に、ここからも訳し直せる(いまのモデルで、この履歴を書き換える)
                CardActions {
                    CopyButton(help: L("訳をコピー"), text: { text }, previewCopied: model.previewCopied)
                    HintIconButton(symbol: "arrow.clockwise", hint: L("訳し直す")) { model.retranslate(entry.id) }
                }
            }
        }
        // 幅は窓で決める(タブの切り替え・中身の長さ・訳している途中で幅や左右の位置を変えない)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { Self.measuredFrame = $0 }
    }

    /// 開発用: 画面に出さない窓でカードの位置と大きさを測る
    nonisolated(unsafe) static var measuredFrame: CGRect = .zero
}

struct TabSwitcher: View {
    @EnvironmentObject var model: AppModel
    let entry: HistoryEntry
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 32) {
            ForEach(model.tabs(for: entry)) { mode in
                TabLabel(mode: mode, entry: entry, ns: ns)
            }
        }
        .padding(.leading, 2)
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { Self.measuredFrame = $0 }
    }

    /// 開発用: 画面に出さない窓でタブの並びの位置を測る
    nonisolated(unsafe) static var measuredFrame: CGRect = .zero
}

/// タブ 1 つ。訳している間は名前を囲む虹色の枠、訳し終えたら下線。
/// 選んでいるタブが訳し終えた瞬間だけ、枠の上の線が裂けて短く・まっすぐになり、そのまま紫の下線になる(約 0.55 秒)。
/// 訳し中にタブを切り替えたとき・もう訳し終えているタブでは変形させない。視差効果を減らすがオンならクロスフェードだけ
private struct TabLabel: View {
    @EnvironmentObject var model: AppModel
    let mode: TranslationMode
    let entry: HistoryEntry
    let ns: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 変形の進み(0 = 枠、1 = 下線)。次に訳し始めるまで 1 のまま置く(消えるときに枠へ戻って見えないように)
    @State private var morph: CGFloat = 0
    @State private var morphing = false
    /// 前の描き直しで訳していたか(訳し終えた瞬間の描き直しで枠を一度消さないため)
    @State private var lastRunning = false

    private struct RunKey: Equatable { let id: UUID; let running: Bool }

    var body: some View {
        let selected = model.tab == mode
        let running = model.isRunning(entry.id, mode)
        let preview = selected ? TabMorphPreview.progress : nil
        let showGlow = running || lastRunning || morphing || preview != nil
        let progress = preview ?? (morphing || !running ? morph : 0)
        Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.9)) { model.selectTab(mode) }
        } label: {
            VStack(spacing: TabMorph.gap) {
                // 幅は太字のときの幅で取っておく(選んで太くなっても、となりのタブを押し動かさない)
                Text(mode.title(isImage: entry.isImage))
                    .font(.system(size: 14.5, weight: .semibold))
                    .hidden()
                    .overlay {
                        Text(mode.title(isImage: entry.isImage))
                            .font(.system(size: 14.5, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Theme.text : Theme.subtext)
                            .fixedSize()
                    }
                    // 訳している間は、タブの名前を囲む枠に沿って虹色の光が回る(並びは動かさない)
                    .overlay {
                        if showGlow {
                            MorphGlow(progress: progress)
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeOut(duration: 0.5), value: showGlow)
                ZStack {
                    Capsule().fill(Color.clear).frame(height: TabMorph.underlineSlot)
                    if selected {
                        // 訳している間は光の枠が選んだしるしになるので、下線は隠す。変形の間は枠が下線の代わり
                        Capsule().fill(Theme.accent).frame(height: TabMorph.underlineHeight).padding(.horizontal, -TabMorph.underlineOutset).matchedGeometryEffect(id: "tab", in: ns)
                            .opacity(running || morphing || preview != nil ? 0 : 1)
                            .animation(morphing ? nil : .easeOut(duration: 0.5), value: running)
                    }
                }
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onAppear { lastRunning = running }
        .onChange(of: RunKey(id: entry.id, running: running)) { old, new in
            lastRunning = new.running
            if new.running {
                // 訳し始めたら枠の形に戻しておく
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { morph = 0; morphing = false }
                return
            }
            guard old.id == new.id, old.running, model.tab == mode, !reduceMotion else {
                morphing = false
                return
            }
            morph = 0
            morphing = true
            withAnimation(.timingCurve(0.4, 0, 0.25, 1, duration: TabMorph.duration)) {
                morph = 1
            } completion: {
                morphing = false
            }
        }
        .onChange(of: selected) { _, now in if !now { morphing = false } }
    }
}

/// 枠と下線の位置関係(文字の箱からの距離)
enum TabMorph {
    /// 枠は文字より左右 14pt・上下 7pt 広い
    static let frameOutset = CGSize(width: 14, height: 7)
    /// 下線は文字より左右 7pt 広く、文字の下 7pt から
    static let underlineOutset: CGFloat = 7
    static let gap: CGFloat = 7
    /// 下線の太さは枠の線と同じ(完成した線が枠より太く見えないように)。並びの高さは前のまま 2.5pt 取っておく
    static let underlineHeight: CGFloat = 1.5
    static let underlineSlot: CGFloat = 2.5
    static let lineWidth: CGFloat = 1.5
    static let duration: Double = 0.55
    /// 描く範囲を文字の箱からこれだけ広げる(枠・下線・にじみが範囲の中に収まるように。外にはみ出すとぼかしが四角く残る)
    static let canvas: CGFloat = 22
}

/// 見本の描画用: 選んでいるタブを、変形のこの進みで描く(0〜1)
enum TabMorphPreview {
    nonisolated(unsafe) static var progress: CGFloat?
}

/// 枠(角丸の輪)から下線への形。枠の上の線のまん中が裂け、裂け目が左右へ広がって線がどんどん短くなり、
/// 残った下の辺が平たくまっすぐになって、そのまま下線になる。線の太さは枠と下線で同じ(1.5pt)
struct GlowMorphShape: Shape {
    var progress: CGFloat
    /// にじみ用に太く描くときの倍率
    var widthScale: CGFloat = 1

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    static func smooth(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        let x = min(max((t - a) / (b - a), 0), 1)
        return x * x * (3 - 2 * x)
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: TabMorph.canvas, dy: TabMorph.canvas)
        let p = min(max(progress, 0), 1)
        func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
        let lw0 = TabMorph.lineWidth, lw1 = TabMorph.underlineHeight
        // 線の太さ(後半で太る)
        let flat = Self.smooth(p, 0.3, 1)
        let lw = lerp(lw0, lw1, flat)
        // 線の中心が通る輪: はじめは枠(strokeBorder なので内側に半分)、終わりは下線の中心の高さの平たい線
        let f = r.insetBy(dx: -TabMorph.frameOutset.width + lw0 / 2, dy: -TabMorph.frameOutset.height + lw0 / 2)
        let underlineMid = r.maxY + TabMorph.gap + TabMorph.underlineSlot / 2
        let uw = r.width + TabMorph.underlineOutset * 2 - lw1   // 丸い端の分を引いた線の長さ
        let ux = r.midX - uw / 2
        // 縦は後半で潰れて平たくなる(下の辺は下線の高さへ、上の辺も同じ高さへ下りる)
        let bottom = lerp(f.maxY, underlineMid, flat)
        let top = lerp(f.minY, underlineMid, flat)
        let left = lerp(f.minX, ux, flat)
        let right = lerp(f.maxX, ux + uw, flat)
        let h = max(0, bottom - top), w = max(0, right - left)
        let rad = min(h, w) / 2
        let cx = (left + right) / 2
        // 上のまん中から右回りに一周する輪
        var ring = Path()
        ring.move(to: CGPoint(x: cx, y: top))
        ring.addLine(to: CGPoint(x: right - rad, y: top))
        if rad > 0.01 {
            ring.addArc(center: CGPoint(x: right - rad, y: top + rad), radius: rad, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        }
        ring.addLine(to: CGPoint(x: right, y: bottom - rad))
        if rad > 0.01 {
            ring.addArc(center: CGPoint(x: right - rad, y: bottom - rad), radius: rad, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        }
        ring.addLine(to: CGPoint(x: left + rad, y: bottom))
        if rad > 0.01 {
            ring.addArc(center: CGPoint(x: left + rad, y: bottom - rad), radius: rad, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        }
        ring.addLine(to: CGPoint(x: left, y: top + rad))
        if rad > 0.01 {
            ring.addArc(center: CGPoint(x: left + rad, y: top + rad), radius: rad, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        }
        ring.closeSubpath()
        // 一周の長さ(直線 + 円弧)
        let perimeter = 2 * max(0, w - 2 * rad) + 2 * max(0, h - 2 * rad) + 2 * .pi * rad
        // 見えている長さ: 一周から下の辺の長さへ縮む。裂け目は上のまん中から左右へ同じだけ広がる
        let shrink = Self.smooth(p, 0, 0.85)
        let visible = lerp(perimeter, uw, shrink)
        let gap = perimeter > 0 ? min(1, max(0, 1 - visible / perimeter)) : 0
        let line = gap < 0.001 ? ring : ring.trimmedPath(from: gap / 2, to: 1 - gap / 2)
        return line.strokedPath(StrokeStyle(lineWidth: lw * widthScale, lineCap: gap < 0.001 ? .butt : .round, lineJoin: .round))
    }
}

/// タブの虹色の枠。progress が 0 なら AIGlow と同じ見た目、1 で紫の下線と同じ形・色になる
struct MorphGlow: View {
    var progress: CGFloat
    @Environment(\.glowPhase) private var fixedPhase
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.animation(paused: fixedPhase != nil)) { context in
            let t = fixedPhase ?? (context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4)
            let gradient = AngularGradient(colors: AIGlow<Capsule>.colors, center: .center, angle: .degrees(t * 360))
            let shape = GlowMorphShape(progress: progress)
            ZStack {
                GlowMorphShape(progress: progress, widthScale: 2)
                    .fill(gradient)
                    .blur(radius: 4)
                    .opacity((scheme == .dark ? 0.55 : 0.4) * Double(1 - GlowMorphShape.smooth(progress, 0, 0.7)))
                shape.fill(gradient)
                shape.fill(Theme.accent).opacity(Double(GlowMorphShape.smooth(progress, 0.25, 0.9)))
            }
        }
        .padding(-TabMorph.canvas)
        .allowsHitTesting(false)
        .accessibilityLabel("処理中")
    }
}

/// アプリの形(2 つの吹き出し)の単色の印。色は foregroundStyle で付ける
struct AppGlyph: View {
    var size: CGFloat
    private static let image: NSImage? = {
        guard let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg"), let img = NSImage(contentsOf: url) else { return nil }
        img.isTemplate = true
        return img
    }()

    var body: some View {
        if let img = Self.image {
            Image(nsImage: img).renderingMode(.template).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: size * 0.8))
        }
    }
}

/// 見本の描画用: 光の位置を止めて描く(0〜1)
private struct GlowPhaseKey: EnvironmentKey { static let defaultValue: Double? = nil }

extension EnvironmentValues {
    var glowPhase: Double? {
        get { self[GlowPhaseKey.self] }
        set { self[GlowPhaseKey.self] = newValue }
    }
}

/// 訳している間の印: 形の枠に沿って虹色のグラデーションが回り、少しぼかした光がにじむ
struct AIGlow<S: InsettableShape>: View {
    let shape: S
    var lineWidth: CGFloat = 2
    @Environment(\.glowPhase) private var fixedPhase
    @Environment(\.colorScheme) private var scheme

    /// 寒色寄り: シアン → 青 → 紫 → マゼンタ → シアン
    static var colors: [Color] {
        [
            Color(red: 0.20, green: 0.86, blue: 1.00),
            Color(red: 0.22, green: 0.45, blue: 1.00),
            Color(red: 0.56, green: 0.30, blue: 1.00),
            Color(red: 0.95, green: 0.30, blue: 0.90),
            Color(red: 0.20, green: 0.86, blue: 1.00),
        ]
    }

    var body: some View {
        TimelineView(.animation(paused: fixedPhase != nil)) { context in
            let t = fixedPhase ?? (context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4)
            let gradient = AngularGradient(colors: Self.colors, center: .center, angle: .degrees(t * 360))
            ZStack {
                shape.strokeBorder(gradient, lineWidth: lineWidth * 2)
                    .blur(radius: 4)
                    .opacity(scheme == .dark ? 0.55 : 0.4)
                shape.strokeBorder(gradient, lineWidth: lineWidth)
            }
        }
        .allowsHitTesting(false)
        .accessibilityLabel("処理中")
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(hover ? Theme.text : Theme.subtext)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
                .pointerStyle(.link)
        .onHover { hover = $0 }
        .tip(help)
        .accessibilityLabel(help)
    }
}

/// 新しい版があるときだけ出す小さなボタン。押すと Sparkle の更新の窓を開く
struct UpdateButton: View {
    @ObservedObject private var updater = AppUpdater.shared
    @State private var hover = false

    var body: some View {
        ZStack {
            if let version = updater.availableVersion {
                let help = L("新しい版 \(version) があります")
                Button { updater.checkForUpdates() } label: {
                    Image(systemName: "arrow.up.circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Theme.hover : .clear))
                        .overlay(alignment: .topTrailing) {
                            // 知らせの点
                            Circle().fill(Theme.accent).frame(width: 6, height: 6)
                                .overlay(Circle().strokeBorder(Theme.sidebar, lineWidth: 1.5))
                                .offset(x: -3, y: 4)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .onHover { hover = $0 }
                .tip(help)
                .accessibilityLabel(help)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: updater.availableVersion)
    }
}

extension ModelChoice {
    var symbol: String {
        switch provider {
        case .claude: return "sparkle"
        case .codex: return "terminal"
        case .local: return "cpu"
        }
    }
}

/// 原文。たたんでいるときは文字を押すと全部出す(マウスを乗せると明るくなる)。広げた後は文字では閉じない
struct SourceText: View {
    @EnvironmentObject var model: AppModel
    let text: String
    @State private var hover = false

    @State private var fullHeight: CGFloat = 0
    @State private var shortHeight: CGFloat = 0

    var body: some View {
        let expanded = model.sourceExpanded
        let shown = expanded ? fullHeight : shortHeight
        // たたむ・広げるで別の View に切り替えない(同じ Text の行数と色だけを変える)。
        // 見せる高さは、全文と 2 行の高さを測っておき、その間を枠の高さと切り抜きでアニメーションする
        // (行数だけを変えると、全文が一度に出てカードの下に重なる)
        // たたんだときも行数では切らない(「…」を出さない)。2 行の高さで切り、2 行目の右端をフェードさせる
        let overflows = fullHeight > shortHeight + 1
        Text(text)
            .font(.system(size: 15.5))
            .lineSpacing(6)
            .lineLimit(expanded || shortHeight > 0 ? nil : 2)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            // 高さが足りなくても Text に「…」で切らせない(全文を並べて、枠の高さで切り抜く)
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: shown > 0 ? shown : nil, alignment: .top)
            .clipped()
            .mask(alignment: .top) {
                VStack(spacing: 0) {
                    Rectangle().frame(height: shortHeight / 2)
                    HStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .black.opacity(expanded || !overflows ? 1 : 0)], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 32)
                    }
                    .frame(height: shortHeight / 2)
                    Rectangle()
                }
            }
            .background(alignment: .top) {
                ZStack(alignment: .top) {
                    measure(lines: nil) { fullHeight = $0 }
                    measure(lines: 2) { shortHeight = $0 }
                }
                .hidden()
            }
            .foregroundStyle(expanded ? Theme.text.opacity(0.88) : (hover ? Theme.text : Theme.text.opacity(0.72)))
            .textSelection(.enabled)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { if !model.sourceExpanded { withAnimation(.easeInOut(duration: 0.22)) { model.sourceExpanded = true } } })
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
            .pointerStyle(expanded ? .default : .link)
            .tip(expanded ? nil : L("全文を出す"))
    }

    private func measure(lines: Int?, _ set: @escaping (CGFloat) -> Void) -> some View {
        Text(text)
            .font(.system(size: 15.5))
            .lineSpacing(6)
            .lineLimit(lines)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { set($0) }
    }
}

/// 原文の画像を一度だけ読む(描き直しのたびに読み直すと、別の画像として描かれてチラつく)
@MainActor
enum SourceImageCache {
    private static var cache: [URL: NSImage] = [:]

    static func image(at url: URL) -> NSImage? {
        if let hit = cache[url] { return hit }
        guard let image = NSImage(contentsOf: url) else { return nil }
        if cache.count > 40 { cache.removeAll() }
        cache[url] = image
        return image
    }
}

/// 画像の原文。撮ったときの大きさ(pt)で左右中央に置き、カードより広いときだけ縮める。
/// 高い画像はたたんで一定の高さで切り、下をフェードで薄くする。画像か矢印で広げ、たたむのは矢印だけ
struct SourceImage: View {
    @EnvironmentObject var model: AppModel
    let entry: HistoryEntry
    @State private var available: CGFloat = 0
    @State private var hover = false

    static let collapsedHeight: CGFloat = 180

    var body: some View {
        let images = model.imageURLs(entry).compactMap { SourceImageCache.image(at: $0) }
        if images.isEmpty {
            Label("画像が見つかりません", systemImage: "photo").foregroundStyle(Theme.subtext)
        } else {
            content(images)
        }
    }

    static let spacing: CGFloat = 10

    private func content(_ images: [NSImage]) -> some View {
        let expanded = model.sourceExpanded
        // 1 枚ずつ、元の大きさ(pt)で。カードより広いときだけ幅に合わせて縮める
        let sizes = images.map { img -> CGSize in
            let n = img.size
            let w = available > 0 ? min(n.width, available) : n.width
            return CGSize(width: w, height: n.width > 0 ? n.height * w / n.width : n.height)
        }
        let height = sizes.map(\.height).reduce(0, +) + Self.spacing * CGFloat(max(0, sizes.count - 1))
        let overflow = height > Self.collapsedHeight + 1
        let shownHeight = expanded || !overflow ? height : Self.collapsedHeight
        let collapsed = overflow && !expanded
        return HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 0) {
                // 使える幅を測る(画像を縮めるかどうかに使う)
                Color.clear.frame(maxWidth: .infinity).frame(height: 0)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
                VStack(spacing: Self.spacing) {
                    ForEach(images.indices, id: \.self) { i in
                        Image(nsImage: images[i])
                            .resizable()
                            .interpolation(.high)
                            .frame(width: sizes[i].width, height: sizes[i].height)
                            // 外側は幅 0 まで縮められる枠にする(画像の幅が窓の最小幅を押し広げないように)
                            .frame(minWidth: 0, maxWidth: sizes[i].width)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            // 画像の端が背景に溶けないよう細い枠
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.stroke.opacity(1.4), lineWidth: 1))
                            // 右上の「拡大」のボタン。たたんでいないときは画像のクリックでも拡大表示
                            .zoomableThumbnail(clickToOpen: !collapsed) { model.openViewer(entry, index: i, translated: false) }
                    }
                }
                .frame(maxWidth: .infinity)
                // 見せる高さだけを変える(上端は動かさず下へ伸びる)
                .frame(minHeight: shownHeight, maxHeight: shownHeight, alignment: .top)
                .clipped()
                // たたむ・広げるで別の View に切り替えない。同じ 2 枚の重ねを不透明度だけで入れ替える
                .mask {
                    ZStack {
                        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                        Rectangle().opacity(collapsed ? 0 : 1)
                    }
                }
                .opacity(collapsed && !hover ? 0.92 : 1)
                .contentShape(Rectangle())
                .onTapGesture { if collapsed { withAnimation(.easeInOut(duration: 0.22)) { model.sourceExpanded = true } } }
                .onHover { hover = $0 }
                .pointerStyle(collapsed ? .link : .default)
                .tip(collapsed ? L("全体を出す") : nil)
            }
            if overflow {
                ExpandButton(expanded: $model.sourceExpanded)
            }
        }
    }
}

func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}


/// 原文の全文を出す / たたむボタン。大きさと位置は変えず、矢印だけ回す
struct ExpandButton: View {
    @Binding var expanded: Bool
    @State private var hover = false

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.22)) { expanded.toggle() }
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(hover ? Theme.text : Theme.subtext)
                .rotationEffect(.degrees(expanded ? 180 : 0))
                .frame(width: 34, height: 34)
                .background(Circle().fill(hover ? Theme.chip : Color.clear))
                .contentShape(Circle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { hover = $0 }
        .tip(expanded ? L("たたむ") : L("全文を出す"))
        .accessibilityLabel(expanded ? L("たたむ") : L("全文を出す"))
    }
}


/// 「画像のまま」のタブ: 元の画像の上に訳を描いた画像を、元の大きさ(pt)で並べる。カードより広いときだけ幅に合わせて縮める
struct OverlayImages: View {
    @EnvironmentObject var model: AppModel
    let entry: HistoryEntry
    @State private var available: CGFloat = 0

    var body: some View {
        let images = ImageOverlay.images(for: entry, urls: model.imageURLs(entry))
        VStack(spacing: 0) {
            Color.clear.frame(maxWidth: .infinity).frame(height: 0)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
            if images.isEmpty {
                Label("画像が見つかりません", systemImage: "photo").foregroundStyle(Theme.subtext)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: SourceImage.spacing) {
                    ForEach(images.indices, id: \.self) { i in
                        let n = images[i].size
                        let w = available > 0 ? min(n.width, available) : n.width
                        let h = n.width > 0 ? n.height * w / n.width : n.height
                        Image(nsImage: images[i])
                            .resizable()
                            .interpolation(.high)
                            .frame(width: w, height: h)
                            .frame(minWidth: 0, maxWidth: w)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.stroke.opacity(1.4), lineWidth: 1))
                            .zoomableThumbnail(clickToOpen: true) { model.openViewer(entry, index: i, translated: true) }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}


/// 乗った・離れたを受けて、乗って delay 秒たってから true を渡す(その前に離れたら渡さない。離れたらすぐ false)
@MainActor
final class HoverDelayer {
    let delay: Double
    private(set) var shown = false
    private var timer: Timer?
    var onChange: (Bool) -> Void = { _ in }

    init(delay: Double) { self.delay = delay }

    func hover(_ inside: Bool) {
        guard inside else {
            cancel()
            if shown { shown = false; HoverDelay.record(false); onChange(false) }
            return
        }
        // 乗ったまま動かしたときの知らせでは待ちを始め直さない
        guard !shown, timer == nil else { return }
        // 待ちはメインの run loop の時計で(Task.sleep より遅れが少ない)。メニューを追っている間なども動くよう common モードに置く
        let t = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.timer = nil
                self.shown = true
                HoverDelay.record(true)
                self.onChange(true)
            }
        }
        t.tolerance = 0.01
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func cancel() { timer?.invalidate(); timer = nil }
}

/// ホバーで出す操作ボタン用。中のボタンに乗っても親のホバーは続くので、消えたりチラついたりしない
struct DelayedHover: ViewModifier {
    @Binding var shown: Bool
    var delay: Double
    @State private var delayer: HoverDelayer?

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                let d = delayer ?? HoverDelayer(delay: delay)
                if delayer == nil { delayer = d }
                d.onChange = { shown = $0 }
                d.hover(inside)
            }
            .onDisappear { delayer?.cancel() }
    }
}

extension View {
    /// ホバーで出す操作ボタン用。乗って delay 秒(既定 0.2 秒)たってから shown が true になる
    func delayedHover(_ shown: Binding<Bool>, delay: Double = HoverDelay.actions) -> some View {
        modifier(DelayedHover(shown: shown, delay: delay))
    }
}

enum HoverDelay {
    /// 操作ボタンを出すまでの時間
    static let actions: Double = 0.2
    /// 開発用: 出した・消した時刻(--hover-test が見る。nil なら記録しない)
    nonisolated(unsafe) static var log: [(Date, Bool)]?
    static func record(_ shown: Bool) { log?.append((Date(), shown)) }
}
