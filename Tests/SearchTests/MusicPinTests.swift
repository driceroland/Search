import SwiftUI
import XCTest
@testable import Search

/// No music service is contacted, and nothing makes a sound.
@MainActor
final class MusicPinTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testPlayerPagesAndMixedSites() {
        let pages = ["music.yandex.ru/album/42", "music.yandex.by/", "music.vk.com/",
                     "vk.com/audio", "vk.com/audios123", "vk.ru/audio-7_1", "vk.com/music/playlist",
                     "open.spotify.com/track/1", "soundcloud.com/artist/track", "music.apple.com/de/album/1",
                     "deezer.com/us/track/1", "www.deezer.com/fr/", "listen.tidal.com/album/1",
                     "tidal.com/track/1", "play.qobuz.com/", "music.youtube.com/watch?v=1",
                     "music.amazon.com/albums/example", "music.amazon.de/", "music.amazon.co.uk/",
                     "music.amazon.fr/", "music.amazon.it/", "music.amazon.es/", "www.pandora.com/station/play/1",
                     "demo.bandcamp.com/track/test", "label.bandcamp.com/album/test", "bandcamp.com/discover"]
        for page in pages { XCTAssertTrue(MusicPin.knows(URL(string: "https://" + page)), page) }
        let other = ["vk.com/video123", "vk.com/feed", "vk.com/audiophile", "vk.com/wall-123",
                     "www.youtube.com/watch?v=1", "www.amazon.com/dp/1", "demo.bandcamp.com/merch/tee",
                     "music.yandex.ru.example/", "vk.com.example/audio", "notbandcamp.com/track/t",
                     "soundcloud.com@example.com/a", "account.deezer.com/", "support.spotify.com/", "tidal.com/pricing"]
        for page in other { XCTAssertFalse(MusicPin.knows(URL(string: "https://" + page)), page) }
        XCTAssertFalse(MusicPin.knows(URL(string: "file:///music.apple.com/")))
        XCTAssertFalse(MusicPin.knows(nil))
    }

    func testOnlyAnAudiblePublicPinChangesItsSpeaker() {
        let url = URL(string: "https://music.vk.com/")
        func shows(_ enabled: Bool = true, _ pin: Bool = true, _ audible: Bool = true,
                   _ muted: Bool = false, _ paused: Bool = false, _ shy: Bool = false) -> Bool {
            MusicPin.shows(enabled: enabled, pinned: pin, audible: audible, muted: muted,
                          paused: paused, isPrivate: shy, url: url)
        }
        XCTAssertTrue(shows())
        XCTAssertFalse(shows(false))
        XCTAssertFalse(shows(true, false))
        XCTAssertFalse(shows(true, true, false))
        XCTAssertFalse(shows(true, true, true, true))
        XCTAssertFalse(shows(true, true, true, false, true))
        XCTAssertFalse(shows(true, true, true, false, false, true))
    }

    func testParticlesRiseGrowAndFadeBeyondThePlayerEdge() {
        func pose(_ age: Double) -> MusicPinParticle {
            MusicPinParticle.pose(age: age, sequence: 1, seed: 12, icon: 17, room: 30, surface: .player)
        }
        let start = pose(0), early = pose(0.20), middle = pose(0.50), late = pose(0.82), end = pose(1)
        XCTAssertEqual(start.opacity, 0)
        XCTAssertEqual(end.opacity, 0)
        XCTAssertLessThan(late.y, -23, "visibly above the top edge (y = -15)")
        XCTAssertGreaterThan(late.opacity, 0)
        XCTAssertLessThan(late.opacity, middle.opacity)
        XCTAssertGreaterThan(late.size, early.size)
        XCTAssertLessThan(middle.y, early.y)
        XCTAssertLessThan(end.y, late.y)
    }

    func testSharedScheduleIsBoundedContinuousAndVaried() {
        let icon: CGFloat = 17, room: CGFloat = 30
        let box = MusicPinFlightBox(icon: icon, room: room, surface: .player)
        func frame(_ seconds: Double, seed: UInt64 = 12) -> [MusicPinParticle] {
            MusicPinParticle.samples(seconds: seconds, seed: seed, icon: icon, room: room, surface: .player)
        }
        XCTAssertEqual(frame(1.001), frame(1.020), "one discrete frame at 24 Hz")
        XCTAssertNotEqual(frame(1.020), frame(1.070))
        XCTAssertNotEqual(frame(1.020), frame(1.020, seed: 320), "tabs need not move in lockstep")
        var observedAbove = false
        for tick in 0..<480 {
            let particles = frame(Double(tick) / 24)
            XCTAssertTrue((1...3).contains(particles.count))
            for p in particles {
                let r = p.size * 0.75
                XCTAssertLessThanOrEqual(abs(p.x) + r, box.width * 0.5)
                XCTAssertGreaterThanOrEqual(box.anchorY + p.y - r, 0)
                XCTAssertLessThanOrEqual(box.anchorY + p.y + r, box.height)
                if p.y < -room * 0.5 - 8 && p.opacity > 0.16 { observedAbove = true }
            }
        }
        XCTAssertTrue(observedAbove, "a visible note travels into the air above the card")
        let lanes = (0...2).map { sequence in
            MusicPinParticle.pose(age: 0.70, sequence: Int64(sequence), seed: 12,
                                  icon: icon, room: room, surface: .player).x
        }
        XCTAssertLessThan(lanes.min() ?? 0, -4)
        XCTAssertGreaterThan(lanes.max() ?? 0, 4)
        XCTAssertTrue(lanes.contains { abs($0) < 3 })
    }

    func testReducedMotionRendersNotesOnTheFaviconOnlyWhilePlaying() throws {
        let tab = Search.Tab(drawing: ())
        tab.setAddressOptimistically(try XCTUnwrap(URL(string: "https://music.yandex.ru/")))
        tab.pin = "Y"
        tab.noisy = true
        func render(_ feature: Bool, visible: Bool = true, map: Bool = false) throws -> Data {
            let paint = ImageRenderer(content: ZStack {
                Image(systemName: "play.circle.fill").font(.system(size: 16))
                MusicPinFlight(tab: tab, icon: 16, room: 34)
                    .environment(\.musicPinNotes, feature).environment(\.musicPinMotion, false)
                    .environment(\.musicPinVisible, visible).environment(\.inSpaceMap, map)
            }.foregroundStyle(.black).frame(width: 48, height: 46))
            paint.scale = 2
            let image = try XCTUnwrap(paint.cgImage)
            return try XCTUnwrap(image.dataProvider?.data as Data?)
        }
        let icon = try render(false)
        XCTAssertNotEqual(try render(true), icon, "stationary notes still decorate the favicon")
        XCTAssertEqual(try render(true, visible: false), icon)
        XCTAssertEqual(try render(true, map: true), icon)
        tab.muted = true
        XCTAssertEqual(try render(true), icon)
        tab.muted = false
        tab.stilled = true
        XCTAssertEqual(try render(true), icon)
        tab.stilled = false
        tab.pin = nil
        XCTAssertEqual(try render(true), icon)
    }

    func testFlyingNotesRenderDifferentFrames() throws {
        func render(_ seconds: Double) throws -> Data {
            let renderer = ImageRenderer(content: ZStack {
                RoundedRectangle(cornerRadius: 9).fill(.gray.opacity(0.15)).frame(width: 68, height: 30)
                Image(systemName: "play.circle.fill").font(.system(size: 17)).foregroundStyle(.blue)
                MusicPinFlyingNotes(seconds: seconds, icon: 17, room: 30, seed: 12, surface: .player)
                    .frame(width: 17, height: 17)
            }.frame(width: 68, height: 64))
            renderer.scale = 2
            return try XCTUnwrap(try XCTUnwrap(renderer.cgImage).dataProvider?.data as Data?)
        }
        XCTAssertEqual(try render(1.001), try render(1.020))
        XCTAssertNotEqual(try render(0.43), try render(0.82))
    }

    func testBackgroundPlayerCanDecorateAnUnpinnedMusicTab() throws {
        let tab = Search.Tab(drawing: ())
        tab.setAddressOptimistically(try XCTUnwrap(URL(string: "https://soundcloud.com/artist/track")))
        tab.noisy = true
        XCTAssertFalse(MusicPin.shows(tab: tab, enabled: true))
        XCTAssertTrue(MusicPin.shows(tab: tab, enabled: true, surface: .player))
        tab.pin = "S"
        XCTAssertTrue(MusicPin.shows(tab: tab, enabled: true))
        XCTAssertFalse(MusicPin.shows(tab: tab, enabled: true, playerVisible: true))
        XCTAssertTrue(MusicPin.shows(tab: tab, enabled: true, surface: .player, playerVisible: true))
        tab.pin = nil
        func render(_ enabled: Bool) throws -> Data {
            let renderer = ImageRenderer(content: ZStack {
                Image(systemName: "play.circle.fill").font(.system(size: 16))
                MusicPinFlight(tab: tab, icon: 16, room: 30, surface: .player)
                    .environment(\.musicPinNotes, enabled).environment(\.musicPinMotion, false)
            }.frame(width: 48, height: 38))
            renderer.scale = 2
            return try XCTUnwrap(try XCTUnwrap(renderer.cgImage).dataProvider?.data as Data?)
        }
        let plain = try render(false)
        XCTAssertNotEqual(try render(true), plain)
        tab.muted = true
        XCTAssertEqual(try render(true), plain)
        tab.muted = false
        tab.stilled = true
        XCTAssertEqual(try render(true), plain)
        tab.stilled = false
        tab.setAddressOptimistically(try XCTUnwrap(URL(string: "https://example.test/")))
        XCTAssertEqual(try render(true), plain)
    }

    func testMusicSwitchSharesIndicatorsRowAndRemainsFindable() throws {
        let line = try XCTUnwrap(SettingsIndex.item(MusicPin.key))
        let row = try XCTUnwrap(SettingsIndex.item("tabs.marks"))
        XCTAssertEqual(line.within, row.id)
        XCTAssertEqual(line.page, .tabs)
        XCTAssertTrue(line.advanced)
        XCTAssertFalse(SettingsIndex.drawn.contains { $0.id == line.id })
        XCTAssertTrue(SettingsIndex.lines(of: row.id).contains { $0.id == line.id })
        XCTAssertTrue(SettingsIndex.find("music notes").contains { $0.id == line.id })
        let prefs = Preferences()
        XCTAssertTrue(SettingsIndex.applies(line, prefs))
        XCTAssertFalse(SettingsIndex.drawnOnce([row, line], prefs).contains { $0.id == line.id })
        XCTAssertTrue(SettingsIndex.drawnOnce([line], prefs).contains { $0.id == line.id })
    }

    func testSwitchSettingsFileAndFolderSync() throws {
        let p = Preferences(), old = Store.settings.object(forKey: MusicPin.key)
        defer { Store.settings.set(old, forKey: MusicPin.key) }
        Store.settings.removeObject(forKey: MusicPin.key)
        let fresh = Preferences()
        XCTAssertFalse(fresh.musicPinNotes)
        XCTAssertEqual(SyncSettings.items(fresh, agreed: ["set:" + MusicPin.key: "true"])["set:" + MusicPin.key],
                       "true", "a fresh Mac does not undo another Mac's opt-in")
        XCTAssertNotNil(SettingsIndex.item(MusicPin.key))
        XCTAssertTrue(SettingsIndex.apply(MusicPin.key, true, to: p))
        XCTAssertEqual(SettingsIndex.values(p)[MusicPin.key] as? Bool, true)
        XCTAssertTrue(Preferences().musicPinNotes)
        let data = try JSONEncoder().encode(SettingsTransfer.Layout.capture(p))
        let settings = try JSONDecoder().decode(SettingsTransfer.Layout.self, from: data)
        p.musicPinNotes = false
        settings.apply(to: p)
        XCTAssertTrue(p.musicPinNotes)
        try JSONDecoder().decode(SettingsTransfer.Layout.self, from: Data("{}".utf8)).apply(to: p)
        XCTAssertTrue(p.musicPinNotes, "old files leave an existing choice untouched")
        let synced = SyncSettings.all.first { $0.key == MusicPin.key }
        XCTAssertNotNil(synced)
        XCTAssertTrue(SyncSettings.known.contains(MusicPin.key))
        XCTAssertEqual(synced?.read(p), "true")
        synced?.write(p, "false")
        XCTAssertFalse(p.musicPinNotes)
        synced?.write(p, "unknown")
        XCTAssertFalse(p.musicPinNotes)
    }
}
