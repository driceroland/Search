import AppKit
import Foundation
import XCTest
@testable import Search

/// Sticky notes travelling (STICKY-NOTES-PLAN.md §8): one note per page and
/// per site whichever device wrote it, the newest edit winning, deletes
/// carried by their marks; through the folder (Sync.swift) and through
/// iCloud (ICloudSync.swift), pictures with them.
@MainActor
final class StickyNotesSyncTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func note(_ key: String, _ text: String, at: TimeInterval, scope: PageNote.Scope = .page,
                      deleted: Bool = false, images: [UUID]? = nil) -> PageNote {
        PageNote(scope: scope, key: key, url: "https://\(key)/", title: key, text: deleted ? "" : text, images: images,
                 created: t0, edited: t0.addingTimeInterval(at), deleted: deleted ? true : nil)
    }

    // MARK: - the rule

    func testNewestEditWinsForEachPlace() {
        let mine = [note("a.com/x", "mine, older", at: 10), note("b.com/y", "only mine", at: 5)]
        let theirs = [note("a.com/x", "theirs, newer", at: 20), note("a.com", "their site note", at: 1, scope: .site)]
        let merged = StickyNotes.merged([mine, theirs], now: t0.addingTimeInterval(30))
        XCTAssertEqual(Set(merged.map(\.text)), ["theirs, newer", "only mine", "their site note"])
        XCTAssertEqual(merged, StickyNotes.merged([theirs, mine], now: t0.addingTimeInterval(30)), "the same whatever the order")
    }

    func testADeleteTravelsAndALaterEditBringsItBack() {
        let kept = [note("a.com/x", "keep me", at: 10)]
        let gone = [note("a.com/x", "", at: 20, deleted: true)]
        let now = t0.addingTimeInterval(30)
        XCTAssertTrue(StickyNotes.merged([kept, gone], now: now).allSatisfy(\.isDeleted), "deleted after the edit: deleted")
        let back = [note("a.com/x", "written again", at: 25)]
        XCTAssertEqual(StickyNotes.merged([gone, back], now: now).first?.text, "written again")
    }

    // MARK: - through the folder

    func testNotesAsFolderItemsAndBack() {
        let list = [note("a.com/x", "page", at: 1), note("a.com", "site", at: 2, scope: .site), note("b.com/", "", at: 3, deleted: true)]
        let items = SyncItems.notes(list)
        XCTAssertEqual(Set(items.keys), ["note:page:a.com/x", "note:site:a.com"], "a deleted note is no item")
        XCTAssertTrue(items.allSatisfy { SyncItems.understood($0.key, $0.value) })
        let back = SyncItems.applyNotes(items)
        XCTAssertEqual(Set(back.map(\.text)), ["page", "site"])
        XCTAssertEqual(back.first { $0.scope == .site }?.key, "a.com")
    }

    func testTwoMacsThroughTheFolder() {
        // Mac A writes a note; B, joining, gets it; A deletes it; B loses it.
        let a = "mac-a", b = "mac-b"
        var now = 1_000.0
        let first = [note("a.com/x", "from A", at: 1)]
        let baseA = SyncMerge.pass(current: SyncItems.notes(first), base: nil, theirs: [], device: a, now: now,
                                   understood: SyncItems.understood)
        now += 10
        let baseB = SyncMerge.pass(current: [:], base: nil, theirs: [baseA], device: b, now: now, understood: SyncItems.understood)
        XCTAssertEqual(SyncItems.applyNotes(SyncMerge.live(baseB)).first?.text, "from A")
        now += 10
        let afterDelete = SyncMerge.pass(current: [:], base: baseA, theirs: [baseB], device: a, now: now,
                                         understood: SyncItems.understood)
        now += 10
        let bAgain = SyncMerge.pass(current: SyncMerge.live(baseB), base: baseB, theirs: [afterDelete], device: b, now: now,
                                    understood: SyncItems.understood)
        XCTAssertTrue(SyncItems.applyNotes(SyncMerge.live(bAgain)).isEmpty, "the delete came")
    }

    func testTakingWhatTheFolderAgreedMarksTheRestDeleted() {
        let notes = StickyNotes(file: "notes-test-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: notes.file) }
        notes.set(.page, for: URL(string: "https://a.com/x")!, title: "X", text: "gone elsewhere")
        notes.set(.page, for: URL(string: "https://b.com/y")!, title: "Y", text: "still here")
        let agreed = SyncItems.applyNotes(SyncItems.notes(notes.all.filter { $0.url?.contains("b.com") == true }))
        XCTAssertTrue(notes.take(synced: agreed))
        XCTAssertNil(notes.note(.page, for: URL(string: "https://a.com/x")!))
        XCTAssertTrue(notes.all.contains { $0.url?.contains("a.com") == true && $0.isDeleted }, "a mark, for iCloud to carry")
        XCTAssertEqual(notes.note(.page, for: URL(string: "https://b.com/y")!)?.text, "still here")
        XCTAssertFalse(notes.take(synced: agreed), "nothing more to do")
    }

    // MARK: - through iCloud

    /// A Mac with notes and nothing else.
    final class NotesMac: ICloudLocal {
        var deviceName = "Notes Mac"
        var on = true
        var list: [PageNote] = []
        var pictures: [UUID: Data] = [:]
        func notes() -> [PageNote]? { on ? list : nil }
        func adopt(notes theirs: [PageNote]) { list = StickyNotes.merged([list, theirs]) }
        func notePicture(_ id: UUID) -> Data? { pictures[id] }
        func keep(notePicture data: Data, id: UUID) { pictures[id] = data }
        func openTabs() -> [DeviceTabs.Page] { [] }
        var spaceList = [Space.first()]
        func spaces() -> [Space] { spaceList }
        func adopt(spaces: [Space], removing: Bool) { spaceList = spaces }
        func pins(_ space: UUID) -> [PinDef] { [] }
        func adopt(pins: [PinDef], space: UUID) {}
        func pinFolders(_ space: UUID) -> [PinFolder] { [] }
        func adopt(pinFolders: [PinFolder], space: UUID) {}
        func bookmarks() -> [Bookmark] { [] }
        func adopt(bookmarks: [Bookmark]) {}
        func settings() -> SharedSettings { SharedSettings(engine: "google", custom: "", suggest: "", look: "system") }
        func adopt(settings: SharedSettings) {}
        var spacesOn = true
        func home() -> UUID { Space.firstID }
        func take(home space: UUID) {}
    }

    typealias Engine = ICloudSyncTests.FakeEngine

    private func make(_ mac: NotesMac, _ engine: Engine) -> ICloudSync {
        let suite = "notes-icloud-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let sync = ICloudSync(local: mac, defaults: UserDefaults(suiteName: suite)!, file: nil, available: true) { owner, _ in
            engine.sync = owner
            return engine
        }
        engine.sync = sync
        return sync
    }

    /// What `from` saved, handed to `to`'s iCloud.
    private func relay(_ from: ICloudSync, _ fromEngine: Engine, to: Engine) {
        for key in Array(NSOrderedSet(array: fromEngine.saved)) as! [String] {
            if let out = from.outgoing(key) { to.cloud.append((key, out.data, out.at)) }
        }
        fromEngine.saved = []
    }

    private var png: Data {
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0.8, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    }

    func testNotesAndTheirPicturesGoToAnotherMac() async throws {
        let picture = UUID()
        let a = NotesMac(), ea = Engine(), b = NotesMac(), eb = Engine()
        a.list = [note("a.com/x", "with a picture", at: 1, images: [picture]), note("a.com", "site", at: 2, scope: .site)]
        a.pictures[picture] = png
        let sa = make(a, ea)
        sa.turnOn()
        await sa.join()
        XCTAssertTrue(ea.saved.contains("notes"))
        XCTAssertTrue(ea.saved.contains(ICloudMerge.pictureKey(picture)), "the picture, a record of its own")
        XCTAssertEqual(sa.outgoing(ICloudMerge.pictureKey(picture))?.data, png, "its bytes are the record's data")

        let sb = make(b, eb)
        sb.turnOn()
        relay(sa, ea, to: eb)
        await sb.join()
        XCTAssertEqual(Set(b.list.map(\.text)), ["with a picture", "site"])
        XCTAssertEqual(b.pictures[picture], png)
    }

    func testTwoMacsWritingAtOnceBothKeepTheirs() async throws {
        let a = NotesMac(), ea = Engine(), b = NotesMac(), eb = Engine()
        let sa = make(a, ea), sb = make(b, eb)
        sa.turnOn(); await sa.join()
        sb.turnOn(); await sb.join()
        // Each writes a note, A's record stamped later than B's.
        b.list = [note("b.com/", "B's", at: 1)]
        sb.publish()
        try await Task.sleep(nanoseconds: 20_000_000)
        a.list = [note("a.com/", "A's", at: 2)]
        sa.publish()
        // B's older record reaches A: merged in anyway, not passed over.
        relay(sb, eb, to: ea)
        try await ea.fetch()
        XCTAssertEqual(Set(a.list.map(\.text)), ["A's", "B's"])
        sa.publish()
        relay(sa, ea, to: eb)
        try await eb.fetch()
        XCTAssertEqual(Set(b.list.map(\.text)), ["A's", "B's"], "and both reach B")
        // Nothing more goes either way: no echo.
        sa.publish(); sb.publish()
        XCTAssertTrue(ea.saved.isEmpty && eb.saved.isEmpty, (ea.saved + eb.saved).description)
    }

    func testOffHereNothingGoesOrComes() async throws {
        let a = NotesMac(), ea = Engine()
        a.on = false
        a.list = [note("a.com/", "kept here", at: 1)]
        let sa = make(a, ea)
        sa.turnOn(); await sa.join()
        XCTAssertFalse(ea.saved.contains("notes"))
        ea.cloud = [("notes", ICloudMerge.splitNotes([note("z.com/", "elsewhere", at: 5)])[0], t0)]
        try await ea.fetch()
        XCTAssertEqual(a.list.map(\.text), ["kept here"])
    }

    func testABigListGoesInParts() {
        let many = (0..<400).map { note("site\($0).com/", String(repeating: "x", count: 3_000), at: Double($0)) }
        let parts = ICloudMerge.splitNotes(many)
        XCTAssertGreaterThan(parts.count, 1)
        XCTAssertTrue(parts.allSatisfy { $0.count <= ICloudMerge.recordBudget })
        XCTAssertEqual(ICloudMerge.joinNotes(parts).count, 400)
        XCTAssertEqual(ICloudMerge.notesKey(2), "notes.2")
        XCTAssertEqual(ICloudMerge.notesPart("notes.3"), 3)
        XCTAssertNil(ICloudMerge.notesPart("notesx"))
    }
}
