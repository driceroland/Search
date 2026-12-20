import AppKit
import SwiftUI

/// Where a scroll view was read to, said as it moves and given back when
/// the view is drawn again. A Settings tab is drawn only while it is the
/// tab on screen: gone to another tab and back, it was a new scroll view,
/// at its top, however far down the section had been read (reported by
/// email). Put in the scroll view's content, as its background: the scroll
/// view SwiftUI draws on the Mac is an NSScrollView, found from here.
struct ScrollKept: NSViewRepresentable {
    /// How far down it was, to go back to as it appears.
    let offset: CGFloat?
    /// Each move, with how far down it is now.
    let moved: (CGFloat) -> Void

    func makeNSView(context: Context) -> ScrollKeeper {
        let keeper = ScrollKeeper()
        keeper.pending = offset
        keeper.moved = moved
        return keeper
    }

    func updateNSView(_ keeper: ScrollKeeper, context: Context) {
        keeper.moved = moved
    }

    static func dismantleNSView(_ keeper: ScrollKeeper, coordinator: ()) {
        keeper.stop()
    }
}

final class ScrollKeeper: NSView {
    /// The place to go back to, until it has been gone to.
    var pending: CGFloat?
    var moved: ((CGFloat) -> Void)?
    private weak var clip: NSClipView?
    private var watching: NSObjectProtocol?
    /// Set while the place is given back, so the scroll view's own moves
    /// on the way (laid out at its top first) aren't kept over it.
    private var restoring = false
    /// Smooth scrolling with a mouse wheel, here as on a page (WheelGlide).
    private var wheel: Any?
    private lazy var glider = WheelGlide(self) { [weak self] in self?.enclosingScrollView?.scrollWheel(with: $0) }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            return stop()
        }
        guard let scroll = enclosingScrollView else {
            return
        }
        attach(to: scroll.contentView)
        // A made step goes to the scroll view itself, so it never comes back here.
        if let wheel {
            NSEvent.removeMonitor(wheel)
        }
        wheel = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let took = MainActor.assumeIsolated {
                guard let self,
                      let scroll = self.enclosingScrollView,
                      event.window === self.window,
                      scroll.bounds.contains(scroll.convert(event.locationInWindow, from: nil)) else {
                    return false
                }
                return self.glider.take(event)
            }
            return took ? nil : event
        }
        // A turn later, once SwiftUI has laid the content out: before that
        // the document has no height to go down into.
        DispatchQueue.main.async { [weak self] in self?.restore() }
        // A place the content no longer reaches (a folded Advanced) is
        // given up soon, as far as it went, so the reader's scrolling counts.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.settle() }
    }

    override func layout() {
        super.layout()
        // The content may come taller a layout or two later (a section's
        // rows read as it appears): the place is tried again until reached.
        if pending != nil {
            restore()
        }
    }

    private func attach(to clip: NSClipView) {
        guard self.clip !== clip else {
            return
        }
        stop()
        self.clip = clip
        clip.postsBoundsChangedNotifications = true
        watching = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: clip,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.clipMoved() }
        }
    }

    private func clipMoved() {
        guard !restoring, pending == nil, let clip else {
            return
        }
        moved?(max(0, clip.bounds.origin.y))
    }

    /// Back to the place kept, as far as the content now reaches.
    func restore() {
        guard let wanted = pending,
              let clip,
              let scroll = enclosingScrollView,
              let document = scroll.documentView else {
            return
        }
        guard wanted > 0 else {
            pending = nil
            return
        }
        let reach = max(0, document.frame.height - clip.bounds.height)
        guard reach > 0 else {
            return
        }
        restoring = true
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: min(wanted, reach)))
        scroll.reflectScrolledClipView(clip)
        restoring = false
        if reach >= wanted {
            pending = nil
        }
    }

    /// Reached as far as it can: what the content holds now is where it
    /// stays, so a later move is the reader's own.
    func settle() {
        pending = nil
    }

    func stop() {
        if let watching {
            NotificationCenter.default.removeObserver(watching)
        }
        watching = nil
        if let wheel {
            NSEvent.removeMonitor(wheel)
        }
        wheel = nil
        glider.stop()
        clip = nil
    }
}

extension View {
    /// Keeps how far down this scroll view's content was read, for the
    /// same view drawn again to open there (see ScrollKept).
    func scrollKept(_ offset: CGFloat?, moved: @escaping (CGFloat) -> Void) -> some View {
        background(ScrollKept(offset: offset, moved: moved))
    }
}
