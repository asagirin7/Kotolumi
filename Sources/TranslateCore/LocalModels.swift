import Foundation

/// 利用者が設定で登録したローカルのモデル。製品には何も入れず、登録したものは利用者の設定にだけ残る
public struct LocalModel: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// mlx_lm.server をこのアプリが起こして動かす
        case mlx
        /// 既に動いている OpenAI 互換のサーバーにつなぐ
        case server
    }

    public var id: String
    public var name: String
    public var kind: Kind
    /// mlx: mlx_lm.server に渡すモデル(リポジトリ名かフォルダのパス)。server: サーバーに渡すモデル名(空ならサーバーの最初のもの)
    public var model: String
    /// server のときのサーバーの URL
    public var url: String
    /// 画像を読めるか(読めなければ画像だけ既定のモデルで訳す)
    public var images: Bool

    public init(id: String = String(UUID().uuidString.prefix(8)).lowercased(), name: String, kind: Kind,
                model: String, url: String = "", images: Bool = false) {
        self.id = id
        self.name = name
        self.kind = kind
        self.model = model
        self.url = url
        self.images = images
    }

    public var choiceID: String { "local:\(id)" }

    public var choice: ModelChoice {
        ModelChoice(id: choiceID, name: name, shortName: name, provider: .local, local: self, images: images)
    }

    /// 一覧に添える説明(どこで動くか)
    public var detail: String {
        switch kind {
        case .mlx: return model
        case .server: return model.isEmpty ? url : "\(url) · \(model)"
        }
    }

    /// 足りないところ(無ければ nil)
    public var problem: String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return L("表示名を入れてください") }
        switch kind {
        case .mlx:
            if model.trimmingCharacters(in: .whitespaces).isEmpty { return L("モデルのリポジトリ名かパスを入れてください") }
        case .server:
            if Self.baseURL(url) == nil { return L("URL は http:// か https:// で始めてください") }
        }
        return nil
    }

    /// 「http://127.0.0.1:1234/v1」「http://localhost:11434」などを、v1 を付ける前の URL にそろえる
    public static func baseURL(_ text: String) -> URL? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in ["/chat/completions", "/"] where s.hasSuffix(suffix) { s.removeLast(suffix.count) }
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix("/v1") { s.removeLast(3) }
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host?.isEmpty == false else { return nil }
        return url
    }
}

/// 画面で選べるモデル。claude のモデル名、codex: で始まる Codex のモデル、local: で始まる利用者が登録したモデル。
public struct ModelChoice: Hashable, Identifiable, Codable, Sendable {
    public enum Provider: String, Codable, Sendable { case claude, codex, local }

    public let id: String
    public let name: String
    public let shortName: String
    public let provider: Provider
    /// ローカルなら登録した中身
    public let local: LocalModel?

    /// claude の別名(haiku など)が今どのモデルに当たるか(CLI から取れたとき)
    public var resolved: String?
    /// 画像を読めるか
    public var supportsImages: Bool

    public init(id: String, name: String, shortName: String, provider: Provider, local: LocalModel? = nil,
                resolved: String? = nil, images: Bool? = nil) {
        self.id = id
        self.name = name
        self.shortName = shortName
        self.provider = provider
        self.local = local
        self.resolved = resolved
        self.supportsImages = images ?? (provider != .local)
    }

    public var isLocal: Bool { provider == .local }
    /// CLI に渡すモデル名
    public var cliModel: String {
        switch provider {
        case .codex: return String(id.dropFirst("codex:".count))
        default: return id
        }
    }

    /// CLI から取れなかったとき(初めて開いたときなど)の一覧。取れたら registry に差し替わる
    public static let builtIn: [ModelChoice] = [
        ModelChoice(id: "haiku", name: "Claude Haiku", shortName: "Haiku", provider: .claude),
        ModelChoice(id: "sonnet", name: "Claude Sonnet", shortName: "Sonnet", provider: .claude),
        ModelChoice(id: "opus", name: "Claude Opus", shortName: "Opus", provider: .claude),
        // Codex(ChatGPT のサブスクの codex CLI)。速くて小さいものから
        ModelChoice(id: "codex:gpt-6-luna", name: "Codex: GPT-6 Luna", shortName: "GPT-6 Luna", provider: .codex),
        ModelChoice(id: "codex:gpt-6.1-terra", name: "Codex: GPT-6.1 Terra", shortName: "GPT-6.1 Terra", provider: .codex),
        ModelChoice(id: "codex:gpt-6.1-sol", name: "Codex: GPT-6.1 Sol", shortName: "GPT-6.1 Sol", provider: .codex),
        ModelChoice(id: "codex:gpt-6-astra", name: "Codex: GPT-6 Astra", shortName: "GPT-6 Astra", provider: .codex),
    ]

