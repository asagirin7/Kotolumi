import Foundation

/// codex exec --json の 1 行を読み分ける
public enum CodexStreamLine: Equatable, Sendable {
    case message(String)
    case failed(String)
    case other

    public static func parse(_ line: String) -> CodexStreamLine {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String
        else { return .other }
        switch type {
        case "item.completed", "item.updated":
            guard let item = obj["item"] as? [String: Any], item["type"] as? String == "agent_message",
                  let text = item["text"] as? String
            else { return .other }
            return .message(text)
        case "turn.failed":
            let err = (obj["error"] as? [String: Any])?["message"] as? String
            return .failed(err ?? L("Codex が失敗しました"))
        case "error":
            return .failed((obj["message"] as? String) ?? L("Codex が失敗しました"))
        default:
            return .other
        }
    }
}

/// ChatGPT のサブスクで動く codex CLI で訳す。ふだんは codex app-server で少しずつ流し、
/// 使えないときは codex exec(出し終えた全文を 1 度に返す)で訳す。
public final class CodexCLITranslator: Translator, @unchecked Sendable {
    public let executable: URL
    public let workingDirectory: URL

    public var displayName: String { "Codex" }

    public init(executable: URL, workingDirectory: URL) {
        self.executable = executable
        self.workingDirectory = workingDirectory
    }

    public static let defaultCandidates: [String] = [
        "/opt/homebrew/bin/codex",
        "/usr/local/bin/codex",
        "~/.local/bin/codex",
    ]

    public static func locateExecutable(override: String?) -> URL? {
        let fm = FileManager.default
        var candidates = defaultCandidates
        if let override, !override.trimmingCharacters(in: .whitespaces).isEmpty { candidates = [override] }
        for path in candidates {
            let expanded = (path as NSString).expandingTildeInPath
            if fm.isExecutableFile(atPath: expanded) { return URL(fileURLWithPath: expanded) }
        }
        return nil
    }

    /// 翻訳に要らないもの(本人の設定・ルール・道具・MCP)を読まないで、軽く速く動かす
    static let disabledFeatures = [
        "apps", "plugins", "multi_agent", "shell_tool", "unified_exec", "image_generation", "skill_search",
        "tool_suggest", "goals", "computer_use", "browser_use", "sleep_tool", "hooks",
    ]

    /// instructionsFile: 指示文(Prompts.system)を書いたファイル。codex 0.178 から -c base_instructions は受けないので、ファイルで渡す
    public static func arguments(for request: TranslationRequest, model: String, instructionsFile: String = "/dev/null") -> [String] {
        var args = [
            "exec", "--json",
            "-m", model,
            "-c", "model_reasoning_effort=\"low\"",
            "-s", "read-only",
            "--skip-git-repo-check",
            "--ephemeral",
            "--ignore-user-config",
            "--ignore-rules",
            "-c", "model_instructions_file=\(tomlString(instructionsFile))",
            "-c", "project_doc_max_bytes=0",
            "-c", "include_permissions_instructions=false",
            "-c", "include_environment_context=false",
            "-c", "web_search=\"disabled\"",
        ]
        for f in disabledFeatures where !(request.isImage && f == "view_image") { args += ["--disable", f] }
        for path in request.imagePaths { args += ["--image", path] }
        // 後ろの値を画像の続きと読まれないよう、ほかのオプションを挟んでから、指示は stdin で渡す
        args += ["--color", "never", "-"]
        return args
    }

    /// TOML の基本文字列にする
    static func tomlString(_ s: String) -> String {
        var out = "\""
        for ch in s.unicodeScalars {
            switch ch {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if ch.value < 0x20 { out += String(format: "\\u%04X", ch.value) } else { out.unicodeScalars.append(ch) }
            }
        }
        return out + "\""
    }

    /// 訳を少しずつ流すために codex app-server を使う(false なら codex exec だけ)
    nonisolated(unsafe) public static var useAppServer = true

