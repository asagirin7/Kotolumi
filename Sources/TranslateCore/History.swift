import CryptoKit
import Foundation

public struct HistoryEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var sourceText: String
    public var sourceLanguage: String?
    public var targetLanguage: String
    public var model: String
    /// TranslationMode.rawValue → 訳
    public var outputs: [String: String]
    /// ピン留め。履歴を残す期間が過ぎても消さず、消せない
    public var pinned: Bool
    /// 画像を訳したときの画像(履歴の images の中のファイル名。小さくしたもの。並べた順)。
    /// 画像のとき sourceText は添えた補足(空でよい)
    public var imageFiles: [String]
    /// 訳の後に続けた質問と答え(古い順)
    public var followUps: [FollowUp] = []
    /// 画像の中身のハッシュ(同じ画像をもう一度訳そうとしたら、この履歴を出す)
    public var imageHash: String?

    public init(id: UUID = UUID(), createdAt: Date = Date(), sourceText: String, sourceLanguage: String?, targetLanguage: String, model: String, outputs: [String: String] = [:], pinned: Bool = false, imageFile: String? = nil, imageFiles: [String] = []) {
        self.id = id
        self.createdAt = createdAt
        self.sourceText = sourceText
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.model = model
        self.outputs = outputs
        self.pinned = pinned
        self.imageFiles = imageFiles + (imageFile.map { [$0] } ?? [])
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        sourceText = try c.decode(String.self, forKey: .sourceText)
        sourceLanguage = try c.decodeIfPresent(String.self, forKey: .sourceLanguage)
        targetLanguage = try c.decode(String.self, forKey: .targetLanguage)
        model = try c.decode(String.self, forKey: .model)
        outputs = try c.decodeIfPresent([String: String].self, forKey: .outputs) ?? [:]
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        // 前の版は 1 枚だけ imageFile に持っていた
        let old = try c.decodeIfPresent(String.self, forKey: .imageFile)
        imageFiles = try c.decodeIfPresent([String].self, forKey: .imageFiles) ?? (old.map { [$0] } ?? [])
        followUps = try c.decodeIfPresent([FollowUp].self, forKey: .followUps) ?? []
        imageHash = try c.decodeIfPresent(String.self, forKey: .imageHash)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(sourceText, forKey: .sourceText)
        try c.encodeIfPresent(sourceLanguage, forKey: .sourceLanguage)
        try c.encode(targetLanguage, forKey: .targetLanguage)
        try c.encode(model, forKey: .model)
        try c.encode(outputs, forKey: .outputs)
        try c.encode(pinned, forKey: .pinned)
        if !imageFiles.isEmpty { try c.encode(imageFiles, forKey: .imageFiles) }
        if !followUps.isEmpty { try c.encode(followUps, forKey: .followUps) }
        try c.encodeIfPresent(imageHash, forKey: .imageHash)
    }

    private enum CodingKeys: String, CodingKey {
        case id, createdAt, sourceText, sourceLanguage, targetLanguage, model, outputs, pinned, imageFile, imageFiles, followUps, imageHash
    }

    public var isImage: Bool { !imageFiles.isEmpty }

    public func output(_ mode: TranslationMode) -> String? { outputs[mode.rawValue] }

    /// 履歴の列に出す 1 行。画像なら訳の 1 行目
    public var title: String {
        if isImage {
            let literal = output(.literal) ?? ""
            let text = literal.isEmpty ? (ImageOverlayData.decode(output(.overlay))?.translatedText ?? "") : literal
            // モデルがコードブロックの印(```)で囲んで返すことがあるので、その行は題にしない
            let first = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty && !$0.hasPrefix("```") }
            return first ?? L("画像の翻訳")
        }
        return sourceText.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? sourceText
    }
}

