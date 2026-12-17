import AppKit
import UniformTypeIdentifiers

/// 入力欄に添えた画像 1 枚(縮めて一時フォルダに置いたもの)
struct Attachment: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let thumbnail: NSImage

    static func == (a: Attachment, b: Attachment) -> Bool { a.id == b.id }
}

/// 貼り付け・ドロップの中身から画像を取り出す
enum PasteboardImages {
    struct Found {
        /// 添える画像のファイル
        var files: [URL]
        /// 画像のデータを書き出した一時ファイル(添えたら消す)
        var temporary: [URL]
    }

    /// 画像として扱う中身なら、そのファイルを返す。文字として貼るべきなら nil。
    /// - Finder でコピーしたファイル: 画像のファイルだけを使う(画像でないファイルなら nil)
    /// - スクショ・ブラウザの「画像をコピー」: 画像のデータ。ただし URL でない文字も一緒にあれば、文字の貼り付けを優先する
    static func read(_ pb: NSPasteboard, scratch: URL) -> Found? {
        let fileURLs = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !fileURLs.isEmpty {
            let images = fileURLs.filter(isImageFile)
            return images.isEmpty ? nil : Found(files: images, temporary: [])
        }
        let types = pb.types ?? []
        let imageTypes: [(NSPasteboard.PasteboardType, String)] = [
            (.png, "png"),
            (NSPasteboard.PasteboardType(UTType.jpeg.identifier), "jpg"),
            (NSPasteboard.PasteboardType(UTType.heic.identifier), "heic"),
            (.tiff, "tiff"),
        ]
        if let text = pb.string(forType: .string), !looksLikeURL(text), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }
        var found: (Data, String)?
        if let (type, ext) = imageTypes.first(where: { types.contains($0.0) }), let data = pb.data(forType: type), !data.isEmpty {
            found = (data, ext)
        } else if NSImage.canInit(with: pb), let image = NSImage(pasteboard: pb), let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
            // 上の種類で読めない画像(古い形式など)は NSImage で読んで PNG にする
            found = (png, "png")
        }
        guard let (data, ext) = found else { return nil }
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let tmp = scratch.appendingPathComponent("pasted-\(UUID().uuidString).\(ext)")
        guard (try? data.write(to: tmp)) != nil else { return nil }
        return Found(files: [tmp], temporary: [tmp])
    }

    /// 引きずってきた中身に画像があるか(ドロップを受けるかどうか)
    static func hasImages(_ pb: NSPasteboard) -> Bool {
        let fileURLs = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !fileURLs.isEmpty { return fileURLs.contains(where: isImageFile) }
        let types = pb.types ?? []
        return types.contains(.png) || types.contains(.tiff) || types.contains(NSPasteboard.PasteboardType(UTType.jpeg.identifier))
            || types.contains(NSPasteboard.PasteboardType(UTType.heic.identifier)) || NSImage.canInit(with: pb)
    }

    static func isImageFile(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType?.conforms(to: .image)) == true
            || UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }

    private static func looksLikeURL(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.contains(where: \.isWhitespace), let u = URL(string: t), let scheme = u.scheme else { return false }
        return ["http", "https", "file", "data"].contains(scheme.lowercased())
    }
}
