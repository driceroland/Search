import SwiftUI
import WebKit

// A tab whose page has the camera or the microphone says so on the tab,
// with a way to pause each (#870, #2023): a camera and a microphone before
// its title, in the column's rows, the row across the top and the column of
// icons. Live, each wears macOS's own colour for it (green for the camera,
// orange for the microphone, as its dots in the menu bar); paused, it is
// struck through and quiet. A press pauses it or brings it back: the page
// keeps the device, and its picture or its sound stops meanwhile, as a
// call's own buttons do (Tab.pauseCamera). The same in the tab's
// right-click menu. Closing the tab ends both, as before.
//
// WebKit's own states, cameraCaptureState and microphoneCaptureState, say
// all of it; nothing runs in the page. Nothing is drawn while neither is in
// use.

struct CaptureSign: View {
    @ObservedObject var tab: Tab
    /// The row's own colour, for what is paused.
    var colour: Color = Palette.muted

    var body: some View {
        if tab.capture.camera != .none {
            mark(
                live: tab.capture.camera == .active,
                on: "video.fill",
                off: "video.slash.fill",
                tint: Color(nsColor: .systemGreen),
                label: tab.capture.camera == .active ? "Pause Camera" : "Resume Camera"
            ) {
                tab.pauseCamera(tab.capture.camera == .active)
            }
        }
        if tab.capture.microphone != .none {
            mark(
                live: tab.capture.microphone == .active,
                on: "mic.fill",
                off: "mic.slash.fill",
                tint: Color(nsColor: .systemOrange),
                label: tab.capture.microphone == .active ? "Pause Microphone" : "Resume Microphone"
            ) {
                tab.pauseMicrophone(tab.capture.microphone == .active)
            }
        }
    }

    private func mark(
        live: Bool,
        on: String,
        off: String,
        tint: Color,
        label: String,
        act: @escaping () -> Void
    ) -> some View {
        Button(action: act) {
            Image(systemName: live ? on : off)
                .font(.system(size: 9))
                .foregroundStyle(live ? tint : colour.opacity(0.7))
                .frame(width: Metrics.tabGlyph, height: Metrics.tabGlyph)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    /// How many marks it draws, for the room a title has left.
    static func count(_ tab: Tab) -> Int {
        (tab.capture.camera != .none ? 1 : 0) + (tab.capture.microphone != .none ? 1 : 0)
    }

    /// For a tile's tooltip.
    static func words(_ tab: Tab) -> [String] {
        var said: [String] = []
        switch tab.capture.camera {
        case .active:
            said.append("Using the camera")
        case .muted:
            said.append("Camera paused")
        default:
            break
        }
        switch tab.capture.microphone {
        case .active:
            said.append("Using the microphone")
        case .muted:
            said.append("Microphone paused")
        default:
            break
        }
        return said
    }
}

/// The column of icons' tiles: one dot in the corner while a device is
/// live (green, or orange for the microphone alone), the tile having no
/// room for two marks to press. Pausing is the tab's right-click menu's.
struct CaptureDot: View {
    @ObservedObject var tab: Tab

    var body: some View {
        if tab.capture.camera == .active || tab.capture.microphone == .active {
            Circle()
                .fill(Color(nsColor: tab.capture.camera == .active ? .systemGreen : .systemOrange))
                .frame(width: 6, height: 6)
                .overlay(Circle().strokeBorder(Palette.ground, lineWidth: 1))
                .padding(4)
                .allowsHitTesting(false)
        }
    }
}

/// The tab's right-click menu: Pause Camera, Pause Microphone, or bring
/// them back, while the page has them.
struct CaptureMenuItems: View {
    @ObservedObject var tab: Tab

    var body: some View {
        if tab.capture.camera != .none {
            Button(tab.capture.camera == .active ? "Pause Camera" : "Resume Camera") {
                tab.pauseCamera(tab.capture.camera == .active)
            }
        }
        if tab.capture.microphone != .none {
            Button(tab.capture.microphone == .active ? "Pause Microphone" : "Resume Microphone") {
                tab.pauseMicrophone(tab.capture.microphone == .active)
            }
        }
    }
}