/// 訳の後の追加の質問 1 つと、その答え
public struct FollowUp: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var question: String
    public var answer: String
    public var model: String

    public init(id: UUID = UUID(), createdAt: Date = Date(), question: String, answer: String = "", model: String) {
        self.id = id
        self.createdAt = createdAt
        self.question = question
        self.answer = answer
        self.model = model
    }
}

/// 履歴を残す期間(設定で選ぶ)。ピン留めはどの期間でも消さない
public enum HistoryRetention: String, CaseIterable, Identifiable, Sendable {
    case oneDay = "1d", sevenDays = "7d", thirtyDays = "30d", ninetyDays = "90d", forever, session

    public var id: String { rawValue }
    public static let `default`: HistoryRetention = .sevenDays

    public var title: String {
        switch self {
        case .oneDay: return L("1 日")
        case .sevenDays: return L("7 日")
        case .thirtyDays: return L("30 日")
        case .ninetyDays: return L("90 日")
        case .forever: return L("無期限")
        case .session: return L("残さない")
        }
    }

    /// 残す長さ。無期限と「残さない」(窓を閉じるまで手元に置くだけ)は nil
    public var interval: TimeInterval? {
        let day: TimeInterval = 86_400
        switch self {
        case .oneDay: return day
        case .sevenDays: return 7 * day
        case .thirtyDays: return 30 * day
        case .ninetyDays: return 90 * day
        case .forever, .session: return nil
        }
    }

    /// ファイルに書くか(「残さない」はピン留めだけを書く)
    public var persists: Bool { self != .session }
}

