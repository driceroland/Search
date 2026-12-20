import AppKit
import Carbon.HIToolbox
import WebKit

/// The current match's picture, above WebKit and out of the event path.
@MainActor
final class FindIndicator {
    private var presentation: Task<Void, Never>?
    private var input: Any?
    private weak var bubble: Bubble?

    deinit {
        presentation?.cancel()
        if let input {
            NSEvent.removeMonitor(input)
        }
    }

    func dismiss() {
        presentation?.cancel()
        presentation = nil
        bubble?.removeFromSuperview()
        if let input {
            NSEvent.removeMonitor(input)
        }
        input = nil
    }

    func show(_ target: PageFind.Indicator, on web: WKWebView) {
        dismiss()
        guard let window = web.window else {
            return
        }
        input = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown, .leftMouseDown, .magnify]) {
            [weak self, weak web, weak window] event in
            guard let web, let window, event.window === window else {
                return event
            }
            if event.type == .keyDown {
                let scrollKeys = [
                    kVK_Space,
                    kVK_Home,
                    kVK_End,
                    kVK_PageUp,
                    kVK_PageDown,
                    kVK_LeftArrow,
                    kVK_RightArrow,
                    kVK_UpArrow,
                    kVK_DownArrow,
                ]
                if scrollKeys.contains(Int(event.keyCode)),
                   let responder = window.firstResponder as? NSView,
                   responder.isDescendant(of: web) {
                    self?.dismiss()
                }
            } else if web.bounds.contains(web.convert(event.locationInWindow, from: nil)) {
                self?.dismiss()
            }
            return event
        }

        let reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        presentation = Task { [weak self, weak web, weak window] in
            defer {
                if !Task.isCancelled {
                    self?.dismiss()
                }
            }
            // Give the last animation frame time to put the page in place.
            if target.gliding && !reducesMotion {
                try? await Task.sleep(for: .milliseconds(267))
            }
            guard !Task.isCancelled,
                  let web,
                  let window,
                  web.window === window,
                  !web.isHiddenOrHasHiddenAncestor else {
                return
            }

            let choice = SnapGeometry.Choice(kind: .area, offset: target.viewportOffset, scale: target.viewportScale)
            let match = SnapGeometry.view(target.rect, choice, zoom: web.pageZoom)
            let viewport = CGRect(origin: .zero, size: web.bounds.size)
            guard !match.intersection(viewport).isEmpty else {
                return
            }
            let shot = WKSnapshotConfiguration()
            shot.rect = match.insetBy(dx: -3, dy: -2).intersection(viewport).integral
            shot.afterScreenUpdates = true
            guard let image = try? await web.takeSnapshot(configuration: shot),
                  !Task.isCancelled,
                  web.window === window,
                  !web.isHiddenOrHasHiddenAncestor else {
                return
            }

            var frame = shot.rect.insetBy(dx: -3, dy: -2)
            if !web.isFlipped {
                frame.origin.y = web.bounds.height - frame.maxY
            }
            frame.origin.x += web.bounds.minX
            frame.origin.y += web.bounds.minY
            let bubble = Bubble(image: image, frame: frame)
            web.addSubview(bubble, positioned: .above, relativeTo: nil)
            self?.bubble = bubble

            if !reducesMotion, let layer = bubble.layer {
                // Keep the bubble centered without moving its AppKit-managed layer.
                let centerX = bubble.bounds.width * (0.5 - layer.anchorPoint.x)
                let centerY = bubble.bounds.height * (0.5 - layer.anchorPoint.y)
                let scales: [CGFloat] = [1, 1.15, 1]
                let bounce = CAKeyframeAnimation(keyPath: "transform")
                bounce.values = scales.map { scale in
                    let transform = CGAffineTransform(translationX: centerX * (1 - scale), y: centerY * (1 - scale))
                        .scaledBy(x: scale, y: scale)
                    return NSValue(caTransform3D: CATransform3DMakeAffineTransform(transform))
                }
                bounce.keyTimes = [0, 0.45, 1]
                bounce.timingFunctions = [
                    CAMediaTimingFunction(name: .easeOut),
                    CAMediaTimingFunction(name: .easeInEaseOut),
                ]
                bounce.duration = 0.2
                layer.add(bounce, forKey: "bounce")
            }

            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else {
                return
            }
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                bubble.animator().alphaValue = 0
            }
        }
    }

    private final class Bubble: NSView {
        private let image: NSImage

        init(image: NSImage, frame: CGRect) {
            self.image = image
            super.init(frame: frame)
            wantsLayer = true
            layer?.backgroundColor = NSColor(srgbRed: 1, green: 0.85, blue: 0.22, alpha: 1).cgColor
            layer?.cornerRadius = 5
            layer?.shadowColor = NSColor.black.cgColor
            layer?.shadowOpacity = 0.28
            layer?.shadowRadius = 3
            layer?.shadowOffset = CGSize(width: 0, height: -1)
        }

        required init?(coder: NSCoder) {
            nil
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func draw(_ dirtyRect: NSRect) {
            let picture = bounds.insetBy(dx: 3, dy: 2)
            NSBezierPath(roundedRect: picture, xRadius: 3, yRadius: 3).addClip()
            image.draw(in: picture)
        }
    }
}
