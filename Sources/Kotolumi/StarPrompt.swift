import AppKit
import SwiftUI
import TranslateCore

// 累計 5 回訳した人に、一生に 1 回だけ「使ってくれてありがとう・よければ GitHub で Star を」の案内を窓の中に出す。
// 数え方: 新しく訳した 1 件 = 1 回(訳が最初に出たとき)。セットアップの「試す」・前の履歴を出し直す・訳し直す・
// タブの切り替え(やさしく・画像のまま)・追加の質問は数えない。失敗・取り消しは訳が出ないので数えない。
// この版より前から使っている人は、履歴の件数から数え始める(5 件以上あれば、次に訳した後に出る)。

enum StarPrompt {
    static let threshold = 5
    static let repoURL = URL(string: "https://github.com/asagirin7/Kotolumi")!
    /// 訳が出終わってから出すまでの間(訳を読む邪魔をしない)
    nonisolated(unsafe) static var delayAfterTranslation: TimeInterval = 4
    /// 窓を出してから出すまでの間
    nonisolated(unsafe) static var delayAfterShow: TimeInterval = 0.8
    /// 出せなかったとき(訳している・入力欄を使っている・設定を開いている)に見直す間
    nonisolated(unsafe) static var retryInterval: TimeInterval = 3
}

extension AppModel {
    /// 数え始め。まだ数えていなければ、履歴の件数(5 件以上なら 4)から始める。新しく入れた人は 0
    func seedTranslationCount() {
        guard settings.translationCount == nil else { return }
        settings.translationCount = min(entries.count, StarPrompt.threshold - 1)
    }

    /// セットアップの「試す」の訳は数えない
    func excludeFromUsageCount(_ id: UUID) {
        countPending.remove(id)
    }

    /// 訳が出た(どのタブでも)。新しく訳した件の最初の訳なら 1 回に数える
    func translationCompleted(_ id: UUID) {
        if countPending.remove(id) != nil {
            let n = (settings.translationCount ?? 0) + 1
            settings.translationCount = n
            if n >= StarPrompt.threshold, !settings.starPromptShown { settings.starPromptDue = true }
        }
        if settings.starPromptDue { scheduleStarPrompt(after: StarPrompt.delayAfterTranslation) }
    }

    /// 窓を出した
    func mainWindowShown() {
        if settings.starPromptDue { scheduleStarPrompt(after: StarPrompt.delayAfterShow) }
    }

    func scheduleStarPrompt(after delay: TimeInterval) {
        starPromptTimer?.invalidate()
        starPromptTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tryPresentStarPrompt() }
        }
    }

    /// 出さない理由(nil なら出せる)。試しでも見る
    var starPromptBlocker: String? {
        if settings.starPromptShown { return "出した後" }
        if !settings.starPromptDue { return "まだ 5 回に届いていない" }
        if showingStarPrompt { return "出している" }
        if !starPromptPresentable() { return "窓が出ていない" }
        if anyTranslationRunning { return "訳している" }
        if showingSettings || viewer != nil || recordingShortcut || FloatLayer.anyPopupOpen { return "設定・拡大表示・一覧を開いている" }
        if inputFocused || followUpFocused || editingFollowUpID != nil { return "入力欄を使っている" }
        return nil
    }

    /// 出せるなら出す。出せなければ少し後に見直す(窓をしまっていれば、次に窓を出したときに)
    func tryPresentStarPrompt() {
        starPromptTimer?.invalidate()
        starPromptTimer = nil
        guard let blocker = starPromptBlocker else {
            // 出した時点で「出した」と残す(閉じずにアプリを終えても二度と出さない)
            settings.starPromptShown = true
            settings.starPromptDue = false
            withAnimation(.easeOut(duration: 0.22)) { showingStarPrompt = true }
            return
        }
        if settings.starPromptDue, !settings.starPromptShown, !showingStarPrompt, blocker != "窓が出ていない" {
            scheduleStarPrompt(after: StarPrompt.retryInterval)
        }
    }

    func dismissStarPrompt() {
        withAnimation(.easeOut(duration: 0.16)) { showingStarPrompt = false }
    }

    func openStarPage() {
        if openedURLs != nil { openedURLs?.append(StarPrompt.repoURL) } else { NSWorkspace.shared.open(StarPrompt.repoURL) }
        dismissStarPrompt()
    }

    /// どれかの訳・質問の答えを書いている最中か
    var anyTranslationRunning: Bool {
        let running: (ModeState) -> Bool = {
            switch $0.phase {
            case .waiting, .streaming: return true
            default: return false
            }
        }
        return states.values.contains { $0.values.contains(where: running) } || followUpStates.values.contains(where: running)
    }
}

/// 窓の中の重ね表示(薄い幕+小さなカード)。幕のクリック・esc・閉じるで閉じる
struct StarPromptOverlay: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            if model.showingStarPrompt {
                Color.black.opacity(0.22)
                    .contentShape(Rectangle())
                    .onTapGesture { model.dismissStarPrompt() }
                    .transition(.opacity)
                StarPromptCard()
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .ignoresSafeArea()
    }
}

struct StarPromptCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 72, height: 72)
                Image(systemName: "star.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color(nsColor: Theme.rgb(1.0, 0.76, 0.18)))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Theme.card))
                    .overlay(Circle().strokeBorder(Theme.stroke, lineWidth: 1))
                    .offset(x: 2, y: 0)
            }
            .padding(.bottom, 16)

            Text("使ってくださり、ありがとうございます")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
            Text("Kotolumi を気に入っていただけたら、\nGitHub で Star をつけてもらえるとうれしいです。\n開発の励みになります。")
                .font(.system(size: 13))
                .foregroundStyle(Theme.subtext)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 22)

            HStack(spacing: 10) {
                SetupButton(title: L("閉じる"), kind: .secondary) { model.dismissStarPrompt() }
                SetupButton(title: L("GitHub で Star する"), kind: .primary, symbol: "star.fill") { model.openStarPage() }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(width: 420)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.22), radius: 24, y: 10)
        // カードの中のクリックは幕に流さない
        .contentShape(Rectangle())
        .onTapGesture {}
    }
}