/// 履歴を JSON 1 つに置く。残す期間より古いものは purge で消す。
public final class HistoryStore: @unchecked Sendable {
    public static let maxEntries = 500

    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // 初回の流れを試す版(bundle id が .setuptest で終わる)は、本物の履歴と分ける
        let folder = (Bundle.main.bundleIdentifier ?? "").hasSuffix(".setuptest") ? "Kotolumi Setup Test" : "Kotolumi"
        return base.appendingPathComponent(folder, isDirectory: true).appendingPathComponent("history.json")
    }

    public func load(now: Date = Date(), retention: HistoryRetention = .default) -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entries = (try? decoder.decode([HistoryEntry].self, from: data)) ?? []
        return Self.purge(entries, now: now, retention: retention)
    }

    /// 画像を置く場所(history.json の隣)
    public var imagesDirectory: URL { fileURL.deletingLastPathComponent().appendingPathComponent("images", isDirectory: true) }

    public func imageURL(_ name: String) -> URL { imagesDirectory.appendingPathComponent(name) }

    /// 履歴から外れた画像を消す(履歴と一緒に消えるように、保存のたびに呼ぶ)
    @discardableResult
    public func removeOrphanImages(keeping entries: [HistoryEntry]) -> [String] {
        let keep = Set(entries.flatMap(\.imageFiles))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: imagesDirectory.path)) ?? []
        var removed: [String] = []
        for f in files where !keep.contains(f) {
            try? FileManager.default.removeItem(at: imagesDirectory.appendingPathComponent(f))
            removed.append(f)
        }
        return removed
    }

    public func save(_ entries: [HistoryEntry]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(entries).write(to: fileURL, options: .atomic)
    }

    /// 新しい順に並べ、残す期間より古いものと maxEntries を超えた分を落とす。ピン留めは残す。
    /// 無期限は数でも落とさない
    public static func purge(_ entries: [HistoryEntry], now: Date = Date(), retention: HistoryRetention = .default) -> [HistoryEntry] {
        let pinned = entries.filter(\.pinned)
        var recent = entries.filter { !$0.pinned }
        if let interval = retention.interval {
            let cutoff = now.addingTimeInterval(-interval)
            recent = recent.filter { $0.createdAt >= cutoff }
        }
        recent.sort { $0.createdAt > $1.createdAt }
        if retention != .forever { recent = Array(recent.prefix(maxEntries)) }
        return (pinned + recent).sorted { $0.createdAt > $1.createdAt }
    }

    /// その期間に変えたら、いま何件消えるか
    public static func removalCount(_ entries: [HistoryEntry], now: Date = Date(), retention: HistoryRetention) -> Int {
        entries.count - purge(entries, now: now, retention: retention).count
    }

    /// ファイルに書く分(「残さない」ならピン留めだけ)
    public static func persisted(_ entries: [HistoryEntry], retention: HistoryRetention) -> [HistoryEntry] {
        retention.persists ? entries : entries.filter(\.pinned)
    }

    /// 同じ原文(前後の空白・改行の違いは同じとみなす)を同じ言語へ訳した履歴。モデルは問わない
    public static func findSame(_ entries: [HistoryEntry], text: String, target: String) -> HistoryEntry? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.first { !$0.isImage && $0.targetLanguage == target && $0.sourceText.trimmingCharacters(in: .whitespacesAndNewlines) == t }
    }

    /// 同じ画像(中身のハッシュ)と同じ補足を同じ言語へ訳した履歴
    public static func findSameImage(_ entries: [HistoryEntry], hash: String, note: String, target: String) -> HistoryEntry? {
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.first { $0.isImage && $0.imageHash == hash && $0.targetLanguage == target && $0.sourceText.trimmingCharacters(in: .whitespacesAndNewlines) == n }
    }

    /// 画像の中身のハッシュ(並べた順に全部)
    public static func imageHash(of urls: [URL]) -> String? {
        var hasher = SHA256()
        for url in urls {
            guard let data = try? Data(contentsOf: url) else { return nil }
            hasher.update(data: data)
            hasher.update(data: Data([0]))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 履歴の列に並べる順: ピン留めを上に、それぞれ新しい順
    public static func displayOrder(_ entries: [HistoryEntry]) -> [HistoryEntry] {
        entries.filter(\.pinned).sorted { $0.createdAt > $1.createdAt } + entries.filter { !$0.pinned }.sorted { $0.createdAt > $1.createdAt }
    }
    /// 左の列のまとまり。ピン留めを一番上に、残りは使った日ごと(今日・昨日・それより前は「12月15日(火)」)
    public struct Section: Equatable, Sendable {
        public let id: String
        public let title: String
        public let entries: [HistoryEntry]
    }

    public static func sections(_ entries: [HistoryEntry], now: Date = Date(), calendar: Calendar = .current) -> [Section] {
        var out: [Section] = []
        let ordered = displayOrder(entries)
        let pinned = ordered.filter(\.pinned)
        if !pinned.isEmpty { out.append(Section(id: "pinned", title: L("ピン留め"), entries: pinned)) }
        let today = calendar.startOfDay(for: now)
        var current: (day: Date, items: [HistoryEntry])?
        func flush() {
            guard let c = current else { return }
            out.append(Section(id: "day-\(Int(c.day.timeIntervalSince1970))", title: dayTitle(c.day, today: today, calendar: calendar), entries: c.items))
        }
        for e in ordered where !e.pinned {
            let day = calendar.startOfDay(for: e.createdAt)
            if current?.day == day {
                current?.items.append(e)
            } else {
                flush()
                current = (day, [e])
            }
        }
        flush()
        return out
    }

    public static func dayTitle(_ day: Date, today: Date, calendar: Calendar = .current) -> String {
        let diff = calendar.dateComponents([.day], from: day, to: today).day ?? 0
        if diff == 0 { return L("今日") }
        if diff == 1 { return L("昨日") }
        let f = DateFormatter()
        // 画面の言語の並びで書く(日本語なら「12月19日(土)」、英語なら「Sat, Dec 19」)
        f.locale = Locale(identifier: appLanguageCode)
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: today)
        if appLanguageCode == "ja" {
            f.dateFormat = sameYear ? "M月d日(E)" : "yyyy年M月d日(E)"
        } else {
            f.setLocalizedDateFormatFromTemplate(sameYear ? "MMMdE" : "yMMMdE")
        }
        return f.string(from: day)
    }
}
