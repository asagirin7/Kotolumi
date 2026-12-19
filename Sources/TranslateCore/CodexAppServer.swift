import Foundation

/// codex app-server(JSON-RPC over stdio)を常駐させて、訳を少しずつ受け取る。
/// codex exec は出し終えた全文を 1 度に返すが、app-server は item/agentMessage/delta で差分を流す。
/// 使うときに起動し、しばらく使わなければ止める(待っている間はメモリを使わない)。
public final class CodexAppServer: @unchecked Sendable {
    public let executable: URL
    public let workingDirectory: URL
    /// これだけ使わなければ止める
    public static var idleTimeout: TimeInterval = 600

    private let lock = NSLock()
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var nextID = 0
    private var pending: [Int: (Result<[String: Any], Error>) -> Void] = [:]
    private var threadHandlers: [String: ([String: Any], String) -> Void] = [:]
    private var ready: Task<Void, Error>?
    private var idleWork: DispatchWorkItem?
    private var active = 0

    private static let registryLock = NSLock()
    nonisolated(unsafe) private static var registry: [String: CodexAppServer] = [:]

    /// codex の場所ごとに 1 つ
    public static func shared(executable: URL, workingDirectory: URL) -> CodexAppServer {
        registryLock.lock(); defer { registryLock.unlock() }
        if let s = registry[executable.path] { return s }
        let s = CodexAppServer(executable: executable, workingDirectory: workingDirectory)
        registry[executable.path] = s
        return s
    }

    init(executable: URL, workingDirectory: URL) {
        self.executable = executable
        self.workingDirectory = workingDirectory
    }

    /// 起動の引数。翻訳に要らないもの(道具・プラグイン・本人の MCP サーバー・ルール)を読まない
    static func arguments(mcpServers: [String]) -> [String] {
        var args = ["app-server"]
        for f in CodexCLITranslator.disabledFeatures { args += ["--disable", f] }
        args += [
            "-c", "model_reasoning_effort=\"low\"",
            "-c", "project_doc_max_bytes=0",
            "-c", "include_permissions_instructions=false",
            "-c", "include_environment_context=false",
            "-c", "web_search=\"disabled\"",
        ]
        // app-server には --ignore-user-config が無いので、本人の設定にある MCP サーバーは 1 つずつ切る(訳すたびに起動しないよう)
        for name in mcpServers { args += ["-c", "mcp_servers.\(name).enabled=false"] }
        return args
    }

    /// 本人の codex の設定にある MCP サーバーの名前
    static func userMCPServers() -> [String] {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"].map { ($0 as NSString).expandingTildeInPath } ?? NSHomeDirectory() + "/.codex"
        guard let text = try? String(contentsOfFile: home + "/config.toml", encoding: .utf8) else { return [] }
        return mcpServerNames(inConfig: text)
    }

