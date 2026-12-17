import XCTest
@testable import TranslateCore

final class StreamParseTests: XCTestCase {
    func testDelta() {
        let line = #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"すば"}},"session_id":"x"}"#
        XCTAssertEqual(ClaudeStreamLine.parse(line), .delta("すば"))
    }

    func testAssistantFull() {
        let line = #"{"type":"assistant","message":{"model":"claude-haiku-5-5","content":[{"type":"text","text":"こんにちは"}]}}"#
        XCTAssertEqual(ClaudeStreamLine.parse(line), .assistantText("こんにちは", synthetic: false))
    }

    func testSyntheticAuthError() {
        let line = #"{"type":"assistant","message":{"model":"<synthetic>","content":[{"type":"text","text":"Failed to authenticate: OAuth session expired"}]}}"#
        XCTAssertEqual(ClaudeStreamLine.parse(line), .assistantText("Failed to authenticate: OAuth session expired", synthetic: true))
    }

    func testResult() {
        XCTAssertEqual(ClaudeStreamLine.parse(#"{"type":"result","subtype":"success","is_error":false,"result":"訳"}"#), .result(isError: false, text: "訳"))
        XCTAssertEqual(ClaudeStreamLine.parse(#"{"type":"result","subtype":"error_during_execution","result":"x"}"#), .result(isError: true, text: "x"))
    }

    func testOther() {
        XCTAssertEqual(ClaudeStreamLine.parse(#"{"type":"system","subtype":"init"}"#), .other)
        XCTAssertEqual(ClaudeStreamLine.parse("not json"), .other)
        XCTAssertEqual(ClaudeStreamLine.parse(#"{"type":"stream_event","event":{"type":"message_start"}}"#), .other)
    }
}

final class TranslatorTests: XCTestCase {
    func testArgumentsCarryModelAndNoTools() {
        let req = TranslationRequest(text: "Hello", source: .english, target: .japanese, mode: .literal, model: "sonnet")
        let args = ClaudeCLITranslator.arguments(for: req)
        XCTAssertEqual(args[args.firstIndex(of: "--model")! + 1], "sonnet")
        XCTAssertEqual(args[args.firstIndex(of: "--tools")! + 1], "")
        XCTAssertTrue(args.contains("--include-partial-messages"))
        XCTAssertTrue(args.contains("--no-session-persistence"))
    }

    func testPromptsNameTarget() {
        let lit = TranslationRequest(text: "Hi", source: nil, target: .japanese, mode: .literal, model: "haiku")
        XCTAssertTrue(Prompts.system(for: lit).contains("Japanese"))
        var plain = lit
        plain.mode = .plain
        XCTAssertTrue(Prompts.system(for: plain).contains("bullet"))
        XCTAssertTrue(Prompts.user(for: lit).hasPrefix("<source_text>"))
    }

    func testMissingExecutableFails() async {
        let t = ClaudeCLITranslator(executable: URL(fileURLWithPath: "/nonexistent/claude"), workingDirectory: URL(fileURLWithPath: NSTemporaryDirectory()))
        let req = TranslationRequest(text: "Hi", source: nil, target: .japanese, mode: .literal, model: "haiku")
        do {
            for try await _ in t.translate(req) {}
            XCTFail("失敗するはず")
        } catch {
            XCTAssertEqual(error as? TranslatorError, .executableNotFound("/nonexistent/claude"))
        }
    }

    /// 偽の claude(stream-json を吐くスクリプト)で、流れと完了を確かめる
    func testFakeClaudeStreams() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qt-fake-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = dir.appendingPathComponent("claude")
        let body = """
        #!/bin/sh
        cat > /dev/null
        echo '{"type":"system","subtype":"init"}'
        echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"こん"}}}'
        echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"にちは"}}}'
        echo '{"type":"assistant","message":{"model":"claude-haiku-5-5","content":[{"type":"text","text":"こんにちは"}]}}'
        echo '{"type":"result","subtype":"success","is_error":false,"result":"こんにちは"}'
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let t = ClaudeCLITranslator(executable: script, workingDirectory: dir)
        let req = TranslationRequest(text: "Hello", source: .english, target: .japanese, mode: .literal, model: "haiku")
        var deltas: [String] = []
        var completed: String?
        for try await e in t.translate(req) {
            switch e {
            case .delta(let s): deltas.append(s)
            case .completed(let s): completed = s
            }
        }
        XCTAssertEqual(deltas, ["こん", "にちは"])
        XCTAssertEqual(completed, "こんにちは")
    }

    func testFakeClaudeAuthError() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qt-fake-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = dir.appendingPathComponent("claude")
        let body = """
        #!/bin/sh
        cat > /dev/null
        echo '{"type":"assistant","message":{"model":"<synthetic>","content":[{"type":"text","text":"Failed to authenticate"}]}}'
        echo '{"type":"result","subtype":"success","is_error":true,"result":"Failed to authenticate"}'
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let t = ClaudeCLITranslator(executable: script, workingDirectory: dir)
        let req = TranslationRequest(text: "Hello", source: .english, target: .japanese, mode: .literal, model: "haiku")
        do {
            for try await _ in t.translate(req) {}
            XCTFail("失敗するはず")
        } catch {
            XCTAssertEqual(error as? TranslatorError, .failed("Failed to authenticate"))
        }
    }
}

final class LanguageTests: XCTestCase {
    func testDetect() {
        XCTAssertEqual(Language.detect("The quick brown fox jumps over the lazy dog.")?.code, "en")
        XCTAssertEqual(Language.detect("これは日本語の文章です。今日は良い天気ですね。")?.code, "ja")
    }

    func testResolveTargetFlipsWhenSame() {
        XCTAssertEqual(Language.resolveTarget(source: .japanese, preferred: .japanese, fallback: .english), .english)
        XCTAssertEqual(Language.resolveTarget(source: .english, preferred: .japanese, fallback: .english), .japanese)
        XCTAssertEqual(Language.resolveTarget(source: nil, preferred: .japanese, fallback: .english), .japanese)
    }
}

final class HistoryTests: XCTestCase {
    func testPurgeDropsOlderThanSevenDays() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let day: TimeInterval = 86_400
        let entries = [
            HistoryEntry(createdAt: now.addingTimeInterval(-1 * day), sourceText: "a", sourceLanguage: "en", targetLanguage: "ja", model: "haiku"),
            HistoryEntry(createdAt: now.addingTimeInterval(-6.9 * day), sourceText: "b", sourceLanguage: "en", targetLanguage: "ja", model: "haiku"),
            HistoryEntry(createdAt: now.addingTimeInterval(-7.1 * day), sourceText: "c", sourceLanguage: "en", targetLanguage: "ja", model: "haiku"),
            HistoryEntry(createdAt: now.addingTimeInterval(-0.1 * day), sourceText: "d", sourceLanguage: "en", targetLanguage: "ja", model: "haiku"),
        ]
        XCTAssertEqual(HistoryStore.purge(entries, now: now).map(\.sourceText), ["d", "a", "b"])
    }

    func testPinnedSurvivesPurgeAndSortsFirst() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let day: TimeInterval = 86_400
        let entries = [
            HistoryEntry(createdAt: now.addingTimeInterval(-30 * day), sourceText: "old-pinned", sourceLanguage: "en", targetLanguage: "ja", model: "haiku", pinned: true),
            HistoryEntry(createdAt: now.addingTimeInterval(-8 * day), sourceText: "old", sourceLanguage: "en", targetLanguage: "ja", model: "haiku"),
            HistoryEntry(createdAt: now.addingTimeInterval(-1 * day), sourceText: "new", sourceLanguage: "en", targetLanguage: "ja", model: "haiku"),
        ]
        let kept = HistoryStore.purge(entries, now: now)
        XCTAssertEqual(kept.map(\.sourceText), ["new", "old-pinned"])
        XCTAssertEqual(HistoryStore.displayOrder(kept).map(\.sourceText), ["old-pinned", "new"])
    }

    func testRetentionChoices() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let day: TimeInterval = 86_400
        let entries = [
            HistoryEntry(createdAt: now.addingTimeInterval(-0.5 * day), sourceText: "today", sourceLanguage: "en", targetLanguage: "ja", model: "haiku"),
            HistoryEntry(createdAt: now.addingTimeInterval(-3 * day), sourceText: "3d", sourceLanguage: "en", targetLanguage: "ja", model: "haiku"),
            HistoryEntry(createdAt: now.addingTimeInterval(-20 * day), sourceText: "20d", sourceLanguage: "en", targetLanguage: "ja", model: "haiku"),
            HistoryEntry(createdAt: now.addingTimeInterval(-60 * day), sourceText: "60d", sourceLanguage: "en", targetLanguage: "ja", model: "haiku"),
            HistoryEntry(createdAt: now.addingTimeInterval(-400 * day), sourceText: "400d", sourceLanguage: "en", targetLanguage: "ja", model: "haiku"),
            HistoryEntry(createdAt: now.addingTimeInterval(-500 * day), sourceText: "pin", sourceLanguage: "en", targetLanguage: "ja", model: "haiku", pinned: true),
        ]
        func kept(_ r: HistoryRetention) -> [String] { HistoryStore.purge(entries, now: now, retention: r).map(\.sourceText) }
        XCTAssertEqual(kept(.oneDay), ["today", "pin"])
        XCTAssertEqual(kept(.sevenDays), ["today", "3d", "pin"])
        XCTAssertEqual(kept(.thirtyDays), ["today", "3d", "20d", "pin"])
        XCTAssertEqual(kept(.ninetyDays), ["today", "3d", "20d", "60d", "pin"])
        XCTAssertEqual(kept(.forever), ["today", "3d", "20d", "60d", "400d", "pin"])
        // 「残さない」は窓を閉じるまで手元に置き、ファイルにはピン留めだけ書く
        XCTAssertEqual(kept(.session).count, 6)
        XCTAssertEqual(HistoryStore.persisted(entries, retention: .session).map(\.sourceText), ["pin"])
        XCTAssertEqual(HistoryStore.persisted(entries, retention: .sevenDays).count, 6)
        XCTAssertEqual(HistoryStore.removalCount(entries, now: now, retention: .oneDay), 4)
        XCTAssertEqual(HistoryStore.removalCount(entries, now: now, retention: .forever), 0)
        XCTAssertEqual(HistoryRetention.default, .sevenDays)
    }

    func testDecodesOldFileWithoutPinned() throws {
        let json = #"[{"id":"6F1C1E3A-1111-2222-3333-444455556666","createdAt":"2026-12-16T00:00:00Z","sourceText":"a","sourceLanguage":"en","targetLanguage":"ja","model":"haiku","outputs":{}}]"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let e = try decoder.decode([HistoryEntry].self, from: Data(json.utf8))
        XCTAssertEqual(e.first?.pinned, false)
    }

    func testSaveAndLoadRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qt-history-\(UUID().uuidString).json")
        let store = HistoryStore(fileURL: url)
        let old = HistoryEntry(createdAt: Date().addingTimeInterval(-8 * 86_400), sourceText: "old", sourceLanguage: "en", targetLanguage: "ja", model: "haiku")
        let fresh = HistoryEntry(sourceText: "line1\nline2", sourceLanguage: "en", targetLanguage: "ja", model: "haiku", outputs: ["literal": "訳"])
        try store.save([old, fresh])
        let loaded = store.load()
        XCTAssertEqual(loaded.map(\.sourceText), ["line1\nline2"])
        XCTAssertEqual(loaded.first?.output(.literal), "訳")
        XCTAssertEqual(loaded.first?.title, "line1")
    }
}

final class LocalMLXTests: XCTestCase {
    func testSSEParse() {
        XCTAssertEqual(OpenAIStreamLine.parse(#"data: {"choices":[{"index":0,"delta":{"role":"assistant","content":"図"}}]}"#), .delta("図"))
        XCTAssertEqual(OpenAIStreamLine.parse("data: [DONE]"), .done)
        XCTAssertEqual(OpenAIStreamLine.parse(": keepalive 17/35"), .other)
        XCTAssertEqual(OpenAIStreamLine.parse(""), .other)
        XCTAssertEqual(OpenAIStreamLine.parse(#"data: {"error":{"message":"boom"}}"#), .error("boom"))
    }

    func testModelChoices() {
        XCTAssertEqual(ModelChoice.find("haiku").isLocal, false)
        let mine = LocalModel(id: "abc", name: "手元", kind: .mlx, model: "~/models/m")
        ModelChoice.register([mine.choice])
        defer { ModelChoice.register([]) }
        XCTAssertEqual(ModelChoice.find("local:abc").local, mine)
        XCTAssertEqual(ModelChoice.find("local:abc").shortName, "手元")
        XCTAssertFalse(ModelChoice.find("local:abc").supportsImages)
        // 登録が消えたものは名前を出さず、中身も持たない
        XCTAssertNil(ModelChoice.find("local:gone").local)
        XCTAssertTrue(ModelChoice.find("local:gone").isLocal)
        // 製品に組み込みのローカルモデルは無い
        XCTAssertFalse(ModelChoice.builtIn.contains(where: \.isLocal))
        let req = TranslationRequest(text: "Hi", source: .english, target: .japanese, mode: .plain, model: "local:abc")
        let body = LocalTranslator.body(for: req, model: "r")
        XCTAssertEqual(body["model"] as? String, "r")
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual((body["messages"] as? [[String: String]])?.count, 2)
    }

    func testLocalModelValidation() {
        XCTAssertEqual(LocalModel.baseURL("http://127.0.0.1:1234/v1")?.absoluteString, "http://127.0.0.1:1234")
        XCTAssertEqual(LocalModel.baseURL(" http://localhost:11434/ ")?.absoluteString, "http://localhost:11434")
        XCTAssertEqual(LocalModel.baseURL("http://h:1/v1/chat/completions")?.absoluteString, "http://h:1")
        XCTAssertNil(LocalModel.baseURL("localhost:1234"))
        XCTAssertNil(LocalModel.baseURL(""))
        XCTAssertNil(LocalModel(name: "a", kind: .mlx, model: "org/m").problem)
        XCTAssertNotNil(LocalModel(name: "", kind: .mlx, model: "org/m").problem)
        XCTAssertNotNil(LocalModel(name: "a", kind: .mlx, model: " ").problem)
        XCTAssertNil(LocalModel(name: "a", kind: .server, model: "", url: "http://127.0.0.1:1234/v1").problem)
        XCTAssertNotNil(LocalModel(name: "a", kind: .server, model: "", url: "ftp://x").problem)
        let srv = LocalModel(name: "s", kind: .server, model: "", url: "http://127.0.0.1:1234/v1", images: true)
        XCTAssertTrue(srv.choice.supportsImages)
        XCTAssertEqual(srv.detail, "http://127.0.0.1:1234/v1")
        // 設定に残す形で行き来できる
        let data = try! JSONEncoder().encode([srv])
        XCTAssertEqual(try! JSONDecoder().decode([LocalModel].self, from: data), [srv])
    }
}

final class MarkdownBlockTests: XCTestCase {
    func testShape() {
        let md = """
        導入の文です。
        2 行目。

        ### 見出し
        - **要点。** 説明
        - 二つ目
        1. 番号付き

        **太字だけの行**
        """
        XCTAssertEqual(MarkdownBlock.parse(md), [
            .paragraph("導入の文です。\n2 行目。"),
            .heading(level: 3, text: "見出し"),
            .bullet(text: "**要点。** 説明", marker: nil, indent: 0),
            .bullet(text: "二つ目", marker: nil, indent: 0),
            .bullet(text: "番号付き", marker: "1.", indent: 0),
            .heading(level: 3, text: "太字だけの行"),
        ])
    }

    func testStreamingClosesBold() {
        XCTAssertEqual(MarkdownBlock.parse("- **ひな形"), [.bullet(text: "**ひな形**", marker: nil, indent: 0)])
        XCTAssertEqual(MarkdownBlock.parse("### "), [.paragraph("###")])
        XCTAssertEqual(MarkdownBlock.parse("```\ncode"), [.code("code")])
    }

    func testPlainTextStaysParagraphs() {
        XCTAssertEqual(MarkdownBlock.parse("一段落目。\n\n二段落目。"), [.paragraph("一段落目。"), .paragraph("二段落目。")])
    }

    // MARK: Codex・画像

    func testCodexStreamLine() {
        XCTAssertEqual(CodexStreamLine.parse(#"{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"こんにちは"}}"#), .message("こんにちは"))
        XCTAssertEqual(CodexStreamLine.parse(#"{"type":"item.completed","item":{"id":"item_1","type":"reasoning","text":"x"}}"#), .other)
        XCTAssertEqual(CodexStreamLine.parse(#"{"type":"turn.failed","error":{"message":"bad"}}"#), .failed("bad"))
        XCTAssertEqual(CodexStreamLine.parse("not json"), .other)
    }

    func testCodexArguments() {
        let req = TranslationRequest(text: "hi", source: nil, target: .named("ja"), mode: .literal, model: "codex:gpt-6-luna", imagePath: "/tmp/a.png")
        let args = CodexCLITranslator.arguments(for: req, model: ModelChoice.find(req.model).cliModel)
        XCTAssertEqual(args.first, "exec")
        XCTAssertTrue(args.contains("gpt-6-luna"))
        XCTAssertTrue(args.contains("--ignore-user-config"))
        XCTAssertEqual(args.last, "-")
        let i = args.firstIndex(of: "--image")!
        XCTAssertEqual(args[i + 1], "/tmp/a.png")
        XCTAssertTrue(args[i + 2].hasPrefix("--"), "画像の後ろにはオプションを挟む")
        XCTAssertEqual(CodexCLITranslator.tomlString("a\"b\nc\\"), #""a\"b\nc\\""#)
        XCTAssertFalse(args.contains { $0.hasPrefix("base_instructions") }, "codex 0.178 は base_instructions を受けない")
        XCTAssertTrue(args.contains("model_instructions_file=\"/dev/null\""))
    }

    func testModelForImage() {
        let textOnly = LocalModel(id: "t", name: "t", kind: .mlx, model: "m").choice
        let reads = LocalModel(id: "v", name: "v", kind: .mlx, model: "m", images: true).choice
        let haiku = ModelChoice.find("haiku"), luna = ModelChoice.find("codex:gpt-6-luna")
        XCTAssertEqual(ModelChoice.forImage(selected: textOnly, fallback: haiku).id, "haiku")
        XCTAssertEqual(ModelChoice.forImage(selected: reads, fallback: haiku).id, "local:v")
        XCTAssertEqual(ModelChoice.forImage(selected: luna, fallback: haiku).id, "codex:gpt-6-luna")
        let textCodex = ModelChoice(id: "codex:mini", name: "m", shortName: "m", provider: .codex, images: false)
        let order = [textOnly, haiku, textCodex, luna, reads]
        // 自動: 使えるもの(CLI が入っている)のうち上のもの。codex だけの人は codex に回る
        XCTAssertEqual(ModelChoice.imageFallback(preferred: nil, ordered: order, available: { _ in true })?.id, "haiku")
        XCTAssertEqual(ModelChoice.imageFallback(preferred: nil, ordered: order, available: { $0.provider != .claude })?.id, "codex:gpt-6-luna")
        XCTAssertEqual(ModelChoice.imageFallback(preferred: "", ordered: order, available: { $0.provider == .local })?.id, "local:v")
        // 決めてあればそれ。画像を読めない・使えないものは決めてあっても飛ばす
        XCTAssertEqual(ModelChoice.imageFallback(preferred: "local:v", ordered: order, available: { _ in true })?.id, "local:v")
        XCTAssertEqual(ModelChoice.imageFallback(preferred: "codex:mini", ordered: order, available: { _ in true })?.id, "haiku")
        XCTAssertEqual(ModelChoice.imageFallback(preferred: "haiku", ordered: order, available: { $0.provider != .claude })?.id, "codex:gpt-6-luna")
        XCTAssertNil(ModelChoice.imageFallback(preferred: nil, ordered: [textOnly], available: { _ in true }))
        XCTAssertEqual(ModelChoice.find("codex:gpt-9").provider, .codex)
    }

    func testClaudeImagePayload() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let img = dir.appendingPathComponent("a.jpg")
        try Data([1, 2, 3]).write(to: img)
        let req = TranslationRequest(text: "", source: nil, target: .named("ja"), mode: .literal, model: "haiku", imagePath: img.path)
        XCTAssertEqual(ClaudeCLITranslator.arguments(for: req).prefix(2), ["--input-format", "stream-json"])
        let data = try ClaudeCLITranslator.stdinPayload(for: req)
        XCTAssertEqual(data.last, 0x0A)
        let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let content = (obj["message"] as! [String: Any])["content"] as! [[String: Any]]
        let source = content[0]["source"] as! [String: Any]
        XCTAssertEqual(source["media_type"] as? String, "image/jpeg")
        XCTAssertEqual(source["data"] as? String, Data([1, 2, 3]).base64EncodedString())
        XCTAssertTrue(Prompts.system(for: req).contains("attached image"))
    }

    func testOrphanImagesRemoved() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = HistoryStore(fileURL: dir.appendingPathComponent("history.json"))
        try FileManager.default.createDirectory(at: store.imagesDirectory, withIntermediateDirectories: true)
        try Data([0]).write(to: store.imageURL("keep.jpg"))
        try Data([0]).write(to: store.imageURL("gone.jpg"))
        let e = HistoryEntry(sourceText: "", sourceLanguage: nil, targetLanguage: "ja", model: "haiku", imageFile: "keep.jpg")
        XCTAssertEqual(store.removeOrphanImages(keeping: [e]), ["gone.jpg"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.imageURL("keep.jpg").path))
        // 7 日たって履歴から消えたら画像も消える
        let old = HistoryEntry(createdAt: Date().addingTimeInterval(-8 * 86400), sourceText: "", sourceLanguage: nil, targetLanguage: "ja", model: "haiku", imageFile: "keep.jpg")
        let kept = HistoryStore.purge([old])
        XCTAssertTrue(kept.isEmpty)
        store.removeOrphanImages(keeping: kept)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.imageURL("keep.jpg").path))
    }

    func testMultipleImagesWithNote() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let a = dir.appendingPathComponent("a.jpg"), b = dir.appendingPathComponent("b.png")
        try Data([1]).write(to: a)
        try Data([2]).write(to: b)
        let req = TranslationRequest(text: "  表の 2 列目だけ  ", source: nil, target: .named("ja"), mode: .literal, model: "haiku", imagePaths: [a.path, b.path])
        XCTAssertEqual(req.note, "表の 2 列目だけ")
        let obj = try JSONSerialization.jsonObject(with: ClaudeCLITranslator.stdinPayload(for: req)) as! [String: Any]
        let content = (obj["message"] as! [String: Any])["content"] as! [[String: Any]]
        XCTAssertEqual(content.count, 3, "画像 2 枚 + 文")
        XCTAssertEqual((content[1]["source"] as! [String: Any])["media_type"] as? String, "image/png")
        let text = content[2]["text"] as! String
        XCTAssertTrue(text.contains("attached images"))
        XCTAssertTrue(text.contains("<note>\n表の 2 列目だけ\n</note>"))
        XCTAssertTrue(Prompts.system(for: req).contains("2 attached images"))
        XCTAssertTrue(Prompts.system(for: req).contains("<note>"))
        // 補足が無ければ note の話は出さない
        let plain = TranslationRequest(text: "", source: nil, target: .named("ja"), mode: .literal, model: "haiku", imagePaths: [a.path])
        XCTAssertNil(plain.note)
        XCTAssertFalse(Prompts.system(for: plain).contains("<note>"))
        XCTAssertFalse(Prompts.user(for: plain).contains("<note>"))
        // 文字だけのときは補足として扱わない
        XCTAssertNil(TranslationRequest(text: "hello", source: nil, target: .named("ja"), mode: .literal, model: "haiku").note)
        // codex には --image を枚数ぶん
        let codex = CodexCLITranslator.arguments(for: req, model: "gpt-6-luna")
        XCTAssertEqual(codex.filter { $0 == "--image" }.count, 2)
    }

    func testHistoryReadsOldSingleImage() throws {
        let old = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","createdAt":"2026-12-16T00:00:00Z","sourceText":"","targetLanguage":"ja","model":"haiku","outputs":{},"pinned":false,"imageFile":"x.jpg"}]"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entries = try decoder.decode([HistoryEntry].self, from: Data(old.utf8))
        XCTAssertEqual(entries[0].imageFiles, ["x.jpg"])
        XCTAssertTrue(entries[0].isImage)
        // 書き直すと imageFiles で残る
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var multi = entries[0]
        multi.imageFiles = ["a.jpg", "b.jpg"]
        let again = try decoder.decode([HistoryEntry].self, from: encoder.encode([multi]))
        XCTAssertEqual(again[0].imageFiles, ["a.jpg", "b.jpg"])
        let text = try decoder.decode([HistoryEntry].self, from: encoder.encode([HistoryEntry(sourceText: "hi", sourceLanguage: "en", targetLanguage: "ja", model: "haiku")]))
        XCTAssertFalse(text[0].isImage)
    }
}

final class ModelCatalogTests: XCTestCase {
    func testParseClaudeSkipsDefaultAndUsesVersionedName() {
        let list = ModelCatalog.parseClaude([
            ["value": "default", "resolvedModel": "claude-opus-5-5", "displayName": "Default (recommended)", "description": "Use the default model"],
            ["value": "haiku", "resolvedModel": "claude-haiku-5-5", "displayName": "Haiku", "description": "Haiku 5.5 · Fastest for quick answers · $0.10/$0.50 per Mtok"],
            ["value": "fable", "resolvedModel": "claude-fable-5-2", "displayName": "Fable", "description": "Fable 5.2 · Most capable"],
        ])
        XCTAssertEqual(list.map(\.id), ["haiku", "fable"])
        XCTAssertEqual(list[0].shortName, "Haiku 5.5")
        XCTAssertEqual(list[0].name, "Claude Haiku 5.5")
        XCTAssertEqual(list[0].resolved, "claude-haiku-5-5")
        XCTAssertEqual(list[0].cliModel, "haiku")
    }

    func testParseCodexHidesHiddenAndKeepsOrder() {
        let list = ModelCatalog.parseCodex([
            ["id": "gpt-6.3-astra", "model": "gpt-6.3-astra", "displayName": "GPT-6.3-Astra", "hidden": false, "inputModalities": ["text", "image"]],
            ["id": "gpt-reserve", "model": "gpt-reserve", "displayName": "GPT-Reserve", "hidden": true],
            ["id": "gpt-6.1-terra", "model": "gpt-6.1-terra", "displayName": "GPT-6.1 Terra", "hidden": false, "inputModalities": ["text"]],
        ])
        XCTAssertEqual(list.map(\.id), ["codex:gpt-6.3-astra", "codex:gpt-6.1-terra"])
        XCTAssertEqual(list[0].shortName, "GPT-6.3 Astra")
        XCTAssertEqual(list[0].cliModel, "gpt-6.3-astra")
        XCTAssertFalse(list[1].supportsImages)
    }

    func testDefaultEnabledPicksFewNewest() {
        let all = ModelCatalog.parseClaude([
            ["value": "opus", "description": "Opus 5.5 · x"], ["value": "fable", "description": "Fable 5.2 · x"],
            ["value": "sonnet", "description": "Sonnet 5.5 · x"], ["value": "haiku", "description": "Haiku 5.5 · x"],
        ]) + ModelCatalog.parseCodex((1...5).map { ["model": "m\($0)", "displayName": "M\($0)"] }) + [LocalModel(id: "x", name: "x", kind: .mlx, model: "m").choice]
        XCTAssertEqual(ModelCatalog.defaultEnabled(all), ["haiku", "sonnet", "opus", "codex:m1", "codex:m2", "codex:m3", "local:x"])
    }

    func testFindUsesRegisteredCatalog() {
        ModelChoice.register(ModelCatalog.parseClaude([["value": "fable", "description": "Fable 5.2 · x"]]))
        defer { ModelChoice.register([]) }
        XCTAssertEqual(ModelChoice.find("fable").shortName, "Fable 5.2")
        XCTAssertEqual(ModelChoice.find("codex:gpt-9").cliModel, "gpt-9")
    }
}

final class FollowUpTests: XCTestCase {
    private func request() -> TranslationRequest {
        var r = TranslationRequest(text: "Hello world", source: .named("en"), target: .named("ja"), mode: .literal, model: "haiku")
        r.followUp = FollowUpContext(outputs: ["literal": "こんにちは世界", "plain": "あいさつ"],
                                     turns: [.init(question: "Q1", answer: "A1")], question: "Q2")
        return r
    }

    func testFollowUpPromptCarriesContextAndTurns() {
        let r = request()
        XCTAssertTrue(Prompts.system(for: r).contains("help the user understand"))
        let u = Prompts.user(for: r)
        XCTAssertTrue(u.contains("<source_text>\nHello world\n</source_text>"))
        XCTAssertTrue(u.contains("<translation>\nこんにちは世界\n</translation>"))
        XCTAssertTrue(u.contains("<plain_explanation>\nあいさつ\n</plain_explanation>"))
        XCTAssertTrue(u.contains("<user>\nQ1\n</user>\n<assistant>\nA1\n</assistant>"))
        XCTAssertTrue(u.hasSuffix("New question:\nQ2"))
    }

    func testFollowUpMessagesAlternate() {
        let m = Prompts.messages(for: request())
        XCTAssertEqual(m.map { $0["role"]! }, ["system", "user", "assistant", "user"])
        XCTAssertTrue(m[1]["content"]!.hasSuffix("Question:\nQ1"))
        XCTAssertEqual(m[3]["content"], "Q2")
    }

    func testHistoryKeepsFollowUps() throws {
        var e = HistoryEntry(sourceText: "x", sourceLanguage: "en", targetLanguage: "ja", model: "haiku")
        e.followUps = [FollowUp(question: "q", answer: "a", model: "haiku")]
        let back = try JSONDecoder().decode(HistoryEntry.self, from: JSONEncoder().encode(e))
        XCTAssertEqual(back.followUps, e.followUps)
    }
}

final class SameSourceTests: XCTestCase {
    func testFindSameIgnoresSurroundingWhitespaceAndModel() {
        let a = HistoryEntry(sourceText: "Hello world", sourceLanguage: "en", targetLanguage: "ja", model: "codex:gpt-6-luna")
        let b = HistoryEntry(sourceText: "Hello world", sourceLanguage: "en", targetLanguage: "fr", model: "haiku")
        XCTAssertEqual(HistoryStore.findSame([b, a], text: "  Hello world\n\n", target: "ja")?.id, a.id)
        XCTAssertNil(HistoryStore.findSame([a], text: "Hello  world", target: "ja"), "中の空白の違いは別の文")
        XCTAssertNil(HistoryStore.findSame([a], text: "Hello world", target: "de"))
    }

    func testImageHashAndFindSameImage() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let x = dir.appendingPathComponent("x.png"), y = dir.appendingPathComponent("y.png"), z = dir.appendingPathComponent("z.png")
        try Data([1, 2, 3]).write(to: x); try Data([1, 2, 3]).write(to: y); try Data([9]).write(to: z)
        let hx = HistoryStore.imageHash(of: [x]), hy = HistoryStore.imageHash(of: [y])
        XCTAssertNotNil(hx); XCTAssertEqual(hx, hy, "名前が違っても中身が同じなら同じ")
        XCTAssertNotEqual(hx, HistoryStore.imageHash(of: [z]))
        var e = HistoryEntry(sourceText: "", sourceLanguage: nil, targetLanguage: "ja", model: "haiku", imageFiles: ["a.jpg"])
        e.imageHash = hx
        XCTAssertEqual(HistoryStore.findSameImage([e], hash: hy!, note: " ", target: "ja")?.id, e.id)
        XCTAssertNil(HistoryStore.findSameImage([e], hash: hy!, note: "見出しだけ", target: "ja"), "補足が違えば別")
    }
}

final class HistorySectionTests: XCTestCase {
    func testSectionsByDay() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // 2026-12-17 05:00 JST(木)
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 5))!
        func e(_ hoursAgo: Double, pinned: Bool = false) -> HistoryEntry {
            HistoryEntry(createdAt: now.addingTimeInterval(-hoursAgo * 3600), sourceText: "t\(hoursAgo)", sourceLanguage: nil, targetLanguage: "ja", model: "haiku", pinned: pinned)
        }
        let entries = [e(1), e(4), e(6), e(30), e(60, pinned: true), e(55), e(400)]
        let s = HistoryStore.sections(entries, now: now, calendar: cal)
        XCTAssertEqual(s.map(\.title), ["ピン留め", "今日", "昨日", "12月15日(火)", "12月14日(月)", "11月30日(月)"])
        XCTAssertEqual(s.map(\.entries.count), [1, 2, 1, 1, 1, 1])
        XCTAssertEqual(s[1].entries.map(\.sourceText), ["t1.0", "t4.0"], "新しい順")
        // 年が違えば年も付ける
        let old = cal.date(from: DateComponents(year: 2025, month: 12, day: 31))!
        XCTAssertEqual(HistoryStore.dayTitle(old, today: cal.startOfDay(for: now), calendar: cal), "2025年12月31日(水)")
    }
}

final class InlineMarkdownTests: XCTestCase {
    func testBoldNextToJapanesePunctuation() {
        // CommonMark では太字にならない並び(記号の直後の ** と、その後ろに続く日本語)
        let spans = InlineMarkdown.parse("**「どこが増えたかはすぐ分かるが、消してよいかは分からない」**と")
        XCTAssertEqual(spans, [InlineSpan(text: "「どこが増えたかはすぐ分かるが、消してよいかは分からない」", bold: true), InlineSpan(text: "と")])
        XCTAssertEqual(InlineMarkdown.parse("これは**重要**です"), [InlineSpan(text: "これは"), InlineSpan(text: "重要", bold: true), InlineSpan(text: "です")])
    }

    func testOtherInline() {
        XCTAssertEqual(InlineMarkdown.parse("`a**b` と *斜体* と ~~消し~~"), [
            InlineSpan(text: "a**b", code: true), InlineSpan(text: " と "), InlineSpan(text: "斜体", italic: true),
            InlineSpan(text: " と "), InlineSpan(text: "消し", strike: true),
        ])
        XCTAssertEqual(InlineMarkdown.parse("2 * 3 = 6"), [InlineSpan(text: "2 * 3 = 6")], "掛け算の * は斜体にしない")
        XCTAssertEqual(InlineMarkdown.parse("閉じない **太"), [InlineSpan(text: "閉じない **太")])
        XCTAssertEqual(InlineMarkdown.parse("[資料](https://example.com)を見る"), [
            InlineSpan(text: "資料", link: "https://example.com"), InlineSpan(text: "を見る"),
        ])
        XCTAssertEqual(InlineMarkdown.parse("\\*そのまま\\*"), [InlineSpan(text: "*そのまま*")])
    }
}

final class QuoteBlockTests: XCTestCase {
    func testQuote() {
        XCTAssertEqual(MarkdownBlock.parse("前の文。\n> 引用 1\n> 引用 2\n後の文。"),
                       [.paragraph("前の文。"), .quote("引用 1\n引用 2"), .paragraph("後の文。")])
    }
}

final class SendKeyTests: XCTestCase {
    private func act(_ s: SendKeyStyle, cmd: Bool = false, shift: Bool = false, opt: Bool = false, ctrl: Bool = false, ime: Bool = false) -> ReturnKeyAction {
        ReturnKeyRouter.action(style: s, command: cmd, shift: shift, option: opt, control: ctrl, composing: ime)
    }

    func testCommandReturnStyle() {
        XCTAssertEqual(act(.commandReturn, cmd: true), .send)
        XCTAssertEqual(act(.commandReturn), .newline)
        XCTAssertEqual(act(.commandReturn, shift: true), .newline)
        XCTAssertEqual(act(.commandReturn, cmd: true, shift: true), .newline)
    }

    func testReturnStyle() {
        XCTAssertEqual(act(.returnKey), .send)
        XCTAssertEqual(act(.returnKey, cmd: true), .newline)
        XCTAssertEqual(act(.returnKey, shift: true), .newline)
        XCTAssertEqual(act(.returnKey, cmd: true, shift: true), .newline)
    }

    func testComposingNeverSends() {
        for s in SendKeyStyle.allCases {
            for cmd in [false, true] {
                for shift in [false, true] {
                    XCTAssertEqual(act(s, cmd: cmd, shift: shift, ime: true), .system, "\(s) cmd=\(cmd) shift=\(shift)")
                }
            }
        }
    }

    func testOptionAndControlAreLeftToTheTextView() {
        for s in SendKeyStyle.allCases {
            XCTAssertEqual(act(s, opt: true), .system)
            XCTAssertEqual(act(s, ctrl: true), .system)
        }
        XCTAssertEqual(SendKeyStyle.commandReturn.symbol, "⌘↩")
        XCTAssertEqual(SendKeyStyle.returnKey.symbol, "↩")
    }
}
