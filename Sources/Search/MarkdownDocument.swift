import Combine
import Darwin
import Foundation

/// One tab's draft and the exact revision from which it was made.
@MainActor
final class MarkdownDocument: ObservableObject {
    @Published private(set) var url: URL
    // The preview observes a new immutable draft on each text edit. Comparing
    // two drafts for a view update must not walk TextKit's entire NSString.
    final class Draft: Sendable {
        let text: String
        init(_ text: String) {
            self.text = text
        }
    }
    @Published private(set) var draft: Draft
    var text: String {
        get { draft.text }
        set {
            draft = Draft(newValue)
            let dirty = !matchesSavedText(newValue)
            if isDirty != dirty {
                isDirty = dirty
            }
        }
    }
    @Published private(set) var isDirty = false
    @Published var isEditing = false
    @Published var fullWidth = false
    private var revision: Revision
    private var savedText: String

    private nonisolated static let bom = Data([0xEF, 0xBB, 0xBF])
    private let bomLength: Int
    private let returnEnding: String?

    private func matchesSavedText(_ candidate: String) -> Bool {
        let count = savedText.utf8.count
        guard candidate.utf8.count == count else {
            return false
        }
        guard count > 0 else {
            return true
        }
        var candidate = candidate
        var baseline = savedText
        return candidate.withUTF8 { textBytes in
            baseline.withUTF8 { saved in
                memcmp(textBytes.baseAddress!, saved.baseAddress!, count) == 0
            }
        }
    }

    struct Loaded: Sendable {
        fileprivate let url: URL
        fileprivate let revision: Revision
        fileprivate let bomLength: Int
        fileprivate let text: String
        fileprivate let returnEnding: String?
    }

    /// File coordination can wait for another process. Opening UI can run
    /// this step in a detached task, then install the result on the main actor.
    nonisolated static func preload(url: URL) throws -> Loaded {
        try Self.checkLocal(url)
        let (openedURL, revision) = try Self.coordinated(at: url, writing: nil) { target in
            if target != url {
                try Self.checkLocal(target)
            }
            return (target, try Revision(reading: target))
        }
        let prefix = revision.bytes.starts(with: Self.bom) ? Self.bom.count : 0
        guard LocalText.isText(revision.bytes) else {
            throw DocumentError.notText
        }
        let text = String(decoding: revision.bytes.dropFirst(prefix), as: UTF8.self)
        let ending = uniformReturnEnding(in: text)
        // TextKit inserts LF for Return. In a CR file a Return immediately
        // after an original CR would otherwise look exactly like a pasted CRLF.
        let buffer = ending == "\r" ? text.replacingOccurrences(of: "\r", with: "\n", options: .literal) : text
        return Loaded(url: openedURL, revision: revision, bomLength: prefix, text: buffer, returnEnding: ending)
    }

    convenience init(url: URL) throws {
        try self.init(loaded: Self.preload(url: url))
    }

    init(loaded: Loaded) {
        url = loaded.url
        revision = loaded.revision
        bomLength = loaded.bomLength
        draft = Draft(loaded.text)
        savedText = loaded.text
        returnEnding = loaded.returnEnding
    }

    func save() throws {
        try persist(to: url, savingAs: false)
    }

    func discardChanges() {
        text = savedText
    }

    /// The panel confirms overwrites; passing its cancelled selection does nothing.
    func saveAs(to destination: URL?) throws {
        guard let destination else {
            return
        }
        try Self.checkLocal(destination, allowMissing: true)
        if destination.standardizedFileURL == url.standardizedFileURL {
            try save()
        } else {
            try persist(to: destination, savingAs: true)
        }
    }

    private func persist(to destination: URL, savingAs: Bool) throws {
        try Self.checkLocal(destination, allowMissing: savingAs)
        // Capture what Save As may replace before waiting for write access.
        // A file created while we wait was never confirmed for replacement.
        let selectedRevision = savingAs ? try Revision(ifPresentAt: destination) : nil
        let bytes = isDirty ? try encodeDraft() : revision.bytes

        let (savedURL, savedRevision) = try Self.coordinated(
            at: destination,
            writing: savingAs ? .forReplacing : []
        ) { target -> (URL, Revision) in
            try Self.checkLocal(target, allowMissing: savingAs)
            let existing = try Revision(ifPresentAt: target)
            if savingAs, selectedRevision != existing {
                throw DocumentError.changed
            }
            // A second tab (or another application) may already have saved.
            // Compare the actual file and its bytes inside the write coordination.
            // Account for alternate spellings of the same file, including a
            // case-insensitive name or a path through a directory symlink.
            let sameFile = existing.map {
                $0.identity == self.revision.identity || $0.identity == Identity(at: self.url)
            } ?? false
            if !savingAs || sameFile {
                guard existing == self.revision else {
                    throw DocumentError.changed
                }
                if bytes == self.revision.bytes {
                    return (target, self.revision)
                }
            }

            if existing != nil, !FileManager.default.isWritableFile(atPath: target.path) {
                throw CocoaError(.fileWriteNoPermission)
            }
            let result = try Self.replace(target, existing: existing != nil, with: bytes)
            return (result, try Revision(reading: result))
        }
        // A non-cooperating writer can still change a coordinated file.
        guard savedRevision.bytes == bytes else {
            throw DocumentError.changed
        }
        revision = savedRevision
        if isDirty {
            // The editor keeps its original buffer (and selection/undo history).
            // Its UTF-8 bytes may now differ from the on-disk line endings.
            savedText = text
            isDirty = false
        }
        if url != savedURL {
            url = savedURL
        }
    }

