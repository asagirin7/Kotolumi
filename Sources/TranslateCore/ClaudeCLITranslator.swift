import Foundation

/// claude -p --output-format stream-json の 1 行を読み分ける
public enum ClaudeStreamLine: Equatable, Sendable {
    case delta(String)
    /// partial でない assistant の全文。synthetic は CLI が作った文(認証の失敗など)
    case assistantText(String, synthetic: Bool)
    case result(isError: Bool, text: String?)
    case other

    public static func parse(_ line: String) -> ClaudeStreamLine {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String
        else { return .other }

        switch type {
        case "stream_event":
            guard let event = obj["event"] as? [String: Any],
                  event["type"] as? String == "content_block_delta",
                  let delta = event["delta"] as? [String: Any],
                  delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String
            else { return .other }
            return .delta(text)
        case "assistant":
            guard let message = obj["message"] as? [String: Any],
                  let content = message["content"] as? [[String: Any]]
            else { return .other }
            let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
            let synthetic = (message["model"] as? String) == "<synthetic>"
            return .assistantText(text, synthetic: synthetic)
        case "result":
            let isError = (obj["is_error"] as? Bool) ?? ((obj["subtype"] as? String).map { $0 != "success" } ?? false)
            return .result(isError: isError, text: obj["result"] as? String)
        default:
            return .other
        }
    }
}

/// claude -p を呼んで訳す。並行して何本呼んでもよい。
public final class ClaudeCLITranslator: Translator, @unchecked Sendable {
    public let executable: URL
    public let workingDirectory: URL

    public var displayName: String { "Claude (claude -p)" }

    public init(executable: URL, workingDirectory: URL) {
        self.executable = executable
        self.workingDirectory = workingDirectory
    }

    public static let defaultCandidates: [String] = [
        "~/.local/bin/claude",
        "/opt/homebrew/bin/claude",
        "/usr/local/bin/claude",
        "~/.claude/local/claude",
    ]

    /// override が空なら決まった場所を順に探す
    public static func locateExecutable(override: String?) -> URL? {
        let fm = FileManager.default
        var candidates = defaultCandidates
        if let override, !override.trimmingCharacters(in: .whitespaces).isEmpty {
            candidates = [override]
        }
        for path in candidates {
            let expanded = (path as NSString).expandingTildeInPath
            if fm.isExecutableFile(atPath: expanded) { return URL(fileURLWithPath: expanded) }
        }
        return nil
    }

    public static func arguments(for request: TranslationRequest) -> [String] {
        // 画像は stream-json の入力で、文と一緒に 1 通のメッセージとして渡す
        (request.isImage ? ["--input-format", "stream-json"] : []) + [
            "-p",
            "--model", request.model,
            "--output-format", "stream-json",
            "--verbose",
            "--include-partial-messages",
            "--tools", "",
            "--strict-mcp-config",
            "--setting-sources", "",
            "--no-session-persistence",
            "--system-prompt", Prompts.system(for: request),
        ]
    }

    /// claude に stdin で渡す中身。画像なら stream-json の 1 行(画像 + 文)
    public static func stdinPayload(for request: TranslationRequest) throws -> Data {
        guard request.isImage else { return Data(Prompts.user(for: request).utf8) }
        var content: [[String: Any]] = []
        for path in request.imagePaths {
            guard let image = FileManager.default.contents(atPath: path) else {
                throw TranslatorError.failed(L("画像を読めませんでした: \(path)"))
            }
            content.append(["type": "image", "source": ["type": "base64", "media_type": Prompts.mediaType(forImage: path), "data": image.base64EncodedString()]])
        }
        content.append(["type": "text", "text": Prompts.user(for: request)])
        let message: [String: Any] = [
            "type": "user",
            "message": ["role": "user", "content": content],
        ]
        var data = try JSONSerialization.data(withJSONObject: message)
        data.append(0x0A)
        return data
    }

    public func translate(_ request: TranslationRequest) -> AsyncThrowingStream<TranslationEvent, Error> {
        let executable = self.executable
        let workingDirectory = self.workingDirectory
        return AsyncThrowingStream { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = Self.arguments(for: request)
            try? FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
            process.currentDirectoryURL = workingDirectory

            var env = ProcessInfo.processInfo.environment
            let extraPath = ["\(NSHomeDirectory())/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
            env["PATH"] = (extraPath + [env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")
            // 別の claude の中から起動されたときの印を消す
            for key in ["CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "CLAUDE_CODE_SSE_PORT"] { env.removeValue(forKey: key) }
            // 利用者の CLAUDE.md や自動のメモを訳に混ぜない(メモへの返事が訳の頭に付くことがあった)
            env["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] = "1"
            env["CLAUDE_CODE_DISABLE_CLAUDE_MDS"] = "1"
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
                    let input = try Self.stdinPayload(for: request)
                    try? stdin.fileHandleForWriting.write(contentsOf: input)
                    try? stdin.fileHandleForWriting.close()

                    var streamed = ""
                    var finalText: String?
                    var errorText: String?
                    for try await line in stdout.fileHandleForReading.bytes.lines {
                        try Task.checkCancellation()
                        switch ClaudeStreamLine.parse(line) {
                        case .delta(let text):
                            streamed += text
                            continuation.yield(.delta(text))
                        case .assistantText(let text, let synthetic):
                            if synthetic {
                                errorText = text
                            } else if streamed.isEmpty, !text.isEmpty {
                                streamed = text
                                continuation.yield(.delta(text))
                            }
                        case .result(let isError, let text):
                            if isError { errorText = errorText ?? text ?? L("翻訳に失敗しました") } else { finalText = text }
                        case .other:
                            break
                        }
                    }
                    process.waitUntilExit()
                    if let errorText { throw TranslatorError.failed(errorText) }
                    let output = (finalText ?? streamed).trimmingCharacters(in: .whitespacesAndNewlines)
                    if output.isEmpty {
                        let err = errBuffer.string.trimmingCharacters(in: .whitespacesAndNewlines)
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

final class LockedBuffer: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()
    func append(_ chunk: Data) { lock.lock(); data.append(chunk); lock.unlock() }
    var string: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data, as: UTF8.self) }
}
