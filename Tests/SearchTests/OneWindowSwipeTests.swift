import AppKit
import XCTest
@testable import Search

/// Profiles in one window: a swipe to another profile's space slides as in
/// #2026. Nothing of that profile is drawn past the last space before the
/// fingers let go, its rows glide in once its window has taken this one's
/// place, and its window is made out of sight as the stroke sets off. #2171
/// drew that profile's rows during the stroke and let them land in place;
/// the switch read as a cut, with a flash of the profile left behind, and
/// the first switch to each profile stood still with the column empty.
/// These fail if that comes back; change them only with a new way of
/// switching that has been watched on a trackpad.
@MainActor
final class OneWindowSwipeTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var motion: Bool?

    override func setUp() {
        super.setUp()
        motion = Motion.testReduceMotion
        // A profile switch can open a Personal window as well as the
        // two being exercised. Run last, after the profiles are removed.
        let existing = Set(Browsers.all.map(ObjectIdentifier.init))
        addTeardownBlock {
            for browser in Browsers.all where !existing.contains(ObjectIdentifier(browser)) {
                Browsers.discard(browser)
            }
        }
        Motion.testReduceMotion = false
    }

    override func tearDown() {
        Motion.testReduceMotion = motion
        super.tearDown()
    }

    /// Two new profiles, the last two in the list, and a window of the first
    /// at its only space: the last one, with the second profile past it.
    private func atTheLastSpace() -> (window: Browser, next: Profile) {
        let first = Profiles.shared.add(named: "Swipe from")
        let next = Profiles.shared.add(named: "Swipe to")
        addTeardownBlock {
            Profiles.shared.delete(next.id)
            Profiles.shared.delete(first.id)
        }
        let prefs = Shared.prefs
        let (oneWindow, spaces, glides) = (prefs.profilesInOneWindow, prefs.usesSpaces, SpaceSwipe.glidesHidden)
        addTeardownBlock {
            prefs.profilesInOneWindow = oneWindow
            prefs.usesSpaces = spaces
            SpaceSwipe.glidesHidden = glides
        }
        prefs.profilesInOneWindow = true
        prefs.usesSpaces = true
        SpaceSwipe.glidesHidden = true
        let window = Browser(record: WindowRecord(space: first.home))
        window.tucked = true
        Browsers.open(window, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        return (window, next)
    }

    private func windows(of profile: Profile) -> [Browser] {
        Browsers.all.filter { $0.profileID == profile.id }
    }

    /// Drawn past the last space, the other profile's rows were carried into
    /// place and its window came in with nothing left to glide (#2171).
    func testNothingOfAnotherProfileIsDrawnPastTheLastSpace() {
        let (window, next) = atTheLastSpace()
        XCTAssertEqual(window.profileBeyond(1), next.id, "the next profile is past the last space")
        window.lookBeyond()
        XCTAssertNil(window.beyondPage(1), "nothing of it drawn before the fingers let go")
        XCTAssertNil(window.beyondPage(-1))
    }

    /// Made only as the fingers let go, the first switch to each profile
    /// stood still through it, the column empty.
    func testAStrokeFromTheLastSpaceMakesTheNextProfilesWindowOutOfSight() throws {
        let (window, next) = atTheLastSpace()
        XCTAssertTrue(windows(of: next).isEmpty)
        window.makeBeyond()
        let made = try XCTUnwrap(windows(of: next).first, "made as the stroke sets off")
        XCTAssertTrue(made.tucked, "out of sight until the switch")
        XCTAssertEqual(windows(of: next).count, 1)
        window.makeBeyond()
        XCTAssertEqual(windows(of: next).count, 1, "a second stroke makes no other")
    }

    /// The rows go out and that profile's come in from the side of the
    /// swipe, never standing in place (#2026).
    func testASwipeToAnotherProfileGlidesItsRowsIn() throws {
        let (window, next) = atTheLastSpace()
        SpaceSwipe.switchProfile(window, to: next.home, arriving: 1)
        let front = try XCTUnwrap(OneWindow.head(of: window))
        XCTAssertEqual(front.profileID, next.id)
        XCTAssertEqual(front.spaceID, next.home)
        XCTAssertEqual(front.spaceStep, 1)
        XCTAssertEqual(
            front.spaceSwipe,
            SpaceSwipe.page(front) * SpaceSwipe.profileGap,
            "out to the side, to glide in"
        )
    }

    /// The window made out of sight sets up its column mid-stroke; had it
    /// taken the stroke, the window on screen kept its rows out.
    func testAWindowOutOfSightDoesNotTakeTheStroke() {
        let shown = Browser(record: WindowRecord(space: Space.firstID))
        let hidden = Browser(record: WindowRecord(space: Space.firstID))
        hidden.tucked = true
        SpaceSwipe.shared.start(for: shown)
        SpaceSwipe.shared.start(for: hidden)
        XCTAssertTrue(SpaceSwipe.shared.browser === shown)
    }
}