    private func encodeDraft() throws -> Data {
        guard text.utf8.count <= LocalText.largest - bomLength else {
            throw DocumentError.tooLarge
        }
        guard !text.utf8.contains(0) else {
            throw DocumentError.notText
        }
        // A bare LF from NSTextView's Return key follows a uniform CR/CRLF
        // file's convention; existing separators in mixed files stay literal.
        let diskText: String
        switch returnEnding {
        case "\r":
            diskText = text.replacingOccurrences(of: "\\r?\\n", with: "\r", options: .regularExpression)
        case "\r\n":
            diskText = text.replacingOccurrences(of: "(?<!\\r)\\n", with: "\r\n", options: .regularExpression)
        default:
            diskText = text
        }
        guard diskText.utf8.count <= LocalText.largest - bomLength else {
            throw DocumentError.tooLarge
        }
        var bytes = Data(Self.bom.prefix(bomLength))
        bytes.append(contentsOf: diskText.utf8)
        return bytes
    }

    private nonisolated static func uniformReturnEnding(in text: String) -> String? {
        let characters = text as NSString
        guard characters.range(of: "\r", options: .literal).location != NSNotFound else {
            return nil
        }
        if characters.range(of: "\n", options: .literal).location == NSNotFound {
            return "\r"
        }
        // With both bytes present, only exclusively paired CRLF is uniform.
        let unpaired = characters.range(of: "\\r(?!\\n)|(?<!\\r)\\n", options: .regularExpression)
        return unpaired.location == NSNotFound ? "\r\n" : nil
    }

    private static func replace(_ url: URL, existing: Bool, with bytes: Data) throws -> URL {
        let manager = FileManager.default
        let directory = try manager.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: url,
            create: true
        )
        var cleanup = true
        defer {
            if cleanup {
                try? manager.removeItem(at: directory)
            }
        }
        let staged = directory.appendingPathComponent("draft")
        try bytes.write(to: staged, options: .withoutOverwriting)
        if existing {
            // Default replacement metadata keeps the destination's permissions and ACL.
            do {
                return try manager.replaceItemAt(url, withItemAt: staged) ?? url
            } catch let error as NSError {
                // On a failed replacement Foundation can leave the original in
                // a recovery location. Keep the directory if it reports one.
                cleanup = error.userInfo["NSFileOriginalItemLocationKey"] == nil
                throw error
            }
        }
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: staged.path)
        // Publish a complete new file, without clobbering an intervening creation.
        guard renamex_np(staged.path, url.path, UInt32(RENAME_EXCL)) == 0 else {
            throw systemError()
        }
        return url
    }

    private nonisolated static func checkLocal(_ url: URL, allowMissing: Bool = false) throws {
        guard url.isFileURL,
              url.path.hasPrefix("/"),
              url.host == nil || url.host == "" || url.host?.lowercased() == "localhost",
              try url.deletingLastPathComponent().resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal == true
        else {
            throw DocumentError.notLocal
        }
        // The coordinator itself can open the target before calling its accessor.
        // Preflight special files here as well as checking the descriptor inside.
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            if allowMissing, errno == ENOENT {
                return
            }
            throw systemError()
        }
        guard info.st_mode & S_IFMT == S_IFREG else {
            throw DocumentError.notLocal
        }
    }

    /// A nil writing option requests a read. Never use the uncoordinated URL
    /// inside an accessor: a presenter may have moved the item while we waited.
    private nonisolated static func coordinated<T>(
        at url: URL,
        writing: NSFileCoordinator.WritingOptions?,
        _ body: (URL) throws -> T
    ) throws -> T {
        let coordinator = NSFileCoordinator()
        var error: NSError?
        var result: Result<T, Error>?
        let access: (URL) -> Void = { target in result = Result { try body(target) } }
        if let writing {
            coordinator.coordinate(writingItemAt: url, options: writing, error: &error, byAccessor: access)
        } else {
            coordinator.coordinate(readingItemAt: url, options: [], error: &error, byAccessor: access)
        }
        if let result {
            return try result.get()
        }
        throw error ?? CocoaError(.fileReadUnknown) as NSError
    }

    fileprivate struct Identity: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
        }

        init?(at url: URL) {
            var info = stat()
            guard lstat(url.path, &info) == 0 else {
                return nil
            }
            self.init(info)
        }
    }

    fileprivate struct Revision: Equatable, Sendable {
        let identity: Identity
        let bytes: Data

        init?(ifPresentAt url: URL) throws {
            do {
                try self.init(reading: url)
            } catch let error as POSIXError where error.code == .ENOENT {
                return nil
            }
        }

        init(reading url: URL) throws {
            // Inspect the descriptor we actually read. Do not follow a replaced
            // leaf symlink or hang opening a FIFO with an innocent-looking name.
            let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else {
                throw systemError()
            }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var info = stat()
            guard fstat(fd, &info) == 0 else {
                throw systemError()
            }
            guard info.st_mode & S_IFMT == S_IFREG else {
                throw DocumentError.notLocal
            }
            guard info.st_size <= LocalText.largest else {
                throw DocumentError.tooLarge
            }
            var data = Data()
            while let chunk = try handle.read(upToCount: LocalText.largest + 1 - data.count), !chunk.isEmpty {
                data.append(chunk)
                guard data.count <= LocalText.largest else {
                    throw DocumentError.tooLarge
                }
            }
            identity = Identity(info)
            bytes = data
        }
    }

    private enum DocumentError: LocalizedError {
        case notLocal, tooLarge, notText, changed

        var errorDescription: String? {
            switch self {
            case .notLocal:
                return "Choose a regular file on a local volume."
            case .tooLarge:
                return "This document exceeds the 5 MiB editing limit."
            case .notText:
                return "The document must be UTF-8 text without NUL characters."
            case .changed:
                return "The file changed on disk. Use Save As to keep your edits in another file."
            }
        }
    }
}

private func systemError() -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
}
