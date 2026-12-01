import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A pinned square's icon that would fade into it gets a plate of the other
/// kind (idea 1454): a pale icon on the light square a dark one, a dark
/// icon on the dark square a light one. Measured once per icon and kept.
/// Rendered offscreen in an NSHostingView that is never put in a window.
@MainActor
final class IconBackdropTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func icon(_ colour: NSColor, ring: NSColor? = nil) -> NSImage {
        NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            colour.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2)).fill()
            if let ring {
                ring.setStroke()
                let path = NSBezierPath(ovalIn: rect.insetBy(dx: 3, dy: 3))
                path.lineWidth = 4
                path.stroke()
            }
            return true
        }
    }

    func testWhichIconsGetAPlate() {
        let white = icon(.white), yellow = icon(NSColor(srgbRed: 1, green: 0.93, blue: 0.3, alpha: 1))
        let black = icon(.black), navy = icon(NSColor(srgbRed: 0.05, green: 0.07, blue: 0.2, alpha: 1))
        let red = icon(NSColor(srgbRed: 0.85, green: 0.1, blue: 0.1, alpha: 1))
        let blue = icon(NSColor(srgbRed: 0.1, green: 0.35, blue: 0.9, alpha: 1))
        XCTAssertEqual(IconBackdrop.kind(for: white, dark: false), .dark)
        XCTAssertEqual(IconBackdrop.kind(for: yellow, dark: false), .dark)
        XCTAssertNil(IconBackdrop.kind(for: white, dark: true))
        XCTAssertEqual(IconBackdrop.kind(for: black, dark: true), .light)
        XCTAssertEqual(IconBackdrop.kind(for: navy, dark: true), .light)
        XCTAssertNil(IconBackdrop.kind(for: black, dark: false))
        for plain in [red, blue] {
            XCTAssertNil(IconBackdrop.kind(for: plain, dark: false), "A strong colour reads on either")
            XCTAssertNil(IconBackdrop.kind(for: plain, dark: true))
        }
        let template = icon(.black)
        template.isTemplate = true
        XCTAssertNil(IconBackdrop.kind(for: template, dark: true), "Search's own symbols take the row's ink")
        // X's icon: a white cross on its own black tile reads on the dark
        // square, and the yellow badge with a black glyph on the light one.
        let x = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
            NSColor.white.setStroke()
            for (a, b) in [(NSPoint(x: 8, y: 8), NSPoint(x: 24, y: 24)), (NSPoint(x: 8, y: 24), NSPoint(x: 24, y: 8))] {
                let line = NSBezierPath(); line.move(to: a); line.line(to: b); line.lineWidth = 4; line.stroke()
            }
            return true
        }
        XCTAssertNil(IconBackdrop.kind(for: x, dark: true), "A tile that carries its own light glyph reads")
        let badge = icon(NSColor(srgbRed: 1, green: 0.93, blue: 0.3, alpha: 1), ring: .black)
        XCTAssertNil(IconBackdrop.kind(for: badge, dark: false), "A pale badge with a dark ring reads")
        // A small "c" in a circle on the site's own white tile: the tile is
        // its edge, so no dark plate (it drew a black frame round it).
        let tile = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            NSColor.white.setFill(); rect.fill()
            NSColor(white: 0.15, alpha: 1).setStroke()
            let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 11, dy: 11)); ring.lineWidth = 1; ring.stroke()
            return true
        }
        XCTAssertNil(IconBackdrop.kind(for: tile, dark: false), "A white tile carries its own edge")
        // Google's coloured G and a green circle read by their colours.
        let g = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { _ in
            let colours: [NSColor] = [.systemRed, .systemYellow, .systemGreen, .systemBlue]
            for (i, c) in colours.enumerated() {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: NSPoint(x: 16, y: 16), radius: 11, startAngle: CGFloat(i) * 80 + 30, endAngle: CGFloat(i + 1) * 80 + 30)
                arc.lineWidth = 6; c.setStroke(); arc.stroke()
            }
            return true
        }
        XCTAssertNil(IconBackdrop.kind(for: g, dark: false), "A coloured G reads on the light square")
        let green = icon(NSColor(srgbRed: 0.12, green: 0.84, blue: 0.38, alpha: 1))
        XCTAssertNil(IconBackdrop.kind(for: green, dark: false), "A green circle reads by its colour")
        let empty = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in true }
        XCTAssertNil(IconBackdrop.kind(for: empty, dark: false), "Nothing opaque, nothing to judge")
    }

    func testMeasuredOncePerIcon() {
        let pale = icon(.white)
        let before = IconBackdrop.measured
        for dark in [false, true, false, true] { _ = IconBackdrop.kind(for: pale, dark: dark) }
        XCTAssertEqual(IconBackdrop.measured, before + 1)
        _ = IconBackdrop.kind(for: icon(.white), dark: false)
        XCTAssertEqual(IconBackdrop.measured, before + 2, "Another image is measured for itself")
    }

    /// Drawn as a pinned square draws it: the plate shows round a pale icon
    /// on the light square, and nothing is drawn round a plain one or where
    /// the square isn't a pin's.
    func testThePlateIsDrawn() throws {
        _ = NSApplication.shared
        let pale = icon(.white)
        let lit = try picture(Mark(icon: pale, letter: "", size: 16, backdrop: true), dark: false)
        let bare = try picture(Mark(icon: pale, letter: "", size: 16, backdrop: false), dark: false)
        // Just outside the icon's own 16 points, inside the plate.
        XCTAssertLessThan(brightness(lit, 3, 12), 0.6, "A dark plate round a white icon")
        XCTAssertEqual(brightness(bare, 3, 12), 1, accuracy: 0.02, "No plate unless asked for")
        let night = try picture(Mark(icon: icon(.black), letter: "", size: 16, backdrop: true), dark: true)
        XCTAssertGreaterThan(brightness(night, 3, 12), 0.6, "A light plate round a black icon in the dark")
        let red = try picture(Mark(icon: icon(NSColor(srgbRed: 0.85, green: 0.1, blue: 0.1, alpha: 1)), letter: "", size: 16, backdrop: true), dark: false)
        XCTAssertEqual(brightness(red, 3, 12), 1, accuracy: 0.02, "A red icon keeps the bare square")
    }

    /// The mark centred on 24 points of the look's own ground (white, or
    /// black), so the plate's 2.24 points either side show at x = 3.
    private func picture(_ mark: Mark, dark: Bool) throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: mark
            .frame(width: 24, height: 24)
            .background(dark ? Color.black : Color.white)
            .environment(\.colorScheme, dark ? .dark : .light))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = NSRect(x: 0, y: 0, width: 24, height: 24)
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    private func brightness(_ rep: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) -> CGFloat {
        let scale = CGFloat(rep.pixelsWide) / rep.size.width
        return rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB)?.brightnessComponent ?? -1
    }
}
