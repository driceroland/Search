import XCTest
@testable import Search

/// Profiles (Profiles.swift): what each keeps apart in its files — its
/// spaces, its pins every space shows, its history — and what an older
/// Search finds there. WebKit stores are left to Tests/profiles.py, which
/// runs a hidden probe: made here they would land in xctest's own container.
@MainActor
final class ProfilesTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        TestWorld.enter()
    }

    private func def(_ letter: String) -> PinDef {
        PinDef(id: UUID(), letter: letter, home: "https://\(letter.lowercased()).example/", title: letter)
    }

    func testLaunchProfileAcceptsBothArgumentForms() {
        XCTAssertEqual(try? ProfileLaunchArguments.parse(["Search", "--profile", "Work"]).get(), "Work")
        XCTAssertEqual(try? ProfileLaunchArguments.parse(["Search", "--profile=Work"]).get(), "Work")
        XCTAssertEqual(try? ProfileLaunchArguments.parse(["Search"]).get(), nil)
    }

    func testLaunchProfileRejectsMissingEmptyAndRepeatedArguments() {
        XCTAssertEqual(ProfileLaunchArguments.parse(["Search", "--profile"]), .failure(.missingName))
        XCTAssertEqual(ProfileLaunchArguments.parse(["Search", "--profile", "--other"]), .failure(.missingName))
        XCTAssertEqual(ProfileLaunchArguments.parse(["Search", "--profile="]), .failure(.emptyName))
        XCTAssertEqual(ProfileLaunchArguments.parse(["Search", "--profile", "Work", "--profile=Home"]), .failure(.repeated))
    }

    func testLaunchProfileSelectsOrCreatesWithoutChangingCurrentSpace() {
        let currentSpace = Store.settings.object(forKey: "space.current")
        let existing = Profiles.shared.add(named: "Launch Existing")
        defer {
            LaunchProfile.clearForTesting()
            Profiles.shared.delete(existing.id)
        }

        LaunchProfile.configure(arguments: ["Search", "--profile", "launch existing"])
        XCTAssertEqual(LaunchProfile.profileID, existing.id)
        XCTAssertEqual(Store.settings.object(forKey: "space.current") as? String, currentSpace as? String)

        // The equals form also resolves an existing profile without regard
        // to the capitalization used when it was created.
        LaunchProfile.configure(arguments: ["Search", "--profile=LAUNCH EXISTING"])
        XCTAssertEqual(LaunchProfile.profileID, existing.id)

        // The separated form creates a profile that does not exist yet.
        LaunchProfile.configure(arguments: ["Search", "--profile", "Launch New"])
        let selected = try? XCTUnwrap(LaunchProfile.profileID)
        XCTAssertNotNil(selected)
        XCTAssertEqual(Profiles.shared.list.filter { $0.name == "Launch New" }.count, 1)
        if let selected = try? XCTUnwrap(LaunchProfile.profileID) {
            Profiles.shared.delete(selected)
        }
        XCTAssertEqual(Store.settings.object(forKey: "space.current") as? String, currentSpace as? String)
    }

    func testInvalidLaunchProfileDoesNotCreateOrSelectProfile() {
        let names = Profiles.shared.list.map(\.name)
        defer { LaunchProfile.clearForTesting() }

        for arguments in [
            ["Search", "--profile"],
            ["Search", "--profile="],
            ["Search", "--profile", "Temporary", "--profile=Other"],
        ] {
            LaunchProfile.configure(arguments: arguments)
            XCTAssertNil(LaunchProfile.profileID, "\(arguments)")
            XCTAssertNotNil(LaunchProfile.error, "\(arguments)")
        }

        XCTAssertEqual(Profiles.shared.list.map(\.name), names)
    }

    func testLaunchWithoutProfileClearsPreviousOverrideAndKeepsDefault() {
        let selected = Profiles.shared.add(named: "One-time override")
        defer {
            LaunchProfile.clearForTesting()
            Profiles.shared.delete(selected.id)
        }

        LaunchProfile.configure(arguments: ["Search", "--profile=One-time override"])
        XCTAssertEqual(LaunchProfile.profileID, selected.id)

        LaunchProfile.configure(arguments: ["Search"])
        XCTAssertNil(LaunchProfile.profileID)
        XCTAssertNil(LaunchProfile.error)
        let ordinary = Browser(record: nil)
        defer { ordinary.closeAll() }
        XCTAssertEqual(ordinary.profileID, Profile.personalID)
    }

    func testOrdinaryLaunchAfterNamedLaunchReturnsToSavedDefaultProfile() {
        let savedSpace = Store.settings.object(forKey: "space.current")
        Store.settings.set(Space.firstID.uuidString, forKey: "space.current")
        let selected = Profiles.shared.add(named: "One-time launch")
        defer {
            LaunchProfile.clearForTesting()
            Profiles.shared.delete(selected.id)
            if let savedSpace {
                Store.settings.set(savedSpace, forKey: "space.current")
            } else {
                Store.settings.removeObject(forKey: "space.current")
            }
        }

        LaunchProfile.configure(arguments: ["Search", "--profile", selected.name])
        XCTAssertEqual(LaunchProfile.profileID, selected.id)
        LaunchProfile.clearForTesting() // The next process has no --profile override.

        let ordinary = Browser(record: nil)
        defer { ordinary.closeAll() }
        XCTAssertEqual(ordinary.profileID, Profile.personalID)
        XCTAssertEqual(Store.settings.string(forKey: "space.current"), Space.firstID.uuidString)
    }

    func testSharedPinsKeepEachProfileApartAndPersonalWhereItWas() throws {
        let other = UUID()
        let mine = [def("A")], theirs = [def("B")]
        let data = try XCTUnwrap(Pins.encode(bySpace: [:], shared: mine, others: [other: theirs]))
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        // Personal's under "shared", as 1.0.4 to 1.0.6 wrote and read them.
        XCTAssertNotNil(raw["shared"])
        XCTAssertNotNil(raw["shared:\(other.uuidString)"])
        let lists = Pins.sharedLists(data)
        XCTAssertEqual(lists[Profile.personalID], mine)
        XCTAssertEqual(lists[other], theirs)
        // An older reader takes the other profile's key for no space.
        XCTAssertEqual(Pins.decode(data)?.shared, mine)
        XCTAssertEqual(Pins.decode(data)?.bySpace.isEmpty, true)
    }

    func testSpacesFromBeforeProfilesAreAllPersonal() throws {
        let work = Space(id: UUID(), name: "Work", colour: 0, sharesSignIns: false)
        Spaces.write([Space(id: Space.firstID, name: "Personal", colour: 0), work])
        XCTAssertEqual(Spaces.read(profile: Profile.personalID).map(\.id), [Space.firstID, work.id])
        // A space with sign-ins of its own keeps them, inside Personal.
        XCTAssertEqual(Spaces.known[work.id]?.sharesSignIns, false)
        XCTAssertEqual(Spaces.profile(of: work.id), Profile.personalID)
        // Nothing written about profiles until there is a second one.
        XCTAssertFalse(FileManager.default.fileExists(atPath: Store.file("profiles.json").path))
        XCTAssertEqual(Profiles.read().map(\.id), [Profile.personalID])
    }

    func testTheHomeSpaceCanBeMovedAndTheOrderSurvives() throws {
        Store.settings.removeObject(forKey: "spaces.orderKept")
        let work = Space(id: UUID(), name: "Work", colour: 0, sharesSignIns: false)
        // A file from before the order was kept had the home first.
        Spaces.write([Space.first(), work])
        XCTAssertEqual(Spaces.read(profile: Profile.personalID).map(\.id), [Space.firstID, work.id])

        // The user's first reorder is written in that order and marks the
        // setting; a later read must not put the special first space back.
        Store.settings.set(true, forKey: "spaces.orderKept")
        Spaces.write([work, Space.first()])
        XCTAssertEqual(Spaces.read(profile: Profile.personalID).map(\.id), [work.id, Space.firstID])
    }

    func testSettingsProfileMovesPersistAndChangeMergedSpaceOrder() {
        let orderKept = Store.settings.object(forKey: "spaces.orderKept")
        defer { Store.settings.set(orderKept, forKey: "spaces.orderKept") }
        let made = Profiles.shared.add(named: "Ordered profile")
        defer { Profiles.shared.delete(made.id) }
        let second = Space(id: UUID(), name: "Second", colour: 0, profile: made.id)
        Spaces.write(Spaces.read() + [second])
        let prefs = Shared.prefs
        let oneWindow = prefs.profilesInOneWindow
        defer { prefs.profilesInOneWindow = oneWindow }
        prefs.profilesInOneWindow = true
        let browser = Browser(record: WindowRecord(space: Space.firstID))
        defer { browser.closeAll() }

        let before = Profiles.shared.list.map(\.id)
        Profiles.shared.move(made.id, by: -1)
        var expected = before
        expected.swapAt(expected.count - 1, expected.count - 2)
        XCTAssertEqual(Profiles.shared.list.map(\.id), expected)
        XCTAssertEqual(Profiles.read().map(\.id), expected)
        let expectedSpaces = expected.flatMap { Spaces.read(profile: $0).map(\.id) }
        XCTAssertEqual(browser.everySpace.map(\.id), expectedSpaces)
    }

    func testAFileWithoutTheFirstSpaceStillLeavesItsHomeReachable() throws {
        Store.settings.removeObject(forKey: "spaces.orderKept")
        let work = Space(id: UUID(), name: "Work", colour: 0, sharesSignIns: false)
        Spaces.write([work])
        let spaces = Spaces.read(profile: Profile.personalID)
        XCTAssertEqual(spaces.map(\.id), [Space.firstID, work.id])
        XCTAssertTrue(spaces.contains { $0.id == Space.firstID })
    }

    func testDuplicateHomeEntriesKeepOneHomeInItsChosenPlace() {
        let home = Space(id: Space.firstID, name: "Personal renamed", colour: 1)
        let duplicate = Space(id: Space.firstID, name: "Stray", colour: 2)
        let work = Space(id: UUID(), name: "Work", colour: 0)
        for marked in [false, true] {
            Store.settings.set(marked, forKey: "spaces.orderKept")
            for saved in [[home, work, duplicate], [work, home, duplicate]] {
                Spaces.write(saved)
                let loaded = Spaces.read(profile: Profile.personalID)
                let expected = saved[0].isFirst ? [Space.firstID, work.id] : [work.id, Space.firstID]
                XCTAssertEqual(loaded.map(\.id), expected)
                XCTAssertEqual(loaded.filter(\.isFirst).count, 1)
                XCTAssertEqual(loaded.first(where: \.isFirst)?.name, home.name)
            }
        }
    }

    func testAnExistingOrderedFileIsNotRewrittenByTheNewReader() throws {
        Store.settings.removeObject(forKey: "spaces.orderKept")
        let work = Space(id: UUID(), name: "Work", colour: 0, sharesSignIns: false)
        let another = Profiles.shared.add(named: "Elsewhere")
        defer { Profiles.shared.delete(another.id) }
        let elsewhere = try XCTUnwrap(Spaces.read(profile: another.id).first)
        // The old reader always put the home first. A second profile's home
        // moved within its own block shows that the old writer had persisted
        // a user's order, which this reader must keep.
        let anotherSecond = Space(id: UUID(), name: "Elsewhere Two", colour: 0,
                                  sharesSignIns: true, profile: another.id)
        Spaces.write([Space.first(), work, anotherSecond, elsewhere])
        XCTAssertEqual(Spaces.read(profile: Profile.personalID).map(\.id), [Space.firstID, work.id])
        XCTAssertEqual(Spaces.read(profile: another.id).map(\.id), [anotherSecond.id, elsewhere.id])
    }

    func testAProfilesHomeSpaceIsHomeWhereverItSits() throws {
        let made = Profiles.shared.add(named: "Ordered")
        defer { Profiles.shared.delete(made.id) }
        let second = Space(id: UUID(), name: "Second", colour: 0,
                           sharesSignIns: true, profile: made.id)
        Spaces.write(Spaces.read() + [second])
        Store.settings.removeObject(forKey: "spaces.orderKept")
        let home = try XCTUnwrap(Spaces.read(profile: made.id).first { $0.id == made.home })
        var all = Spaces.read().filter { $0.profileID != made.id }
        all += [second, home]
        Spaces.write(all)
        XCTAssertEqual(Spaces.read(profile: made.id).map(\.id), [second.id, made.home])
    }

    func testASpacesOffWindowOpensOnTheMovedHome() throws {
        Store.settings.removeObject(forKey: "spaces.orderKept")
        let work = Space(id: UUID(), name: "Work", colour: 0, sharesSignIns: false)
        Spaces.write([work, Space.first()])
        let prefs = Shared.prefs
        let previous = prefs.usesSpaces
        defer { prefs.usesSpaces = previous }
        prefs.usesSpaces = false
        let browser = Browser(record: nil)
        defer { browser.closeAll() }
        XCTAssertEqual(browser.spaces.map(\.id), [work.id, Space.firstID])
        XCTAssertEqual(browser.spaceID, Space.firstID,
                       "with spaces off, the window must use the profile home, not the leftmost space")
    }

    func testANewProfileHasItsOwnSpacesHistoryAndBookmarks() throws {
        let made = Profiles.shared.add(named: "Raycast")
        defer { Profiles.shared.delete(made.id) }
        XCTAssertTrue(Profiles.shared.several)
        let theirs = Spaces.read(profile: made.id)
        XCTAssertEqual(theirs.map(\.id), [made.home])
        XCTAssertEqual(theirs.first?.sharesSignIns, true)
        XCTAssertFalse(Spaces.read(profile: Profile.personalID).contains { $0.id == made.home })
        XCTAssertEqual(Spaces.profile(of: made.home), made.id)

        let url = try XCTUnwrap(URL(string: "https://only-raycast.example/"))
        Profiles.history(made.id).record(url, title: "Raycast only")
        XCTAssertTrue(Profiles.history(made.id).everything().contains { $0.url == url })
        XCTAssertFalse(Profiles.history(Profile.personalID).everything().contains { $0.url == url })
        XCTAssertFalse(Profiles.history(Profile.personalID).suggestions(for: "only-ray").contains { $0.url == url })
        XCTAssertFalse(Profiles.bookmarks(made.id) === Profiles.bookmarks(Profile.personalID))
    }

    func testDeletingAProfileTakesItsSpacesAndFiles() throws {
        let made = Profiles.shared.add(named: "Gone")
        let url = try XCTUnwrap(URL(string: "https://gone.example/"))
        Profiles.history(made.id).record(url, title: "Gone")
        Profiles.history(made.id).settle()
        Profiles.shared.delete(made.id)
        Disk.drain()
        // The save waits a moment (History.save); it must not bring the file back.
        let pause = expectation(description: "save window")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { pause.fulfill() }
        wait(for: [pause], timeout: 4)
        Disk.drain()
        XCTAssertFalse(Profiles.shared.list.contains { $0.id == made.id })
        XCTAssertTrue(Spaces.read(profile: made.id).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: Store.file("history-\(made.id.uuidString).json").path))
        XCTAssertFalse(Profiles.history(made.id).everything().contains { $0.url == url }, "a deleted profile's history is not read back")
    }
}
