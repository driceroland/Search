import Foundation
import XCTest
@testable import Search

/// Bookmarks between several devices through one stand-in for iCloud, in
/// random orders: saves refused for a newer version, fetches in pieces,
/// saves that land in part, devices away for a while (#2755).
@MainActor
final class BookmarkStormTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &self) < percent }
        mutating func uuid() -> UUID {
            var bytes = [UInt8]()
            for _ in 0..<16 { bytes.append(UInt8.random(in: 0...255, using: &self)) }
            return NSUUID(uuidBytes: bytes) as UUID
        }
    }

    /// The zone: each record's version, and what changed since when.
    final class Cloud {
        var records: [String: (data: Data, at: Date, version: Int)] = [:]
        var changed: [String: Int] = [:]
        var version = 0
        func put(_ key: String, _ data: Data, _ at: Date) -> Int {
            version += 1
            records[key] = (data, at, version)
            changed[key] = version
            return version
        }
        func drop(_ key: String) {
            guard records[key] != nil else { return }
            version += 1
            records[key] = nil
            changed[key] = version
        }
        @MainActor var tree: [Bookmark] { try! BookmarkSync.read(records.mapValues(\.data)) }
    }

    @MainActor class Device {
        let cloud: Cloud
        var token = 0
        var saves: [String] = []
        var deletes: [String] = []
        init(_ cloud: Cloud) { self.cloud = cloud }
        var roots: [Bookmark] { get { [] } set {} }
        func publish() {}
        func out(_ key: String) -> (data: Data, at: Date, fields: Data?)? { nil }
        func took(_ saved: [(String, Data, Data)], deleted: [String], conflicts: [(String, Data, Date, Data)], unknown: [String]) {}
        func came(_ arrivals: [(String, Data, Date, Data)], gone: [String]) {}
        func settled() {}

        func queue(_ keys: [String]) { for key in keys { deletes.removeAll { $0 == key }; if !saves.contains(key) { saves.append(key) } } }
        func unqueue(_ keys: [String]) { for key in keys { saves.removeAll { $0 == key }; if !deletes.contains(key) { deletes.append(key) } } }

        /// Everything since the last one, all at once or a record at a time.
        func pull(pieces: Bool) {
            let keys = cloud.changed.filter { $0.value > token }.sorted { $0.value < $1.value }.map(\.key)
            token = cloud.version
            var batches = [keys]
            if pieces { batches = keys.map { [$0] } }
            for batch in batches where !batch.isEmpty {
                let there = batch.compactMap { key in cloud.records[key].map { (key, $0.data, $0.at, Data("\($0.version)".utf8)) } }
                came(there, gone: batch.filter { cloud.records[$0] == nil })
            }
            settled()
        }

        func push(only: (String) -> Bool = { _ in true }) {
            var saved: [(String, Data, Data)] = [], conflicts: [(String, Data, Date, Data)] = [], unknown: [String] = []
            for key in saves where only(key) {
                saves.removeAll { $0 == key }
                guard let item = out(key) else { continue }
                let known = item.fields.flatMap { Int(String(decoding: $0, as: UTF8.self)) }
                if let there = cloud.records[key], there.version != known {
                    conflicts.append((key, there.data, there.at, Data("\(there.version)".utf8)))
                } else if cloud.records[key] == nil, known != nil {
                    unknown.append(key)
                } else {
                    saved.append((key, Data("\(cloud.put(key, item.data, item.at))".utf8), item.data))
                }
            }
            let gone = deletes.filter(only)
            deletes.removeAll { gone.contains($0) }
            gone.forEach(cloud.drop)
            took(saved, deleted: gone, conflicts: conflicts, unknown: unknown)
        }
    }

    final class MacDevice: Device, ICloudEngine {
        let mac = ICloudSyncTests.FakeMac()
        var sync: ICloudSync!
        override var roots: [Bookmark] { get { mac.marks } set { mac.marks = newValue } }
        func save(_ keys: [String]) { queue(keys.filter { ICloudMerge.bookmarksPart($0) != nil }) }
        func delete(_ keys: [String]) { unqueue(keys) }
        func fetch() async throws { pull(pieces: false) }
        func send() async throws {}
        func eraseZone() async throws {}
        func account() async -> ICloudSync.Account { .signedIn }
        func unsent() -> Set<String> { Set(saves) }
        func close() {}
        override func publish() { sync.publish() }
        override func out(_ key: String) -> (data: Data, at: Date, fields: Data?)? { sync.outgoing(key) }
        override func came(_ arrivals: [(String, Data, Date, Data)], gone: [String]) { sync.fetched(arrivals, gone: gone) }
        // As CloudKitEngine hands it over.
        override func took(_ saved: [(String, Data, Data)], deleted: [String], conflicts: [(String, Data, Date, Data)], unknown: [String]) {
            for (key, fields, data) in saved { sync.saved(key, fields: fields, data: data) }
            if !deleted.isEmpty { sync.deletedBookmarks(deleted) }
            if !conflicts.isEmpty { sync.fetched(conflicts, gone: []) }
            unknown.forEach(sync.forgetFields)
        }
    }

    /// The iPhone's build 16: the latest wins, record by record, as its
    /// Sync.swift has it.
    final class OldPhone: Device {
        var tree: [Bookmark] = []
        var values: [String: Data] = [:], at: [String: Date] = [:], fields: [String: Data] = [:]
        var skew: TimeInterval = 0
        override var roots: [Bookmark] { get { tree } set { tree = newValue } }
        override func publish() {
            guard !tree.isEmpty, let whole = ICloudMerge.encode(tree).flatMap(ICloudMerge.canonical) else { return }
            let kept = ICloudMerge.bookmarksParts(in: values)
            if ICloudMerge.joinBookmarks(kept.map(\.data)).flatMap(ICloudMerge.canonical) == whole { return }
            let parts = ICloudMerge.splitBookmarks(whole)
            for (n, data) in parts.enumerated() where values[ICloudMerge.bookmarksKey(n + 1)] != data {
                let key = ICloudMerge.bookmarksKey(n + 1)
                values[key] = data
                at[key] = Date().addingTimeInterval(skew)
                queue([key])
            }
            for (key, _) in kept where (ICloudMerge.bookmarksPart(key) ?? 0) > parts.count {
                values[key] = nil; at[key] = nil; fields[key] = nil
                unqueue([key])
            }
        }
        override func out(_ key: String) -> (data: Data, at: Date, fields: Data?)? { values[key].map { ($0, at[key] ?? Date(), fields[key]) } }
        private func adopt() {
            if let whole = ICloudMerge.joinBookmarks(ICloudMerge.bookmarksParts(in: values).map(\.data)),
               let roots = ICloudMerge.decode([Bookmark].self, whole) { tree = roots }
        }
        override func came(_ arrivals: [(String, Data, Date, Data)], gone: [String]) {
            for (key, data, stamp, field) in arrivals {
                fields[key] = field
                if let ours = at[key], ours > stamp, values[key] != nil, !tree.isEmpty { queue([key]); continue }
                at[key] = stamp
                values[key] = data
                adopt()
            }
            for key in gone { values[key] = nil; at[key] = nil; fields[key] = nil; if key != "bookmarks" { adopt() } }
        }
        override func took(_ saved: [(String, Data, Data)], deleted: [String], conflicts: [(String, Data, Date, Data)], unknown: [String]) {
            for (key, field, _) in saved { fields[key] = field }
            came(conflicts, gone: [])
            for key in unknown { fields[key] = nil; queue([key]) }
        }
    }

    private var suites: [String] = []
    override func tearDown() {
        for suite in suites { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        super.tearDown()
    }

    private func device(_ cloud: Cloud) async -> MacDevice {
        let device = MacDevice(cloud)
        let suite = "storm-\(UUID().uuidString)"
        suites.append(suite)
        device.sync = ICloudSync(local: device.mac, defaults: UserDefaults(suiteName: suite)!, file: nil, available: true) { _, _ in device }
        device.sync.turnOn()
        for _ in 0..<200 where !device.sync.joined { await device.sync.join(); await Task.yield() }
        XCTAssertTrue(device.sync.joined)
        return device
    }

    /// Everyone fetches, publishes and sends until nothing changes; how many
    /// rounds that took, or nil when it never does.
    private func quiet(_ devices: [Device], _ cloud: Cloud) -> Int? {
        for round in 1...40 {
            let before = cloud.version
            for device in devices { device.pull(pieces: false); device.publish(); device.push() }
            if cloud.version == before, devices.allSatisfy({ $0.saves.isEmpty && $0.deletes.isEmpty }) { return round }
        }
        return nil
    }

    private func flat(_ nodes: [Bookmark]) -> [Bookmark] { nodes.flatMap { [$0] + flat($0.children ?? []) } }

    /// `nodes` changed at one place.
    private func edit(_ nodes: inout [Bookmark], _ id: UUID, _ change: (inout [Bookmark], Int) -> Void) {
        if let at = nodes.firstIndex(where: { $0.id == id }) { change(&nodes, at); return }
        for n in nodes.indices where nodes[n].children != nil {
            var kids = nodes[n].children!
            edit(&kids, id, change)
            nodes[n].children = kids
        }
    }

    private struct Told { var added = Set<UUID>(), deleted = Set<UUID>(), touched = Set<UUID>() }

    private func act(on device: Device, _ dice: inout Dice, _ told: inout Told, padding: Int, edits: Bool) {
        var tree = device.roots
        let all = flat(tree), sites = all.filter { !$0.isFolder }, folders = all.filter(\.isFolder)
        switch Int.random(in: 0..<10, using: &dice) {
        case 0..<4:
            let id = dice.uuid()
            let new = Bookmark(id: id, title: "t\(id.uuidString.prefix(4))" + String(repeating: "x", count: padding), url: "https://\(id).test")
            told.added.insert(id)
            if let folder = folders.randomElement(using: &dice), dice.chance(50) {
                edit(&tree, folder.id) { $0[$1].children = ($0[$1].children ?? []) + [new] }
            } else { tree.insert(new, at: Int.random(in: 0...tree.count, using: &dice)) }
        case 4:
            tree.append(Bookmark(id: dice.uuid(), title: "folder", url: nil, children: []))
        case 5, 6:
            guard sites.count > 12, let site = sites.randomElement(using: &dice) else { return }
            told.deleted.insert(site.id)
            edit(&tree, site.id) { $0.remove(at: $1) }
        case 7 where edits:
            guard let node = all.randomElement(using: &dice) else { return }
            told.touched.insert(node.id)
            let name = "n\(dice.next() % 1000)"
            edit(&tree, node.id) { $0[$1].title = name }
        case 8 where edits:
            guard let node = all.randomElement(using: &dice) else { return }
            let inside = Set(flat([node]).map(\.id))
            told.touched.formUnion(inside)
            let to = folders.filter { !inside.contains($0.id) }.randomElement(using: &dice)
            edit(&tree, node.id) { $0.remove(at: $1) }
            if let to { edit(&tree, to.id) { $0[$1].children = ($0[$1].children ?? []) + [node] } } else { tree.append(node) }
        default:
            if tree.count > 1 { tree.swapAt(0, tree.count - 1) }
        }
        device.roots = tree
    }

    private func storm(_ seed: UInt64, macs: Int, steps: Int, padding: Int = 0, edits: Bool) async {
        var dice = Dice(state: seed), told = Told()
        let cloud = Cloud()
        var devices: [MacDevice] = []
        let start = (0..<40).map { _ in Bookmark(id: dice.uuid(), title: "s" + String(repeating: "x", count: padding), url: "https://\(dice.next()).test") }
        for _ in 0..<macs {
            let one = await device(cloud)
            if devices.isEmpty { one.roots = start }
            devices.append(one)
            XCTAssertNotNil(quiet(devices, cloud))
        }
        told.added = Set(start.map(\.id))
        for _ in 0..<steps {
            let device = devices.randomElement(using: &dice)!
            switch Int.random(in: 0..<10, using: &dice) {
            case 0..<5: act(on: device, &dice, &told, padding: padding, edits: edits)
            case 5, 6: device.publish()
            case 7: device.pull(pieces: dice.chance(50))
            default:
                // Now and then the connection goes after one record.
                let part = dice.chance(10) ? ICloudMerge.bookmarksKey(Int.random(in: 1...3, using: &dice)) : nil
                device.push { part == nil || $0 == part }
            }
        }
        let rounds = quiet(devices, cloud)
        XCTAssertNotNil(rounds, "seed \(seed): never settles")
        for device in devices {
            XCTAssertNil(device.sync.bookmarkProblem, "seed \(seed)")
            XCTAssertEqual(device.roots, devices[0].roots, "seed \(seed): two devices differ")
            let ids = flat(device.roots).map(\.id)
            XCTAssertEqual(ids.count, Set(ids).count, "seed \(seed): twice")
            XCTAssertTrue(told.added.subtracting(told.deleted).isSubset(of: ids),
                          "seed \(seed): lost \(told.added.subtracting(told.deleted).subtracting(ids).count)")
            // In several records, one that landed without the other can
            // bring a deleted bookmark back; it never takes one away.
            XCTAssertLessThanOrEqual(told.deleted.subtracting(told.touched).intersection(ids).count, padding > 0 ? 3 : 0,
                                     "seed \(seed): came back")
        }
        XCTAssertEqual(cloud.tree, devices[0].roots, "seed \(seed): iCloud differs")
        devices.forEach { $0.sync.turnOff() }
    }

    func testMacsAddingAndDeletingLoseNothingAndSettle() async {
        for seed in 1...60 { await storm(UInt64(seed), macs: 2 + seed % 2, steps: 80, edits: false) }
    }

    func testMacsMovingAndRenamingTooLoseNothingAndSettle() async {
        for seed in 1001...1060 { await storm(UInt64(seed), macs: 2 + seed % 2, steps: 80, edits: true) }
    }

    /// Titles long enough for the list to be cut in two to four records.
    func testTheSameInSeveralParts() async {
        for seed in 2001...2004 { await storm(UInt64(seed), macs: 2, steps: 50, padding: 30_000, edits: true) }
    }

    /// Beside an iPhone on the older rule, its clock wrong either way: the
    /// two settle, and a phone that lost its list never empties the Mac.
    func testWithAnOlderIPhoneItSettles() async {
        for seed in 3001...3040 {
            var dice = Dice(state: UInt64(seed)), told = Told()
            let cloud = Cloud(), mac = await device(cloud), phone = OldPhone(cloud)
            phone.skew = [0, 86_400, -86_400][seed % 3]
            let start = (0..<20).map { _ in Bookmark(id: dice.uuid(), title: "s", url: "https://\(dice.next()).test") }
            mac.roots = start
            XCTAssertNotNil(quiet([mac, phone], cloud))
            XCTAssertEqual(phone.tree, mac.roots)
            for _ in 0..<40 {
                let one: Device = dice.chance(50) ? mac : phone
                switch Int.random(in: 0..<4, using: &dice) {
                case 0: act(on: one, &dice, &told, padding: 0, edits: true)
                case 1: one.publish()
                case 2: one.pull(pieces: false)
                default: one.push()
                }
            }
            XCTAssertNotNil(quiet([mac, phone], cloud), "seed \(seed): never settles")
            XCTAssertEqual(phone.tree, mac.roots, "seed \(seed)")
            // The phone's file lost, then one bookmark added there.
            let before = mac.roots
            let new = Bookmark(id: dice.uuid(), title: "new", url: "https://new.test")
            phone.tree = [new]
            phone.publish()
            XCTAssertNotNil(quiet([phone, mac], cloud), "seed \(seed): never settles after")
            XCTAssertTrue(Set(flat(before).map(\.id)).union([new.id]).isSubset(of: flat(mac.roots).map(\.id)), "seed \(seed)")
            XCTAssertEqual(phone.tree, mac.roots, "seed \(seed)")
            mac.sync.turnOff()
        }
    }

    /// The Mac's addition outlives a phone whose clock is a day ahead.
    func testAnAdditionIsStampedAfterTheVersionItIsWrittenOver() async {
        let cloud = Cloud(), mac = await device(cloud), phone = OldPhone(cloud)
        phone.skew = 86_400
        phone.tree = (1...10).map { Bookmark(title: "\($0)", url: "https://\($0).test") }
        phone.publish()
        XCTAssertNotNil(quiet([phone, mac], cloud))
        let new = Bookmark(title: "New", url: "https://new.test")
        mac.roots.append(new)
        XCTAssertNotNil(quiet([mac, phone], cloud))
        XCTAssertTrue(mac.roots.contains(new))
        XCTAssertTrue(phone.tree.contains(new))
        mac.sync.turnOff()
    }

    /// Updated from a Search that kept no agreed copy, with a bookmark that
    /// never got to iCloud: the first list that comes doesn't take it away.
    /// With nothing waiting, a deletion elsewhere carries as ever.
    func testUpdatingWithABookmarkStillToGoUpKeepsIt() async throws {
        for waiting in [true, false] {
            let cloud = Cloud(), old = await device(cloud)
            let sites = (1...10).map { Bookmark(title: "\($0)", url: "https://\($0).test") }
            old.roots = sites
            XCTAssertNotNil(quiet([old], cloud))
            let unsent = Bookmark(title: "Unsent", url: "https://unsent.test")
            if waiting { old.roots.append(unsent); old.publish() }
            var ledger = old.sync.ledger
            ledger.bookmarks = nil
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("storm-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: file) }
            try JSONEncoder().encode(ledger).write(to: file)
            // Meanwhile the first was deleted elsewhere, and one added.
            let other = Bookmark(title: "Other", url: "https://other.test")
            _ = cloud.put("bookmarks", ICloudMerge.encode(Array(sites.dropFirst()) + [other])!, Date().addingTimeInterval(60))

            let updated = MacDevice(cloud)
            updated.mac.marks = old.roots
            updated.saves = old.saves
            updated.token = old.token
            let suite = "storm-\(UUID().uuidString)"
            suites.append(suite)
            let defaults = UserDefaults(suiteName: suite)!
            defaults.set(true, forKey: ICloudSync.onKey)
            updated.sync = ICloudSync(local: updated.mac, defaults: defaults, file: file, available: true) { _, _ in updated }
            updated.sync.start()
            XCTAssertEqual(updated.sync.ledger.bookmarks?.unsure, waiting ? true : nil)
            XCTAssertNotNil(quiet([updated], cloud))
            XCTAssertTrue(updated.roots.contains(other))
            XCTAssertEqual(updated.roots.contains(unsent), waiting)
            XCTAssertEqual(updated.roots.contains(sites[0]), waiting)
            XCTAssertNil(updated.sync.ledger.bookmarks?.unsure, "once")
            updated.sync.turnOff()
            old.sync.turnOff()
        }
    }
}
