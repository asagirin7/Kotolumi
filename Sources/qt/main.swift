import Foundation
import TranslateCore

// 翻訳の呼び出しを手元で試す CLI。
//   qt [--model haiku|sonnet|opus|codex:<model>] [--local-mlx REPO_OR_PATH] [--local-url URL [--local-model NAME]] [--image PNG]... [--codex PATH] [--to ja] [--fallback en] [--mode literal|plain|both] [--claude PATH] [--mlx-server PATH] [TEXT...]
// --local-mlx は mlx_lm.server を起こしてそのモデルで、--local-url は動いている OpenAI 互換のサーバーで訳す。
// TEXT を省けば標準入力から読む。claude の OAuth は GUI セッションでないと読めないので、Mac の画面のセッションから走らせる。

var model = "haiku"
var to = "ja"
var fallback = "en"
var mode = "both"
var claudePath: String?
var mlxServerPath = MLXServer.defaultExecutable
var imagePaths: [String] = []
var codexPath: String?
var localMLX: String?
var localURL: String?
var localModelName = ""
var words: [String] = []

var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
    let a = args.removeFirst()
    switch a {
    case "--model": model = args.removeFirst()
    case "--to": to = args.removeFirst()
    case "--fallback": fallback = args.removeFirst()
    case "--mode": mode = args.removeFirst()
    case "--claude": claudePath = args.removeFirst()
    case "--mlx-server": mlxServerPath = args.removeFirst()
    case "--image": imagePaths.append(args.removeFirst())
    case "--codex": codexPath = args.removeFirst()
    case "--local-mlx": localMLX = args.removeFirst()
    case "--local-url": localURL = args.removeFirst()
    case "--local-model": localModelName = args.removeFirst()
    case "-h", "--help":
        print("qt [--model haiku|sonnet|opus|codex:<model>] [--local-mlx REPO_OR_PATH] [--local-url URL [--local-model NAME]] [--image PNG]... [--codex PATH] [--to ja] [--fallback en] [--mode literal|plain|both] [--claude PATH] [--mlx-server PATH] [TEXT...]")
        exit(0)
    default: words.append(a)
    }
}

var text = words.joined(separator: " ")
if text.isEmpty, imagePaths.isEmpty {
    text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
}
text = text.trimmingCharacters(in: .whitespacesAndNewlines)
guard !text.isEmpty || !imagePaths.isEmpty else {
    FileHandle.standardError.write(Data("訳す文がありません\n".utf8))
    exit(2)
}

let local: LocalModel? = localMLX.map { LocalModel(name: "local", kind: .mlx, model: $0) }
    ?? localURL.map { LocalModel(name: "local", kind: .server, model: localModelName, url: $0) }
let choice = local?.choice ?? ModelChoice.find(model)
let source = imagePaths.isEmpty ? Language.detect(text) : nil
let target = imagePaths.isEmpty ? Language.resolveTarget(source: source, preferred: .named(to), fallback: .named(fallback)) : .named(to)
let modes: [TranslationMode] = mode == "both" ? [.literal, .plain] : [TranslationMode(rawValue: mode) ?? .literal]
let translator: Translator
var mlxServer: MLXServer?
if let local {
    if local.kind == .mlx {
        mlxServer = MLXServer(executable: URL(fileURLWithPath: (mlxServerPath as NSString).expandingTildeInPath),
                              logURL: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("qt-mlx-server.log"))
    }
    do {
        translator = try LocalTranslator.make(for: local, mlxServer: mlxServer!)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(2)
    }
} else if choice.provider == .codex {
    guard let exe = CodexCLITranslator.locateExecutable(override: codexPath) else {
        FileHandle.standardError.write(Data("codex が見つかりません\n".utf8))
        exit(2)
    }
    translator = CodexCLITranslator(executable: exe, workingDirectory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("kotolumi-codex"))
    // 比べるとき用: QT_CODEX_EXEC=1 なら codex exec だけで訳す
    if ProcessInfo.processInfo.environment["QT_CODEX_EXEC"] == "1" { CodexCLITranslator.useAppServer = false }
} else {
    guard let exe = ClaudeCLITranslator.locateExecutable(override: claudePath) else {
        FileHandle.standardError.write(Data("claude が見つかりません\n".utf8))
        exit(2)
    }
    let workDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("kotolumi-cli")
    translator = ClaudeCLITranslator(executable: exe, workingDirectory: workDir)
}

print("\(translator.displayName)  model: \(model)  \(source?.name ?? "不明") → \(target.name)")

let start = Date()
func stamp() -> String { String(format: "%6.2fs", Date().timeIntervalSince(start)) }

actor Results {
    var texts: [TranslationMode: String] = [:]
    var failures: [TranslationMode: String] = [:]
    func set(_ m: TranslationMode, _ t: String) { texts[m] = t }
    func fail(_ m: TranslationMode, _ e: String) { failures[m] = e }
}
let results = Results()

await withTaskGroup(of: Void.self) { group in
    for m in modes {
        group.addTask { [text, source, target, model, translator, imagePaths, fallback] in
            let request = TranslationRequest(text: text, source: source, target: target, mode: m, model: model,
                                             imagePaths: imagePaths, fallback: imagePaths.isEmpty ? nil : .named(fallback))
            var first = true
            var chunks = 0
            do {
                for try await event in translator.translate(request) {
                    switch event {
                    case .delta:
                        chunks += 1
                        if first { print("[\(m.rawValue)] \(stamp()) 最初の文字"); first = false }
                    case .completed(let output):
                        print("[\(m.rawValue)] \(stamp()) 完了(\(chunks) 回に分けて届いた)")
                        await results.set(m, output)
                    }
                }
            } catch {
                print("[\(m.rawValue)] \(stamp()) 失敗: \(error.localizedDescription)")
                await results.fail(m, error.localizedDescription)
            }
        }
    }
}

mlxServer?.stop()

for m in modes {
    print("\n===== \(m.title) =====")
    if let t = await results.texts[m] { print(t) }
    if let e = await results.failures[m] { print("(失敗) \(e)") }
}
exit(await results.failures.isEmpty ? 0 : 1)
