import AppKit
import SwiftUI
import TranslateCore

/// 訳の下に続ける、追加の質問のやり取り(右寄せの自分の吹き出しと、その答え)
struct FollowUpThread: View {
    @EnvironmentObject var model: AppModel
    let entry: HistoryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(entry.followUps) { f in
                VStack(alignment: .leading, spacing: 18) {
                    QuestionBubble(entry: entry, followUp: f)
                    AnswerView(entry: entry, followUp: f)
                }
                .transition(.opacity.combined(with: .offset(y: 6)))
            }
            // 質問が上限に達したら欄の代わりに案内を出す(前のやり取りはそのまま)
            Group {
                if model.followUpLimitReached(entry) {
                    FollowUpLimitNote()
                } else {
                    FollowUpBar(entry: entry)
                }
            }
            .padding(.top, entry.followUps.isEmpty ? 0 : 4)
        }
        .animation(.easeOut(duration: 0.2), value: entry.followUps.map(\.id))
    }
}

/// 自分の質問。マウスを乗せると下に コピー / 編集 / … が出る
struct QuestionBubble: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    let entry: HistoryEntry
    let followUp: FollowUp
    @State private var hover = false
    @State private var draft = ""
    @State private var draftHeight: CGFloat = InputBar.lineHeight
    @State private var draftFocused = false
    @State private var focusTick = 0

    private var editing: Bool { model.editingFollowUpID == followUp.id }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if editing {
                editor
            } else {
                Text(followUp.question)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.text)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.userBubble))
                    .frame(maxWidth: 560, alignment: .trailing)
                    .fixedSize(horizontal: false, vertical: true)
                // 操作は見えないときも場所を取る(出し入れで下の答えが動かないよう)
                HStack(spacing: 2) {
                    CopyButton(help: L("質問をコピー"), text: { followUp.question })
                    // 細い pencil は隣のコピーの印より軽く見えたので、同じ四角の形の印にそろえる
                    HintIconButton(symbol: "square.and.pencil", hint: L("編集する"), size: 15) {
                        draft = followUp.question
                        model.editingFollowUpID = followUp.id
                        focusTick += 1
                    }
                    Dropdown(items: {
                        [.item(L("ここから下を削除"), destructive: true) { model.deleteFollowUps(entryID: entry.id, from: followUp.id) }]
                    }, tip: L("その他"), label: {
                        HintIconLabel(symbol: "ellipsis", hint: nil)
                    }, previewKey: followUp.id == DropdownPreview.followUpTarget ? "followUpMore" : nil)
                    .fixedSize()
                }
                .opacity(hover || model.previewHoverID == followUp.id ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: hover)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .contentShape(Rectangle())
        // 操作ボタンは乗って 0.2 秒たってから出す(履歴の行と同じ)
        .delayedHover($hover)
    }

    /// 書き直す欄(⌘↩ で送り直す。この質問から後は消してやり直す)
    private var editor: some View {
        VStack(alignment: .trailing, spacing: 10) {
            GrowingTextView(text: $draft, height: $draftHeight, focused: $draftFocused, fontSize: 16,
                            focusTick: focusTick, maxHeight: 240, onSubmit: send)
                .frame(height: min(max(draftHeight, InputBar.lineHeight), 240))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.input))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent.opacity(0.55), lineWidth: 1.1))
            HStack(spacing: 8) {
                Text("この質問から下はやり直します")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.faint)
                Spacer()
                SmallPill(title: L("キャンセル")) { model.editingFollowUpID = nil }
                SmallPill(title: L("送る"), prominent: true, action: send)
                    .tip(L("送る"), shortcut: settings.sendKey.symbol)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .frame(maxWidth: 560)
        .onAppear {
            if draft.isEmpty { draft = followUp.question }
            focusTick += 1
        }
    }

    private func send() {
        model.editFollowUp(entryID: entry.id, followUpID: followUp.id, question: draft)
    }
}

/// 質問への答え。上にアイコンと状態、下にやり直しとコピー
struct AnswerView: View {
    @EnvironmentObject var model: AppModel
    let entry: HistoryEntry
    let followUp: FollowUp

    var body: some View {
        let phase = model.followUpStates[followUp.id]?.phase
        let running: Bool = {
            switch phase {
            case .waiting?, .streaming?: return true
            default: return false
            }
        }()
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent)
                    Image(systemName: "text.bubble.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                }
                .frame(width: 32, height: 32)
                .overlay {
                    if running {
                        AIGlow(shape: RoundedRectangle(cornerRadius: 10, style: .continuous), lineWidth: 1.2)
                            .padding(-1.5)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.5), value: running)
                switch phase {
                case .waiting?, .streaming?:
                    Text("回答しています").foregroundStyle(Theme.subtext)
                case .failed?:
                    Text("回答できませんでした").foregroundStyle(Theme.danger)
                case .done?, nil:
                    Text(followUp.answer.isEmpty ? L("回答がありません") : L("回答しました")).foregroundStyle(Theme.subtext)
                }
                Spacer()
                Text(ModelChoice.find(followUp.model).shortName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.faint)
            }
            .font(.system(size: 15))
            .padding(.horizontal, 4)