    static func mcpServerNames(inConfig text: String) -> [String] {
        var names: [String] = []
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("[mcp_servers."), t.hasSuffix("]") else { continue }
            let body = t.dropFirst("[mcp_servers.".count).dropLast()
            // [mcp_servers.name] だけ(name.env などの下の表は飛ばす)。名前は英数字・_・- のときだけ
            guard !body.contains("."), !body.isEmpty,
                  body.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }), !names.contains(String(body)) else { continue }
            names.append(String(body))
        }
        return names
    }

    // MARK: 起動

    /// 起動して initialize を済ませる(済んでいれば何もしない)
    public func start() async throws {
        // 同時に呼ばれても起動は 1 度だけ(止まったら didTerminate で ready を空にする)
        let task: Task<Void, Error> = lock.withLock {
            if let ready { return ready }
            let t = Task { try await self.launch() }
            ready = t
            return t
        }
        do {
            try await task.value
        } catch {
            // 起動に失敗したら次の回にやり直す
            lock.withLock { if ready == task { ready = nil } }
            lock.withLock { process }?.terminate()
            throw error
        }
    }

    private func launch() async throws {
        let p = Process()
        p.executableURL = executable
        p.arguments = Self.arguments(mcpServers: Self.userMCPServers())
        try? FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        p.currentDirectoryURL = workingDirectory
        var env = ProcessInfo.processInfo.environment
        let extraPath = ["/opt/homebrew/bin", "/usr/local/bin", "\(NSHomeDirectory())/.local/bin"]
        env["PATH"] = (extraPath + [env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")
        p.environment = env
        let stdin = Pipe(), stdout = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] _ in self?.didTerminate() }
        try p.run()
        lock.withLock {
            process = p
            stdinHandle = stdin.fileHandleForWriting
        }
        Task.detached { [weak self] in
            do {
                for try await line in stdout.fileHandleForReading.bytes.lines { self?.receive(line) }
            } catch {}
        }
        _ = try await request("initialize", ["clientInfo": ["name": "kotolumi", "version": "1.0"]], timeout: 15)
        notify("initialized")
    }

    private func didTerminate() {
        let (waiting, handlers): ([(Result<[String: Any], Error>) -> Void], [([String: Any], String) -> Void]) = lock.withLock {
            let w = Array(pending.values), h = Array(threadHandlers.values)
            pending = [:]; threadHandlers = [:]
            process = nil; stdinHandle = nil; ready = nil
            return (w, h)
        }
        for w in waiting { w(.failure(TranslatorError.failed(L("codex app-server が止まりました")))) }
        for h in handlers { h(["message": L("codex app-server が止まりました")], "qt/terminated") }
    }

    /// 止める(使わない間・アプリを閉じるとき)
    public func stop() {
        lock.withLock { process }?.terminate()
    }

    // MARK: 送る・受ける

    private func write(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        let handle = lock.withLock { stdinHandle }
        try? handle?.write(contentsOf: data + Data("\n".utf8))
    }

    func notify(_ method: String, _ params: [String: Any]? = nil) {
        var m: [String: Any] = ["jsonrpc": "2.0", "method": method]
        if let params { m["params"] = params }
        write(m)
    }

    func request(_ method: String, _ params: [String: Any], timeout: TimeInterval = 60) async throws -> [String: Any] {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<[String: Any], Error>) in
            let id: Int = lock.withLock {
                nextID += 1
                let id = nextID
                var done = false
                pending[id] = { result in
                    // 1 度だけ返す(時間切れと返事が重なっても)
                    guard !done else { return }
                    done = true
                    c.resume(with: result)
                }
                return id
            }
            write(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard let self, let h = self.lock.withLock({ self.pending.removeValue(forKey: id) }) else { return }
                h(.failure(TranslatorError.failed(L("codex app-server が \(method) に答えませんでした"))))
            }
        }
    }

    private func receive(_ line: String) {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let method = obj["method"] as? String
        if let id = obj["id"] as? Int, method == nil {
            let h = lock.withLock { pending.removeValue(forKey: id) }
            if let err = obj["error"] as? [String: Any] {
                h?(.failure(TranslatorError.failed((err["message"] as? String) ?? L("codex app-server のエラー"))))
            } else {
                h?(.success((obj["result"] as? [String: Any]) ?? [:]))
            }
            return
        }
        guard let method else { return }
        let params = (obj["params"] as? [String: Any]) ?? [:]
        if obj["id"] != nil {
            // サーバーからの問い合わせ(承認など)。訳では使わないので断る
            write(["jsonrpc": "2.0", "id": obj["id"]!, "error": ["code": -32601, "message": "not supported"]])
            return
        }
        if let tid = params["threadId"] as? String, let h = lock.withLock({ threadHandlers[tid] }) {
            h(params, method)
        }
    }

    // MARK: 使っている間は止めない

    private func begin() {
        lock.withLock {
            active += 1
            idleWork?.cancel(); idleWork = nil
        }
    }

    private func end() {
        lock.withLock {
            active -= 1
            guard active == 0 else { return }
            let w = DispatchWorkItem { [weak self] in
                guard let self, self.lock.withLock({ self.active == 0 }) else { return }
                self.stop()
            }
            idleWork = w
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.idleTimeout, execute: w)
        }
    }

    // MARK: 1 回の訳

    /// 1 回の訳(または追加の質問)を流す。指示文はスレッドの baseInstructions、本文はターンの入力
    public func run(model: String, instructions: String, input: String, imagePaths: [String]) -> AsyncThrowingStream<TranslationEvent, Error> {
        AsyncThrowingStream { continuation in
            let state = RunState()
            let task = Task {
                self.begin()
                defer { self.end() }
                do {
                    try await self.start()
                    let thread = try await self.request("thread/start", [
                        "model": model,
                        "baseInstructions": instructions,
                        "ephemeral": true,
                        "sandbox": "read-only",
                        "approvalPolicy": "never",
                        "cwd": self.workingDirectory.path,
                    ])
                    guard let tid = (thread["thread"] as? [String: Any])?["id"] as? String else {
                        throw TranslatorError.failed(L("codex のスレッドを作れませんでした"))
                    }
                    state.threadID = tid
                    let finished: Void = try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                        let once = Once()
                        self.lock.withLock {
                            self.threadHandlers[tid] = { params, method in
                                switch method {
                                case "item/agentMessage/delta":
                                    if let d = params["delta"] as? String, !d.isEmpty {
                                        state.append(d)
                                        continuation.yield(.delta(d))
                                    }
                                case "error":
                                    if params["willRetry"] as? Bool == true { break }
                                    let m = ((params["error"] as? [String: Any])?["message"] as? String) ?? L("Codex が失敗しました")
                                    state.error = m
                                case "turn/completed":
                                    let turn = params["turn"] as? [String: Any]
                                    let status = turn?["status"] as? String
                                    if status == "failed" || status == "interrupted" {
                                        let m = ((turn?["error"] as? [String: Any])?["message"] as? String) ?? state.error ?? L("Codex が失敗しました")
                                        once.run { done.resume(throwing: TranslatorError.failed(m)) }
                                    } else {
                                        once.run { done.resume() }
                                    }
                                case "qt/terminated":
                                    once.run { done.resume(throwing: TranslatorError.failed((params["message"] as? String) ?? L("codex が止まりました"))) }
                                default:
                                    break
                                }
                            }
                        }
                        // 何も終わりが来ないときの逃げ道
                        DispatchQueue.global().asyncAfter(deadline: .now() + 180) {
                            once.run { done.resume(throwing: TranslatorError.failed(L("Codex から 3 分たっても終わりが届きませんでした"))) }
                        }
                        var items: [[String: Any]] = [["type": "text", "text": input]]
                        for path in imagePaths { items.append(["type": "localImage", "path": path]) }
                        Task {
                            do {
                                let r = try await self.request("turn/start", ["threadId": tid, "input": items, "effort": "low"])
                                state.turnID = (r["turn"] as? [String: Any])?["id"] as? String
                            } catch {
                                once.run { done.resume(throwing: error) }
                            }
                        }
                    }
                    _ = finished
                    self.forget(tid)
                    let output = state.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if output.isEmpty { throw TranslatorError.failed(state.error ?? L("訳が返ってきませんでした")) }
                    continuation.yield(.completed(output))
                    continuation.finish()
                } catch {
                    if let tid = state.threadID { self.forget(tid) }
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { [weak self] reason in
                guard case .cancelled = reason else { return }
                task.cancel()
                // 途中でやめたら、codex の方のターンも止める
                if let self, let tid = state.threadID {
                    if let turn = state.turnID { self.notifyRequest("turn/interrupt", ["threadId": tid, "turnId": turn]) }
                    self.forget(tid)
                }
            }
        }
    }

    /// 返事を待たない問い合わせ
    private func notifyRequest(_ method: String, _ params: [String: Any]) {
        Task { _ = try? await self.request(method, params, timeout: 10) }
    }

    /// 終わったスレッドを手放す(app-server の中に残さない)
    private func forget(_ tid: String) {
        let had = lock.withLock { threadHandlers.removeValue(forKey: tid) != nil }
        if had { notifyRequest("thread/unsubscribe", ["threadId": tid]) }
    }

    private final class RunState: @unchecked Sendable {
        private let lock = NSLock()
        private var _text = ""
        var threadID: String? { get { lock.withLock { _threadID } } set { lock.withLock { _threadID = newValue } } }
        var turnID: String? { get { lock.withLock { _turnID } } set { lock.withLock { _turnID = newValue } } }
        var error: String? { get { lock.withLock { _error } } set { lock.withLock { _error = newValue } } }
        private var _threadID: String?
        private var _turnID: String?
        private var _error: String?
        var text: String { lock.withLock { _text } }
        func append(_ d: String) { lock.withLock { _text += d } }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func run(_ f: () -> Void) {
            let go = lock.withLock { () -> Bool in
                if done { return false }
                done = true
                return true
            }
            if go { f() }
        }
    }
}
