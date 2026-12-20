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
                let line = NSBezierPath()
                line.move(to: a)
                line.line(to: b)
                line.lineWidth = 4
                line.stroke()
            }
            return true
        }
        XCTAssertNil(IconBackdrop.kind(for: x, dark: true), "A tile that carries its own light glyph reads")
        let badge = icon(NSColor(srgbRed: 1, green: 0.93, blue: 0.3, alpha: 1), ring: .black)
        XCTAssertNil(IconBackdrop.kind(for: badge, dark: false), "A pale badge with a dark ring reads")
        // A small "c" in a circle on the site's own white tile: the tile is
        // its edge, so no dark plate (it drew a black frame round it).
        let tile = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor(white: 0.15, alpha: 1).setStroke()
            let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 11, dy: 11))
            ring.lineWidth = 1
            ring.stroke()
            return true
        }
        XCTAssertNil(IconBackdrop.kind(for: tile, dark: false), "A white tile carries its own edge")
        // Google's coloured G and a green circle read by their colours.
        let g = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { _ in
            let colours: [NSColor] = [.systemRed, .systemYellow, .systemGreen, .systemBlue]
            for (i, c) in colours.enumerated() {
                let arc = NSBezierPath()
                arc.appendArc(
                    withCenter: NSPoint(x: 16, y: 16),
                    radius: 11,
                    startAngle: CGFloat(i) * 80 + 30,
                    endAngle: CGFloat(i + 1) * 80 + 30
                )
                arc.lineWidth = 6
                c.setStroke()
                arc.stroke()
            }
            return true
        }
        XCTAssertNil(IconBackdrop.kind(for: g, dark: false), "A coloured G reads on the light square")
        let green = icon(NSColor(srgbRed: 0.12, green: 0.84, blue: 0.38, alpha: 1))
        XCTAssertNil(IconBackdrop.kind(for: green, dark: false), "A green circle reads by its colour")
        let empty = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in true }
        XCTAssertNil(IconBackdrop.kind(for: empty, dark: false), "Nothing opaque, nothing to judge")
    }

    /// `border(of:)`: each colour stays where it sits in the icon; clear
    /// pixels and margins don't count, a tile does.
    func testBorder() async throws {
        /// Unpremultiplied red, green, blue and alpha at each pixel.
        func border(_ image: NSImage) async throws -> (Double, Double) -> [Double] {
            let made = await IconBackdrop.border(of: image)
            let picture = try XCTUnwrap(made)
            XCTAssertEqual(picture.width, 128)
            XCTAssertEqual(picture.height, 128)
            var bytes = [UInt8](repeating: 0, count: 128 * 128 * 4)
            let context = try XCTUnwrap(CGContext(
                data: &bytes,
                width: 128,
                height: 128,
                bitsPerComponent: 8,
                bytesPerRow: 512,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(picture, in: CGRect(x: 0, y: 0, width: 128, height: 128))
            // x and y from 0 to 1 across the square, y down.
            return { x, y in
                let index = (min(127, Int(y * 128)) * 128 + min(127, Int(x * 128))) * 4
                let a = Double(bytes[index + 3]) / 255
                return (0..<3).map { a > 0 ? Double(bytes[index + $0]) / 255 / a : 0 } + [a]
            }
        }
        /// Round the edge of the square, where the border shows.
        let edge: [(Double, Double)] = [(0, 0), (0.5, 0), (1, 0), (1, 0.5), (1, 1), (0.5, 1), (0, 1), (0, 0.5)]
        func red(_ c: [Double]) -> Bool {
            c[0] > c[2] + 0.3 && c[0] > c[1] + 0.3
        }
        func blue(_ c: [Double]) -> Bool {
            c[2] > c[0] + 0.3
        }
        func drawn(width: CGFloat = 32, _ paint: @escaping (NSRect) -> Void) -> NSImage {
            NSImage(size: NSSize(width: width, height: 32), flipped: false) { rect in
                paint(rect)
                return true
            }
        }

        let solid = try await border(drawn {
            NSColor.red.setFill()
            $0.fill()
        })
        XCTAssertTrue(
            edge.allSatisfy { red(solid($0.0, $0.1)) && solid($0.0, $0.1)[3] > 0.99 },
            "red all round, in full"
        )

        // AppKit's y points up, so the first colour is the top half.
        let across = try await border(drawn { _ in
            NSColor.red.setFill()
            NSRect(x: 0, y: 16, width: 32, height: 16).fill()
            NSColor.blue.setFill()
            NSRect(x: 0, y: 0, width: 32, height: 16).fill()
        })
        XCTAssertTrue(
            [0, 0.5, 1].allSatisfy { red(across($0, 0)) && blue(across($0, 1)) },
            "red along the top, blue the foot"
        )
        let sideways = try await border(drawn { _ in
            NSColor.red.setFill()
            NSRect(x: 0, y: 0, width: 16, height: 32).fill()
            NSColor.blue.setFill()
            NSRect(x: 16, y: 0, width: 16, height: 32).fill()
        })
        // The same icon turned on its side gives the same border turned on its side.
        for x in stride(from: 0.0, through: 1, by: 0.125) {
            for y in stride(from: 0.0, through: 1, by: 0.125) {
                for channel in 0..<3 {
                    XCTAssertEqual(across(x, y)[channel], sideways(y, x)[channel], accuracy: 2 / 255)
                }
            }
        }

        // A thin black cross on clear: its black, not thinned by the clear round it.
        let thin = try await border(drawn { _ in
            NSColor.black.setFill()
            NSRect(x: 15, y: 0, width: 2, height: 32).fill()
            NSRect(x: 0, y: 15, width: 32, height: 2).fill()
        })
        XCTAssertTrue(edge.allSatisfy { thin($0.0, $0.1)[3] > 0.99 && thin($0.0, $0.1)[0] < 0.1 }, "black all round")

        // The same two colours with clear margins round them: trimmed first,
        // so the same border, its edges not muddied by the colours inside.
        let full = try await border(drawn { _ in
            NSColor.red.setFill()
            NSRect(x: 0, y: 0, width: 16, height: 32).fill()
            NSColor.blue.setFill()
            NSRect(x: 16, y: 0, width: 16, height: 32).fill()
        })
        let margined = try await border(drawn { _ in
            NSColor.red.setFill()
            NSRect(x: 8, y: 8, width: 8, height: 16).fill()
            NSColor.blue.setFill()
            NSRect(x: 16, y: 8, width: 8, height: 16).fill()
        })
        for (x, y) in edge {
            for channel in 0..<3 {
                XCTAssertEqual(
                    full(x, y)[channel],
                    margined(x, y)[channel],
                    accuracy: 0.03,
                    "at \(x), \(y)"
                )
            }
        }

        // A wide logo (YouTube's 7:5) on a wide canvas: red all round.
        let wide = try await border(drawn(width: 48) { _ in
            NSColor.red.setFill()
            NSRect(x: 4, y: 6, width: 40, height: 20).fill()
        })
        XCTAssertTrue(edge.allSatisfy { red(wide($0.0, $0.1)) }, "a wide logo's colour all round")

        // A black logo on its own white tile, as Apple's: a light grey border.
        let tile = try await border(drawn { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: 10, y: 8, width: 12, height: 16)).fill()
        })
        for (x, y) in edge {
            let c = tile(x, y)
            XCTAssertEqual(c[0], c[2], accuracy: 0.02, "grey, not tinted")
            XCTAssertTrue(c[0] > 0.6 && c[0] < 0.97, "light grey, not white or black: \(c[0])")
        }

        // Four colours in four corners, as Gemini's: each corner keeps its own.
        let four = try await border(drawn { _ in
            NSColor.red.setFill()
            NSRect(x: 0, y: 16, width: 16, height: 16).fill()
            NSColor.blue.setFill()
            NSRect(x: 16, y: 16, width: 16, height: 16).fill()
            NSColor.green.setFill()
            NSRect(x: 0, y: 0, width: 16, height: 16).fill()
            NSColor.yellow.setFill()
            NSRect(x: 16, y: 0, width: 16, height: 16).fill()
        })
        XCTAssertTrue(red(four(0, 0)) && blue(four(1, 0)), "red top left, blue top right")
        XCTAssertTrue(four(0, 1)[1] > four(0, 1)[0] + 0.3, "green bottom left")
        XCTAssertTrue(
            four(1, 1)[0] > 0.7 && four(1, 1)[1] > 0.7 && four(1, 1)[2] < four(1, 1)[1] - 0.4,
            "yellow bottom right"
        )
    }

    /// The border is made only when asked for, once per icon: the plate's
    /// measure, which every pinned square takes, doesn't make it. Two squares
    /// asking at once wait for the same one.
    func testBorderOnlyWhenAsked() async {
        let red = icon(.red)
        let before = IconBackdrop.bordersMade
        _ = IconBackdrop.kind(for: red, dark: false)
        XCTAssertEqual(IconBackdrop.bordersMade, before, "the switch off, no border")
        guard case .idle = IconBackdrop.entry(for: red).state else {
            return XCTFail("made before it was asked for")
        }
        async let first = IconBackdrop.border(of: red)
        async let second = IconBackdrop.border(of: red)
        let (a, b) = await (first, second)
        let again = await IconBackdrop.border(of: red)
        XCTAssertNotNil(a)
        XCTAssertTrue(a === b && b === again, "one picture, made once")
        XCTAssertEqual(IconBackdrop.bordersMade, before + 1)
        guard case .made(let kept?) = IconBackdrop.entry(for: red).state, kept === a else {
            return XCTFail("kept")
        }
    }

    /// The picture goes with its icon, not kept for a gone one.
    func testBorderGoesWithItsIcon() async {
        weak var border: IconBackdrop.Border?
        do {
            let red = icon(.red)
            _ = await IconBackdrop.border(of: red)
            border = IconBackdrop.entry(for: red)
        }
        XCTAssertNil(border)
    }

    func testMeasuredOncePerIcon() {
        let pale = icon(.white)
        let before = IconBackdrop.measured
        for dark in [false, true, false, true] {
            _ = IconBackdrop.kind(for: pale, dark: dark)
        }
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
        let red = try picture(
            Mark(
                icon: icon(NSColor(srgbRed: 0.85, green: 0.1, blue: 0.1, alpha: 1)),
                letter: "",
                size: 16,
                backdrop: true
            ),
            dark: false
        )
        XCTAssertEqual(brightness(red, 3, 12), 1, accuracy: 0.02, "A red icon keeps the bare square")
    }

    /// The mark centred on 24 points of the look's own ground (white, or
    /// black), so the plate's 2.24 points either side show at x = 3.
    private func picture(_ mark: Mark, dark: Bool) throws -> NSBitmapImageRep {
        let host = NSHostingView(
            rootView: mark
                .frame(width: 24, height: 24)
                .background(dark ? Color.black : Color.white)
                .environment(\.colorScheme, dark ? .dark : .light)
        )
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