            // 答えは訳と同じパネルに載せる(訳のカードと同じ角丸・面・枠)
            let failedMessage: String? = { if case .failed(let m)? = phase { return m } else { return nil } }()
            if failedMessage != nil || !followUp.answer.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    if let message = failedMessage {
                        Text(message)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.subtext)
                            .textSelection(.enabled)
                    }
                    if !followUp.answer.isEmpty {
                        RichText(text: followUp.answer, fontSize: 16)
                            .transition(.opacity)
                    }
                    if !running {
                        CardActions {
                            if !followUp.answer.isEmpty {
                                CopyButton(help: L("答えをコピー"), text: { followUp.answer })
                            }
                            HintIconButton(symbol: "arrow.clockwise", hint: L("もう一度答えさせる")) {
                                model.retryFollowUp(entryID: entry.id, followUpID: followUp.id)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(22)
                .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
            }
        }
    }
}

/// 答えの下の点線
struct DottedRule: View {
    var body: some View {
        Line()
            .stroke(Theme.faint, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [1, 4]))
            .frame(height: 1)
            .frame(maxWidth: .infinity)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.minX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return p
        }
    }
}

/// 「追加で質問する」の欄。上の入力欄と同じ面・枠・フォーカスの扱い(⌘↩ で送る、Enter は改行)
struct FollowUpBar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    let entry: HistoryEntry
    @State private var textHeight: CGFloat = InputBar.lineHeight

    static let maxTextHeight: CGFloat = 200

    /// 上の入力欄が 1 行に縮んだときと同じ作り: 文字の上下の余白はそろえ、送るボタンは 1 行のとき欄の真ん中、
    /// 行が増えたら欄の下端(下と右の余白は同じ)
    var body: some View {
        let focused = model.followUpFocused
        let running = model.isFollowUpRunning(entry)
        let empty = model.followUpInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let shown = min(max(textHeight, InputBar.lineHeight), Self.maxTextHeight)
        let edge = InputBar.compactBottomPadding
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                GrowingTextView(text: $model.followUpInput, height: $textHeight, focused: $model.followUpFocused,
                                fontSize: InputBar.fontSize, focusTick: model.focusFollowUpTick,
                                maxHeight: Self.maxTextHeight, onSubmit: model.submitFollowUp)
                if model.followUpInput.isEmpty {
                    // 残りが少なくなったら控えめに残りを出す
                    let left = model.remainingFollowUps(entry)
                    Text(left <= InputLimits.followUpHintRemaining ? L("追加で質問する(あと \(left) 回)") : L("追加で質問する"))
                        .font(.system(size: InputBar.fontSize))
                        .foregroundStyle(Theme.faint)
                        .frame(height: InputBar.lineHeight, alignment: .leading)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: shown)
            .padding(.top, InputBar.textTopInset)
            .padding(.leading, InputBar.horizontalPadding)
            .padding(.trailing, edge + InputBar.buttonSize + 10)

            SendButton(enabled: !(empty || running), hint: running ? L("回答を待っています") : L("送る"),
                       shortcut: running ? nil : settings.sendKey.symbol, symbol: SendButton.followUpSymbol, action: model.submitFollowUp)
                .padding(.trailing, edge)
                .padding(.bottom, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .frame(height: InputBar.textTopInset * 2 + shown)
        .inputBoxChrome(focused: focused) { model.focusFollowUpTick += 1 }
        // 外をクリックしたらフォーカスを外すために、欄の場所を覚えておく
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.followUpBoxFrame = $0 }
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}

/// 質問が上限に達したときに、質問の欄の代わりに出す案内(欄と同じ角丸・高さで、書けない)
struct FollowUpLimitNote: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 14, weight: .medium))
            Text(InputLimits.followUpLimitNotice)
                .font(.system(size: 14))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.subtext)
        .padding(.horizontal, InputBar.horizontalPadding)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: InputBar.textTopInset * 2 + InputBar.lineHeight, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: InputBoxChrome.cornerRadius, style: .continuous).fill(Theme.chip.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: InputBoxChrome.cornerRadius, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// マウスを乗せると下に説明の吹き出しが出るアイコンのボタン
struct HintIconButton: View {
    let symbol: String
    let hint: String
    var size: CGFloat = 14
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HintIconLabel(symbol: symbol, hint: hint, size: size)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .accessibilityLabel(hint)
    }
}

struct HintIconLabel: View {
    let symbol: String
    /// 乗せたときの説明(nil なら出さない。外側で付けるとき)
    let hint: String?
    var size: CGFloat = 14
    @State private var hover = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(hover ? Theme.text : Theme.subtext)
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .tip(hint)
    }
}

/// 小さな角丸のボタン(書き直しの キャンセル / 送る)
struct SmallPill: View {
    let title: String
    var prominent = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(prominent ? (enabled ? .white : Theme.faint) : Theme.text)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(prominent ? (enabled ? Theme.accent : Theme.chip) : Theme.chip))
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
    }
}