    public static let defaultID = "haiku"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var registered: [ModelChoice] = []

    /// CLI から取った一覧を覚える(find が名前を引けるように)
    public static func register(_ list: [ModelChoice]) {
        lock.lock(); defer { lock.unlock() }
        registered = list
    }

    /// 取れた一覧(まだなら手で書いた一覧)
    public static var all: [ModelChoice] {
        lock.lock(); defer { lock.unlock() }
        return registered.isEmpty ? builtIn : registered
    }

    public static func find(_ id: String) -> ModelChoice {
        if let m = all.first(where: { $0.id == id }) { return m }
        if let m = builtIn.first(where: { $0.id == id }) { return m }
        if id.hasPrefix("codex:") {
            let name = String(id.dropFirst(6))
            return ModelChoice(id: id, name: "Codex: \(name)", shortName: name, provider: .codex)
        }
        // 登録が消えたローカルのモデル(訳そうとすると「登録されていません」になる)
        if id.hasPrefix("local:") { return ModelChoice(id: id, name: L("ローカル(未登録)"), shortName: L("未登録"), provider: .local) }
        return ModelChoice(id: id, name: id, shortName: id, provider: .claude)
    }

    /// 画像を訳すときに使うモデル。選んでいるモデルが画像を読めなければ fallback
    public static func forImage(selected: ModelChoice, fallback: ModelChoice) -> ModelChoice {
        selected.supportsImages ? selected : fallback
    }

    /// 選んだモデルが画像を読めないときに使うモデル。決めてあればそれ(画像を読めて、使えるとき)。
    /// 自動なら、画像を読めて使える(CLI が入っている)もののうち、ordered(左下の選択肢の並び → 残り)で上のもの
    public static func imageFallback(preferred: String?, ordered: [ModelChoice], available: (ModelChoice) -> Bool) -> ModelChoice? {
        let readable = ordered.filter(\.supportsImages)
        if let preferred, !preferred.isEmpty, let m = readable.first(where: { $0.id == preferred }), available(m) { return m }
        return readable.first(where: available)
    }
}

/// OpenAI 互換の SSE の 1 行
public enum OpenAIStreamLine: Equatable, Sendable {
    case delta(String)
    case done
    case error(String)
    case other

    public static func parse(_ line: String) -> OpenAIStreamLine {
        guard line.hasPrefix("data:") else { return .other }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" { return .done }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return .other }
        if let err = obj["error"] {
            if let e = err as? [String: Any], let m = e["message"] as? String { return .error(m) }
            return .error(String(describing: err))
        }
        guard let choices = obj["choices"] as? [[String: Any]], let first = choices.first,
              let delta = first["delta"] as? [String: Any], let content = delta["content"] as? String
        else { return .other }
        return .delta(content)
    }
}

/// mlx_lm.server を必要になったときに起こし、そのまま常駐させる。
/// 同じポートで既に動いていれば(前に起こしたもの)それを使う。
public final class MLXServer: @unchecked Sendable {
    public let executable: URL
    public let port: Int
    public let logURL: URL

    private let lock = NSLock()
    private var process: Process?
    private var startTask: Task<Void, Error>?

    public init(executable: URL, port: Int = 8723, logURL: URL) {
        self.executable = executable
        self.port = port
        self.logURL = logURL
    }

    /// 既定の置き場所(`uv tool install mlx-lm` や `pipx install mlx-lm` で入る所)。設定で変えられる
    public static let defaultExecutable = "~/.local/bin/mlx_lm.server"

