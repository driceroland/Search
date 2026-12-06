import Foundation
import AppKit
import ImageIO
import UniformTypeIdentifiers

// What a sticky holds besides words (STICKY-NOTES-PLAN.md §2, §5): a little
// formatting, kept from what was dropped or pasted in, and pictures.
//
// Formatting is bold, italic, links and lists, nothing else: a page's fonts,
// sizes and colours stay on the page, so a note always reads as a note.
//
// Pictures are each kept once, in the profile's note-images folder, scaled
// so the longer side is at most 1,600 pixels and written again, so whatever
// the original carried (where it was taken, a camera, a tracking comment)
// is left behind. At most 20 to a note. They come from the drag's or the
// clipboard's own data, or a picture file; never fetched from the web.

// MARK: - the pictures

@MainActor
final class NoteImages {
    /// The most pictures one note holds.
    nonisolated static let most = 20
    /// The longer side, in pixels, a kept picture is scaled to at most.
    nonisolated static let longest = 1_600

    let folder: URL
    private var cache: [UUID: NSImage] = [:]

    init(folder name: String) {
        folder = Store.file(name)
    }

    func file(_ id: UUID) -> URL? {
        for kind in ["png", "jpg"] {
            let url = folder.appendingPathComponent("\(id.uuidString).\(kind)")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    func image(_ id: UUID) -> NSImage? {
        if let image = cache[id] { return image }
        guard let url = file(id), let data = try? Data(contentsOf: url),
              let image = NSImage(data: data) else { return nil }
        image.size = NoteImages.pointSize(of: image)
        cache[id] = image
        return image
    }

    /// Kept: scaled, written again as PNG (if it has see-through parts) or
    /// JPEG, and its id. Nil for data that isn't a picture.
    func keep(_ data: Data) -> UUID? {
        guard let (bytes, kind) = NoteImages.encoded(data) else { return nil }
        let id = UUID()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(id.uuidString).\(kind)")
        guard (try? bytes.write(to: url, options: .atomic)) != nil else { return nil }
        return id
    }

    /// A picture come from another device, kept under its own id. Nothing
    /// done for bytes that aren't a picture, or one already here.
    @discardableResult
    func put(_ id: UUID, _ data: Data) -> Bool {
        guard file(id) == nil, let kind = NoteImages.kind(of: data) else { return file(id) != nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? data.write(to: folder.appendingPathComponent("\(id.uuidString).\(kind)"), options: .atomic)) != nil
    }

    /// "png" or "jpg" for bytes that are one, nil otherwise.
    nonisolated static func kind(of data: Data) -> String? {
        let head = [UInt8](data.prefix(4))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        return nil
    }

    /// A kept picture's bytes, at most `under` of them: as it is when it
    /// fits, made smaller as JPEG until it does (an iCloud record holds
    /// about 1 MB).
    nonisolated static func fitting(_ data: Data, under: Int) -> Data? {
        if data.count <= under { return data }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        for side in [1_200, 900, 640, 400] {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            let out = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            if out.length <= under { return out as Data }
        }
        return nil
    }

    /// Every picture not in `ids` deleted from the folder.
    func tidy(keeping ids: Set<UUID>) {
        let folder = folder
        DispatchQueue.global(qos: .utility).async {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
            for name in names {
                let stem = (name as NSString).deletingPathExtension
                if let id = UUID(uuidString: stem), ids.contains(id) { continue }
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
    }

    /// A picture scaled and written again: its bytes and "png" or "jpg".
    nonisolated static func encoded(_ data: Data) -> (Data, String)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longest,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let clear: Bool = {
            switch image.alphaInfo {
            case .none, .noneSkipFirst, .noneSkipLast: return false
            default: return true
            }
        }()
        let kind = clear ? UTType.png : UTType.jpeg
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, kind.identifier as CFString, 1, nil) else { return nil }
        let properties: [CFString: Any] = clear ? [:] : [kCGImageDestinationLossyCompressionQuality: 0.85]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return (out as Data, clear ? "png" : "jpg")
    }

    /// Kept pictures are drawn at half their pixels, as on a Retina screen,
    /// so a 1,600-pixel picture is 800 points before the sticky fits it.
    nonisolated static func pointSize(of image: NSImage) -> NSSize {
        guard let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 else { return image.size }
        return NSSize(width: CGFloat(rep.pixelsWide) / 2, height: CGFloat(rep.pixelsHigh) / 2)
    }
}

/// A kept picture in a sticky's text: as wide as the sticky at most, and
/// never taller than `tallest`.
final class NoteImageAttachment: NSTextAttachment {
    /// The tallest a picture is drawn in a sticky.
    static let tallest: CGFloat = 220

    let id: UUID

    init(id: UUID, image: NSImage?) {
        self.id = id
        super.init(data: nil, ofType: nil)
        self.image = image ?? NSImage(systemSymbolName: "photo", accessibilityDescription: "Picture")
    }

    required init?(coder: NSCoder) { nil }

    static func fitted(_ size: NSSize, width: CGFloat) -> NSSize {
        guard size.width > 0, size.height > 0 else { return NSSize(width: 1, height: 1) }
        let scale = min(1, max(1, width) / size.width, tallest / size.height)
        return NSSize(width: floor(size.width * scale), height: floor(size.height * scale))
    }

    override func attachmentBounds(for textContainer: NSTextContainer?, proposedLineFragment lineFrag: NSRect,
                                   glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        let width = textContainer.map { $0.size.width - $0.lineFragmentPadding * 2 } ?? lineFrag.width
        return NSRect(origin: .zero, size: NoteImageAttachment.fitted(image?.size ?? .zero, width: min(width, lineFrag.width)))
    }
}

// MARK: - kept and shown

@MainActor
enum NoteRich {
    /// The object character a picture stands in, in the sticky.
    static let object = "\u{FFFC}"
    /// What stands for a picture in the kept RTF, which drops object
    /// characters: one from Unicode's private use area, so never words.
    static let marker = "\u{E000}"

    /// How a sticky's text is drawn, before any formatting.
    static var base: [NSAttributedString.Key: Any] {
        [.font: StickyLayout.font, .foregroundColor: StickyColour.inkNS]
    }

    /// The note as the sticky shows it: its formatting and pictures if it
    /// has them, its words if it doesn't.
    static func shown(_ note: PageNote?, pictures: NoteImages) -> NSAttributedString {
        guard let note else { return NSAttributedString(string: "", attributes: base) }
        guard let rich = note.rich,
              let read = try? NSAttributedString(data: rich, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                                 documentAttributes: nil) else {
            return NSAttributedString(string: note.text, attributes: base)
        }
        let out = NSMutableAttributedString(attributedString: tamed(read, markers: true))
        // Each marker, in order, its picture.
        var ids = note.pictures.makeIterator()
        var at = (out.string as NSString).range(of: marker)
        while at.location != NSNotFound {
            if let id = ids.next() {
                let attachment = NoteImageAttachment(id: id, image: pictures.image(id))
                out.replaceCharacters(in: at, with: object)
                out.addAttribute(.attachment, value: attachment, range: NSRange(location: at.location, length: 1))
                let after = at.location + 1
                at = (out.string as NSString).range(of: marker, options: [], range: NSRange(location: after, length: out.length - after))
            } else {
                out.deleteCharacters(in: at)
                at = (out.string as NSString).range(of: marker, options: [], range: NSRange(location: at.location, length: out.length - at.location))
            }
        }
        return out
    }

    /// The sticky's text as it is kept: its words (no object characters),
    /// its formatting (nil when there is none to keep) and its pictures.
    static func stored(_ shown: NSAttributedString) -> (text: String, rich: Data?, images: [UUID]) {
        let copy = NSMutableAttributedString(attributedString: shown)
        var images: [UUID] = []
        var formatted = false
        // Back to front, so a removed character doesn't move the rest.
        var drop: [NSRange] = []
        copy.enumerateAttribute(.attachment, in: NSRange(location: 0, length: copy.length)) { value, range, _ in
            guard let value else { return }
            if let picture = value as? NoteImageAttachment {
                for _ in 0..<range.length { images.append(picture.id) }
            } else {
                drop.append(range)
            }
        }
        for range in drop.reversed() { copy.deleteCharacters(in: range) }
        // Stray object characters with no picture behind them go too.
        let whole = NSRange(location: 0, length: copy.length)
        var strays: [NSRange] = []
        (copy.string as NSString).enumerateSubstrings(in: whole, options: .byComposedCharacterSequences) { piece, range, _, _ in
            if piece == object, copy.attribute(.attachment, at: range.location, effectiveRange: nil) == nil { strays.append(range) }
        }
        for range in strays.reversed() { copy.deleteCharacters(in: range) }
        let text = copy.string.replacingOccurrences(of: object, with: "").replacingOccurrences(of: marker, with: "")
        copy.removeAttribute(.attachment, range: NSRange(location: 0, length: copy.length))
        // Each picture's object character a marker, as RTF keeps those.
        var at = (copy.string as NSString).range(of: object)
        while at.location != NSNotFound {
            copy.replaceCharacters(in: at, with: marker)
            at = (copy.string as NSString).range(of: object)
        }
        // In the note's own font and nothing else, so the same note is kept
        // as the same bytes however its words came in.
        let canon = NSMutableAttributedString(attributedString: tamed(copy, markers: true))
        canon.removeAttribute(.foregroundColor, range: NSRange(location: 0, length: canon.length))
        canon.enumerateAttributes(in: NSRange(location: 0, length: canon.length)) { attributes, _, stop in
            if attributes[.link] != nil { formatted = true }
            if let font = attributes[.font] as? NSFont, !font.fontDescriptor.symbolicTraits.intersection([.bold, .italic]).isEmpty {
                formatted = true
            }
            if let style = attributes[.paragraphStyle] as? NSParagraphStyle, !style.textLists.isEmpty { formatted = true }
            if formatted { stop.pointee = true }
        }
        guard formatted || !images.isEmpty else { return (text, nil, []) }
        let rich = try? canon.data(from: NSRange(location: 0, length: canon.length),
                                  documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        return (text, rich, images)
    }

    /// Something dropped or pasted, as a note's text: in the note's own
    /// font and colour, keeping bold, italic, links and lists.
    static func tamed(_ text: NSAttributedString, markers: Bool = false) -> NSAttributedString {
        let out = NSMutableAttributedString(string: text.string, attributes: base)
        let whole = NSRange(location: 0, length: text.length)
        text.enumerateAttributes(in: whole) { attributes, range, _ in
            if let font = attributes[.font] as? NSFont {
                let traits = font.fontDescriptor.symbolicTraits.intersection([.bold, .italic])
                if !traits.isEmpty {
                    let descriptor = StickyLayout.font.fontDescriptor.withSymbolicTraits(traits)
                    out.addAttribute(.font, value: NSFont(descriptor: descriptor, size: StickyLayout.font.pointSize) ?? StickyLayout.font, range: range)
                }
            }
            if let link = attributes[.link] {
                let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
                if let url, ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                    out.addAttribute(.link, value: url, range: range)
                }
            }
            if let style = attributes[.paragraphStyle] as? NSParagraphStyle, !style.textLists.isEmpty {
                let kept = NSMutableParagraphStyle()
                kept.textLists = style.textLists
                kept.headIndent = min(style.headIndent, 60)
                kept.firstLineHeadIndent = min(style.firstLineHeadIndent, 60)
                kept.tabStops = style.tabStops
                out.addAttribute(.paragraphStyle, value: kept, range: range)
            }
        }
        // Object characters dropped in with no picture we keep: gone, and
        // markers too, unless they are a kept note's own.
        strip(object, from: out)
        if !markers { strip(marker, from: out) }
        return out
    }

    private static func strip(_ character: String, from text: NSMutableAttributedString) {
        var at = (text.string as NSString).range(of: character)
        while at.location != NSNotFound {
            text.deleteCharacters(in: at)
            at = (text.string as NSString).range(of: character)
        }
    }

    /// The text's height at this width, pictures and all.
    static func height(of text: NSAttributedString, width: CGFloat) -> CGFloat {
        let storage = NSTextStorage(attributedString: text)
        // A last empty line counts, as the caret is on it.
        if text.string.hasSuffix("\n") || text.length == 0 {
            storage.append(NSAttributedString(string: " ", attributes: base))
        }
        let container = NSTextContainer(size: NSSize(width: max(1, width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        let layout = NSLayoutManager()
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return ceil(layout.usedRect(for: container).height)
    }
}
