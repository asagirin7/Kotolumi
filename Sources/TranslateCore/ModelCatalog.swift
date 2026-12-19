import Foundation

/// CLI から取ったモデルの一覧。claude は initialize の models、codex は app-server の model/list から取る
/// (どちらもモデルを呼ばないので課金されない。1 秒前後)。
public enum ModelCatalog {
    /// claude CLI に initialize を送って、--model で受ける名前(haiku・sonnet・opus など)と、それが今どのモデルかを取る
    public static func fetchClaude(executable: URL, timeout: TimeInterval = 10) async throws -> [ModelChoice] {
        let args = [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence",
        ]
        let request = #"{"type":"control_request","request_id":"qt-models","request":{"subtype":"initialize"}}"#
        let response = try await JSONLineProcess.firstMatch(
            executable: executable, arguments: args, input: [request], timeout: timeout
        ) { obj in
            obj["type"] as? String == "control_response"
        }
        guard let outer = response["response"] as? [String: Any] else { throw TranslatorError.failed(L("claude のモデル一覧を読めませんでした")) }
        let body = (outer["response"] as? [String: Any]) ?? outer
        guard let models = body["models"] as? [[String: Any]] else { throw TranslatorError.failed(L("claude のモデル一覧が空でした")) }
        return parseClaude(models)
    }

    /// claude の models[] を選択肢にする。default(別名と同じもの)は外す
    public static func parseClaude(_ models: [[String: Any]]) -> [ModelChoice] {
        models.compactMap { m in
            guard let value = m["value"] as? String, value != "default" else { return nil }
            let display = (m["displayName"] as? String) ?? value.capitalized
            let description = (m["description"] as? String) ?? ""
            // 説明の頭(「Haiku 5.5 · …」)に版の付いた名前がある。無ければ表示名
            let head = description.components(separatedBy: " · ").first?.trimmingCharacters(in: .whitespaces) ?? ""
            let short = head.isEmpty || head.count > 24 ? display : head
            return ModelChoice(id: value, name: "Claude \(short)", shortName: short, provider: .claude,
                               resolved: m["resolvedModel"] as? String)
        }
    }

    /// codex app-server に model/list を送って、ピッカーに出すモデル(hidden でないもの)を codex の並び順で取る
    public static func fetchCodex(executable: URL, timeout: TimeInterval = 10) async throws -> [ModelChoice] {
        let lines = [
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"kotolumi","version":"1.0"}}}"#,
            #"{"jsonrpc":"2.0","method":"initialized"}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"model/list","params":{}}"#,
        ]
        let response = try await JSONLineProcess.firstMatch(
            executable: executable, arguments: ["app-server"], input: lines, timeout: timeout
        ) { obj in
            (obj["id"] as? Int) == 2
        }
        if let err = response["error"] as? [String: Any] {
            throw TranslatorError.failed(L("codex のモデル一覧を取れませんでした: \(err["message"] as? String ?? "")"))
        }
        guard let result = response["result"] as? [String: Any], let data = result["data"] as? [[String: Any]] else {
            throw TranslatorError.failed(L("codex のモデル一覧を読めませんでした"))
        }
        return parseCodex(data)
    }

    public static func parseCodex(_ data: [[String: Any]]) -> [ModelChoice] {
        data.compactMap { m in
            guard let slug = (m["model"] as? String) ?? (m["id"] as? String), (m["hidden"] as? Bool) != true else { return nil }
            let name = prettyCodexName((m["displayName"] as? String) ?? slug)
            let modalities = m["inputModalities"] as? [String] ?? ["text", "image"]
            return ModelChoice(id: "codex:\(slug)", name: "Codex: \(name)", shortName: name, provider: .codex,
                               images: modalities.contains("image"))
        }
    }

    /// 「GPT-6.1-Sol」→「GPT-6.1 Sol」(版の後ろの - だけを空けて読みやすく)
    static func prettyCodexName(_ s: String) -> String {
        s.replacingOccurrences(of: #"(\d)-([A-Za-z])"#, with: "$1 $2", options: .regularExpression)
    }

    /// 既定で左下の選択肢に出すもの: claude は haiku・sonnet・opus、codex は並びの上から 3 つ、登録したローカルは全部
    public static func defaultEnabled(_ all: [ModelChoice]) -> [String] {
        let claude = all.filter { $0.provider == .claude }.map(\.id)
        let preferred = ["haiku", "sonnet", "opus"].filter(claude.contains)
        let codex = all.filter { $0.provider == .codex }.prefix(3).map(\.id)
        let local = all.filter { $0.provider == .local }.map(\.id)
        return (preferred.isEmpty ? Array(claude.prefix(3)) : preferred) + codex + local
    }
}

/// 1 行 1 つの JSON を返す CLI を起こし、input を書いて、条件に合う最初の行を返す(返したらすぐ止める)。
/// 時間切れになったらプロセスを止める(止めないと読み手が終わりを待ち続け、呼んだ側も返らない)
enum JSONLineProcess {
    static func firstMatch(executable: URL, arguments: [String], input: [String], timeout: TimeInterval,
                           match: @escaping @Sendable ([String: Any]) -> Bool) async throws -> [String: Any] {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw TranslatorError.executableNotFound(executable.path)
        }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        var env = ProcessInfo.processInfo.environment
        let extraPath = [executable.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin",
                         NSHomeDirectory() + "/.local/bin"]
        env["PATH"] = (extraPath + [env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")
        process.environment = env
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        try process.run()
        for line in input { try? stdin.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8)) }

        // 読むのは readabilityHandler で行い、合う行・終わり・時間切れのどれか早いもので 1 度だけ返す。
        // 時間切れのときは終わり(EOF)を待たない(子プロセスが出力をつかんだままだと EOF は来ない)
        defer {
            stdout.fileHandleForReading.readabilityHandler = nil
            if process.isRunning { process.terminate() }
            try? stdin.fileHandleForWriting.close()
        }
        let name = executable.lastPathComponent
        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<[String: Any], Error>) in
            let once = Flag()
            @Sendable func finish(_ r: Result<[String: Any], Error>) {
                guard once.setIfFirst() else { return }
                stdout.fileHandleForReading.readabilityHandler = nil
                c.resume(with: r)
            }
            let buffer = LockedData()
            stdout.fileHandleForReading.readabilityHandler = { h in
                let chunk = h.availableData
                if chunk.isEmpty {
                    finish(.failure(TranslatorError.failed(L("\(name) が一覧を返す前に終わりました"))))
                    return
                }
                for line in buffer.appendAndTakeLines(chunk) {
                    if let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any], match(obj) {
                        finish(.success(obj))
                        return
                    }
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                finish(.failure(TranslatorError.failed(L("\(name) のモデル一覧が \(Int(timeout)) 秒で返りませんでした"))))
            }
        }
    }

    private final class LockedData: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        /// 足して、改行で終わった行を取り出す
        func appendAndTakeLines(_ chunk: Data) -> [Data] {
            lock.withLock {
                data.append(chunk)
                var lines: [Data] = []
                while let nl = data.firstIndex(of: UInt8(ascii: "\n")) {
                    lines.append(data[data.startIndex..<nl])
                    data.removeSubrange(data.startIndex...nl)
                }
                return lines
            }
        }
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        /// 初めて呼ばれたときだけ true
        func setIfFirst() -> Bool { lock.withLock { if value { return false }; value = true; return true } }
    }
}