    /// codex app-server で訳を少しずつ流す。app-server が使えない(古い codex など)ときは、
    /// 何も届かないうちに失敗したら codex exec でやり直す
    public func translate(_ request: TranslationRequest) -> AsyncThrowingStream<TranslationEvent, Error> {
        guard Self.useAppServer else { return translateWithExec(request) }
        let server = CodexAppServer.shared(executable: executable, workingDirectory: workingDirectory)
        let model = ModelChoice.find(request.model).cliModel
        return AsyncThrowingStream { continuation in
            let task = Task {
                var gotText = false
                do {
                    guard FileManager.default.isExecutableFile(atPath: self.executable.path) else {
                        throw TranslatorError.executableNotFound(self.executable.path)
                    }
                    for try await event in server.run(model: model, instructions: Prompts.system(for: request),
                                                      input: Prompts.user(for: request), imagePaths: request.imagePaths) {
                        if case .delta = event { gotText = true }
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch TranslatorError.executableNotFound(let path) {
                    continuation.finish(throwing: TranslatorError.executableNotFound(path))
                } catch {
                    guard !gotText, !Task.isCancelled else { return continuation.finish(throwing: error) }
                    do {
                        for try await event in self.translateWithExec(request) { continuation.yield(event) }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// codex exec で訳す(出し終えた全文を 1 度に返す)
    public func translateWithExec(_ request: TranslationRequest) -> AsyncThrowingStream<TranslationEvent, Error> {
        let executable = self.executable
        let workingDirectory = self.workingDirectory
        let model = ModelChoice.find(request.model).cliModel
        return AsyncThrowingStream { continuation in
            let process = Process()
            process.executableURL = executable
            try? FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
            // 指示文は 1 回ごとのファイルに書いて渡し、終わったら消す
            let instructions = workingDirectory.appendingPathComponent("instructions-\(UUID().uuidString).md")
            try? Data(Prompts.system(for: request).utf8).write(to: instructions)
            process.arguments = Self.arguments(for: request, model: model, instructionsFile: instructions.path)
            process.terminationHandler = { _ in try? FileManager.default.removeItem(at: instructions) }
            process.currentDirectoryURL = workingDirectory
            var env = ProcessInfo.processInfo.environment
            let extraPath = ["/opt/homebrew/bin", "/usr/local/bin", "\(NSHomeDirectory())/.local/bin"]
            env["PATH"] = (extraPath + [env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")
            process.environment = env

            let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = stderr
            let errBuffer = LockedBuffer()
            stderr.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty { handle.readabilityHandler = nil } else { errBuffer.append(chunk) }
            }

            let task = Task.detached {
                do {
                    guard FileManager.default.isExecutableFile(atPath: executable.path) else {
                        throw TranslatorError.executableNotFound(executable.path)
                    }
                    try process.run()
                    try? stdin.fileHandleForWriting.write(contentsOf: Data(Prompts.user(for: request).utf8))
                    try? stdin.fileHandleForWriting.close()
                    var text = ""
                    var errorText: String?
                    for try await line in stdout.fileHandleForReading.bytes.lines {
                        try Task.checkCancellation()
                        switch CodexStreamLine.parse(line) {
                        case .message(let t):
                            // 同じ項目の続きなら差分だけ流す
                            if t.hasPrefix(text) {
                                let d = String(t.dropFirst(text.count))
                                if !d.isEmpty { continuation.yield(.delta(d)) }
                            } else {
                                continuation.yield(.delta(text.isEmpty ? t : "\n\n" + t))
                            }
                            text = t
                        case .failed(let m): errorText = m
                        case .other: break
                        }
                    }
                    process.waitUntilExit()
                    if let errorText { throw TranslatorError.failed(errorText) }
                    let output = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if output.isEmpty {
                        let err = errBuffer.string.split(separator: "\n").filter { !$0.contains("Reading additional input") && !$0.contains("oauth") }.suffix(4).joined(separator: "\n")
                        throw TranslatorError.failed(err.isEmpty ? L("訳が返ってきませんでした(終了コード \(process.terminationStatus))") : err)
                    }
                    continuation.yield(.completed(output))
                    continuation.finish()
                } catch {
                    if process.isRunning { process.terminate() }
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
                if process.isRunning { process.terminate() }
            }
        }
    }
}