    public var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }

    public func isHealthy() async -> Bool {
        var req = URLRequest(url: baseURL.appendingPathComponent("v1/models"))
        req.timeoutInterval = 1
        guard let (_, resp) = try? await URLSession.shared.data(for: req) else { return false }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }

    public var isRunningHere: Bool {
        lock.lock(); defer { lock.unlock() }
        return process?.isRunning ?? false
    }

    /// 動いていなければ起こし、応答するまで待つ
    public func ensureRunning() async throws {
        if await isHealthy() { return }
        let task: Task<Void, Error> = lock.withLock {
            if let t = startTask { return t }
            let t = Task { try await self.launchAndWait() }
            startTask = t
            return t
        }
        do {
            try await task.value
        } catch {
            lock.withLock { startTask = nil }
            throw error
        }
        lock.withLock { startTask = nil }
    }

    private func launchAndWait() async throws {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw TranslatorError.executableNotFound(executable.path)
        }
        try FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        let log = try FileHandle(forWritingTo: logURL)

        let p = Process()
        p.executableURL = executable
        p.arguments = ["--host", "127.0.0.1", "--port", String(port), "--max-tokens", "2048", "--log-level", "WARNING"]
        var env = ProcessInfo.processInfo.environment
        env["TOKENIZERS_PARALLELISM"] = "false"
        env["HF_HUB_DISABLE_TELEMETRY"] = "1"
        p.environment = env
        p.standardOutput = log
        p.standardError = log
        p.standardInput = FileHandle.nullDevice
        try p.run()
        lock.withLock { process = p }

        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            if await isHealthy() { return }
            if !p.isRunning {
                let tail = (try? String(contentsOf: logURL, encoding: .utf8)).map { String($0.suffix(600)) } ?? ""
                throw TranslatorError.failed(L("ローカルのサーバーが起動できませんでした。\n\(tail)"))
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw TranslatorError.failed(L("ローカルのサーバーが 60 秒たっても応答しません"))
    }

    /// モデルを読み込ませておく(最初の訳で読み込みを待たないように)
    public func warmUp(model: String) async {
        do {
            try await ensureRunning()
            var req = URLRequest(url: baseURL.appendingPathComponent("v1/chat/completions"))
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.timeoutInterval = 120
            req.httpBody = try JSONSerialization.data(withJSONObject: [
                "model": model, "max_tokens": 1, "stream": false,
                "messages": [["role": "user", "content": "hi"]],
            ])
            _ = try await URLSession.shared.data(for: req)
        } catch {}
    }

    /// アプリを終えるときに、自分で起こしたサーバーだけを止める
    public func stop() {
        lock.withLock {
            if let p = process, p.isRunning { p.terminate() }
            process = nil
        }
    }
}

/// OpenAI 互換のサーバー(このアプリが起こした mlx_lm.server か、利用者が動かしているサーバー)で訳す
public final class LocalTranslator: Translator, @unchecked Sendable {
    public let baseURL: URL
    /// サーバーに渡すモデル名。空ならサーバーの一覧の最初のもの
    public let model: String
    private let prepare: (@Sendable () async throws -> Void)?
    public var displayName: String { L("ローカル(\(baseURL.absoluteString))") }

    public init(baseURL: URL, model: String, prepare: (@Sendable () async throws -> Void)? = nil) {
        self.baseURL = baseURL
        self.model = model
        self.prepare = prepare
    }

    /// 登録したモデルから作る。mlx なら server を起こしてから訳す
    public static func make(for local: LocalModel, mlxServer: @autoclosure () -> MLXServer) throws -> LocalTranslator {
        switch local.kind {
        case .mlx:
            let server = mlxServer()
            return LocalTranslator(baseURL: server.baseURL, model: local.model) { try await server.ensureRunning() }
        case .server:
            guard let url = LocalModel.baseURL(local.url) else { throw TranslatorError.failed(L("サーバーの URL が読めません: \(local.url)")) }
            return LocalTranslator(baseURL: url, model: local.model)
        }
    }

    public static func body(for request: TranslationRequest, model: String) -> [String: Any] {
        [
            "model": model,
            "stream": true,
            "temperature": 0.2,
            "max_tokens": 2048,
            "messages": Prompts.messages(for: request),
        ]
    }

    /// モデル名が空のとき、サーバーの一覧(/v1/models)の最初のものを使う
    static func firstModel(at baseURL: URL) async throws -> String {
        var req = URLRequest(url: baseURL.appendingPathComponent("v1/models"))
        req.timeoutInterval = 5
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["data"] as? [[String: Any]], let id = list.first?["id"] as? String
        else { throw TranslatorError.failed(L("サーバーのモデルの一覧が読めませんでした。登録でモデル名を入れてください")) }
        return id
    }

    public func translate(_ request: TranslationRequest) -> AsyncThrowingStream<TranslationEvent, Error> {
        let baseURL = self.baseURL
        let configured = self.model
        let prepare = self.prepare
        return AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    try await prepare?()
                    let model = configured.isEmpty ? try await Self.firstModel(at: baseURL) : configured
                    var req = URLRequest(url: baseURL.appendingPathComponent("v1/chat/completions"))
                    req.httpMethod = "POST"
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.timeoutInterval = 180
                    req.httpBody = try JSONSerialization.data(withJSONObject: Self.body(for: request, model: model))
                    let (bytes, response) = try await URLSession.shared.bytes(for: req)
                    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                        throw TranslatorError.failed(L("ローカルのサーバーがエラーを返しました(\((response as? HTTPURLResponse)?.statusCode ?? -1)・モデル \(model))"))
                    }
                    var text = ""
                    loop: for try await line in bytes.lines {
                        try Task.checkCancellation()
                        switch OpenAIStreamLine.parse(line) {
                        case .delta(let s):
                            text += s
                            continuation.yield(.delta(s))
                        case .done: break loop
                        case .error(let m): throw TranslatorError.failed(m)
                        case .other: break
                        }
                    }
                    let output = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if output.isEmpty { throw TranslatorError.failed(L("訳が返ってきませんでした")) }
                    continuation.yield(.completed(output))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
