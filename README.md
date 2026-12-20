<p align="center"><img src="docs/images/hero.png" alt="Kotolumi — Mac 用の AI 翻訳アプリ。選んだ文を、すぐ翻訳。 Select text. Press a key. Translated." width="100%"></p>

# Kotolumi

選んだ文字をショートカット 1 つで訳す、Mac のメニューバー常駐アプリです。訳すのは、手元の Claude Code・Codex の CLI か、自分で登録したローカルのモデルです。
A Mac app that translates the selected text with a single shortcut, using your own Claude Code or Codex CLI, or a local model you register. [English below](#english)

## できること

- **選んで訳す**: どのアプリでも、文字を選んで `⌃⌥T` を押すと、窓が出て訳します(設定で「`⌘C` を 2 回」にもできます)
- **そのまま / やさしく**: そのままの訳と、要点をやさしく書き直した訳をタブで切り替えられます
- **画像を切り抜いて訳す**: `⌃⌥S` で画面の一部を切り抜いて、写っている文字を訳します
- **画像のまま訳す**: 画像を訳すと、写っている文字を訳文に置き換えた画像で見られます(「文字だけ」の訳とタブで切り替えられます)。画像を押すと拡大して見られます
- **続けて質問**: 訳の下で、言い回しや意味について続けて質問できます
- **履歴**: 訳したものは左の列に日付ごとに並びます(残す期間は設定で 1 日・7 日(既定)・30 日・90 日・無期限・残さない から選べます。ピン留めしたものは残ります)
- **モデルを選べる**: Claude(`claude` CLI)・Codex(`codex` CLI)から選べます。ローカルのモデルは、設定の「モデル」→「ローカルモデルを追加」で自分で登録します(`mlx_lm.server` で動かすモデルか、手元で動いている OpenAI 互換のサーバー)。アプリにモデルは入っていません
- 訳す先の言語・ショートカット・外観は設定で変えられます
- **画面の言語**: 日本語・英語・中国語(簡体字・繁体字)・韓国語。Mac の言語の設定に合わせて切り替わり、それ以外の言語では英語になります。設定の「一般」→「表示言語」で、Kotolumi だけ別の言語にもできます。日本語以外の訳は AI で作ったものなので、直しの提案を [Issues](../../issues) で歓迎します

<p align="center">
  <img src="docs/images/shot-literal-dark.png" alt="そのままの訳(ダーク)" width="49%">
  <img src="docs/images/shot-plain-light.png" alt="やさしくの訳(ライト)" width="49%">
</p>
<p align="center"><img src="docs/images/shot-settings-light.png" alt="設定" width="62%"></p>
<p align="center"><sub>左: そのままの訳(ダーク) / 右: やさしく(ライト) / 下: 設定</sub></p>

## 動く環境

- macOS 15 以降(Apple シリコンの Mac)
- 次のどれか 1 つ:
  - [Claude Code](https://docs.anthropic.com/en/docs/claude-code) の `claude` コマンド(ログイン済み)
  - [Codex CLI](https://github.com/openai/codex) の `codex` コマンド(ログイン済み)
  - ローカルのモデルを使うなら `mlx_lm.server`(`uv tool install mlx-lm` などで入ります)か、OpenAI 互換の API を持つサーバー

訳すたびに、選んだ CLI を手元で呼び出します。文字や画像はその CLI を通して各サービスに送られます。Mac の上で動くローカルのモデルを選べば、Mac の外には何も送りません。

## 入れ方

1. [Releases](../../releases/latest) から `Kotolumi-<バージョン>.dmg` をダウンロードします
2. dmg を開き、Kotolumi を「アプリケーション」フォルダへドラッグします
3. 選んだ文字を読むために、システム設定の「プライバシーとセキュリティ」→「アクセシビリティ」で Kotolumi を許可します。画像を切り抜いて訳すときは「画面収録とシステム録音」も許可します

Apple の公証を受けているので、そのまま開けます。Dock には出ません。窓はショートカットか、アプリをもう一度開くと出ます。メニューバーのアイコンは設定で出せます。

## 更新

メニューの「アップデートを確認…」か、設定の「アップデート」から新しいバージョンを入れられます。新しいバージョンが見つかると、設定の歯車の右に更新のボタンが出ます。

## ソースからビルドする

Xcode 26 以降が要ります。

```sh
swift build -c release --product Kotolumi   # 実行ファイルだけ
scripts/build-app.sh                         # build/Kotolumi.app を作って署名する(KL_SIGN_IDENTITY で署名の証明書を選ぶ)
swift test
```

配布用の dmg は `scripts/release/release.sh`(Developer ID で署名・公証・dmg・更新の一覧)で作ります。

## 不具合・要望

[Issues](../../issues) へどうぞ。macOS のバージョン・使ったモデル・何をしたらどうなったかを書いてもらえると助かります。

## データとプライバシー

- Kotolumi は利用状況の統計などを集めません。作者のサーバーもありません
- 訳す文字・切り抜いた画像・続けての質問は、選んだ CLI(`claude` / `codex`)を通して、その CLI がつながるサービス(Anthropic / OpenAI)に送られます。送った後の扱いは各サービスの規約とプライバシーポリシーに従います。ローカルのモデルを選んだときは、登録したサーバーにだけ送ります
- 履歴(原文・訳・質問・切り抜いた画像)は Mac の中の `~/Library/Application Support/Kotolumi/` にだけ保存し、設定の「履歴を残す期間」(既定は 7 日)が過ぎたら消します。「残さない」ならファイルに書かず、窓を閉じたら消します(どの設定でもピン留めしたものは残ります)。設定の「履歴をすべて消す」でいつでも消せます。設定は `~/Library/Preferences/dev.nao.Kotolumi.plist` です
- アップデートの確認(Sparkle)は、GitHub の Releases にある更新の一覧(`appcast.xml`)を読みに行きます。Mac の情報は送りません。設定で切れます
- Codex を使うときは、訳すたびに Codex の MCP サーバーが起動しないよう、`~/.codex/config.toml` の MCP サーバーの名前だけを読みます。ログインの情報(`auth.json` など)は読みません

## ご注意

- Kotolumi は個人が作った非公式のアプリで、Anthropic・OpenAI・Apple とは関係ありません。Claude・Claude Code は Anthropic の、Codex・ChatGPT は OpenAI の、Mac・macOS は Apple の商標です
- Claude Code・Codex の CLI は、利用者が自分で入れて自分のアカウントでログインしたものを、手元で呼び出すだけです。Kotolumi はログインの情報を読んだり保存したりしません
- 訳は AI が作るもので、正確さは保証しません。大事な文書は原文と合わせて確かめてください
- 同梱している第三者のソフトウェアのライセンスは [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) にあります(アプリの中の `Contents/Resources` にも入っています)

## ライセンス

[MIT](LICENSE)

---

## English

### Features

- **Select and translate**: in any app, select text and press `⌃⌥T` to open the window with the translation (or set it to “press `⌘C` twice” in Settings)
- **As is / Plain**: switch between a faithful translation and a plain-language rewrite of the main points
- **Translate a screen area**: press `⌃⌥S`, drag over part of the screen, and the text in it gets translated
- **Translate images in place**: an image translation can be shown as the image itself with its text replaced by the translation (switch to "Text only" with the tabs). Click an image to view it larger
- **Follow-up questions** about wording or meaning, right below the translation
- **History** in the sidebar, grouped by day (kept for 7 days by default — choose 1, 7, 30 or 90 days, forever, or not at all in Settings; pinned items stay)
- **Choose the model**: Claude (`claude` CLI) or Codex (`codex` CLI). Local models are added by you in Settings → Models → “Add Local Model”: a model run by `mlx_lm.server`, or an OpenAI-compatible server already running. No model is bundled with the app
- Target language, shortcuts and appearance can be changed in Settings
- **Interface languages**: English, Japanese, Simplified Chinese, Traditional Chinese and Korean. Kotolumi follows your Mac's language setting and falls back to English for other languages. You can also pick a different language just for Kotolumi in Settings → General → Display Language. Translations other than Japanese were made with AI — suggestions for better wording are welcome in [Issues](../../issues)

<p align="center">
  <img src="docs/images/shot-literal-dark.png" alt="Faithful translation (dark)" width="49%">
  <img src="docs/images/shot-plain-light.png" alt="Plain-language version (light)" width="49%">
</p>
<p align="center"><img src="docs/images/shot-settings-light.png" alt="Settings" width="62%"></p>
<p align="center"><sub>Left: faithful translation (dark) / Right: plain-language version (light) / Bottom: Settings. The screenshots show the Japanese interface.</sub></p>

### Requirements

- macOS 15 or later (Mac with Apple silicon)
- One of:
  - the [Claude Code](https://docs.anthropic.com/en/docs/claude-code) `claude` command, signed in
  - the [Codex CLI](https://github.com/openai/codex) `codex` command, signed in
  - for local models, `mlx_lm.server` (e.g. `uv tool install mlx-lm`) or any server with an OpenAI-compatible API

Each translation runs the CLI you chose on your Mac, so the text and images go to that service through it. With a local model running on your Mac, nothing leaves your Mac.

### Install

1. Download `Kotolumi-<version>.dmg` from [Releases](../../releases/latest)
2. Open the dmg and drag Kotolumi to the Applications folder
3. To read the selected text, allow Kotolumi in System Settings → Privacy & Security → Accessibility. To translate a screen area, also allow it under Screen & System Audio Recording

The app is notarized by Apple, so it opens normally. It does not appear in the Dock; open its window with the shortcut or by opening the app again. A menu bar icon can be turned on in Settings.

### Updates

Use "Check for Updates…" in the menu, or the Update row in Settings. When a new version is found, an update button appears to the right of the Settings gear.

### Building from source

Requires Xcode 26 or later.

```sh
swift build -c release --product Kotolumi   # executable only
scripts/build-app.sh                         # builds and signs build/Kotolumi.app (pick the certificate with KL_SIGN_IDENTITY)
swift test
```

Release builds (Developer ID signing, notarization, dmg and appcast) are made with `scripts/release/release.sh`.

### Feedback

Please open an [issue](../../issues) with your macOS version, the model you used, and what happened.

### Data and privacy

- Kotolumi collects no analytics or usage data, and there is no server run by the author
- The text, screen captures and follow-up questions you translate are sent through the CLI you choose (`claude` / `codex`) to the service it connects to (Anthropic / OpenAI), under that service's terms and privacy policy. With a local model, they go only to the server you registered
- History (source text, translations, questions and captured images) is stored only on your Mac in `~/Library/Application Support/Kotolumi/` and deleted once the retention period set in Settings has passed (7 days by default). With "don't keep", nothing is written to disk and history is cleared when the window closes. Pinned items always stay, and "Clear all history" in Settings removes the rest at any time. Settings live in `~/Library/Preferences/dev.nao.Kotolumi.plist`
- Update checks (Sparkle) fetch the update feed (`appcast.xml`) from GitHub Releases. No system profile is sent. You can turn checks off in Settings
- With Codex, Kotolumi reads only the MCP server names in `~/.codex/config.toml` so they are not started for each translation. It never reads sign-in data such as `auth.json`

### Notes

- Kotolumi is an unofficial app made by an individual and is not affiliated with or endorsed by Anthropic, OpenAI or Apple. Claude and Claude Code are trademarks of Anthropic; Codex and ChatGPT are trademarks of OpenAI; Mac and macOS are trademarks of Apple
- Kotolumi only runs the Claude Code / Codex CLI that you installed and signed in to yourself, on your own Mac. It never reads or stores your sign-in credentials.
- Translations are generated by AI and their accuracy is not guaranteed. Check important documents against the original
- Licenses of bundled third-party software are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) (also inside the app under `Contents/Resources`)

### License

[MIT](LICENSE)
