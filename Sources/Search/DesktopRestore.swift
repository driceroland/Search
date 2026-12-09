import AppKit

/// An opt-in experiment for Mission Control desktops. Search still owns the
/// window list, frames and tabs. AppKit only gets back the desktop it reported.
@MainActor
enum DesktopRestore {
    static var enabled: Bool {
        guard #available(macOS 15, *), Store.settings.bool(forKey: "windows.restoreDesktops") else { return false }
        return DesktopDecoder.optionsClass != nil
    }

    fileprivate nonisolated static let workspaceKey = "NSWindowWorkspaceID"

    static func valid(_ desktop: String) -> Bool {
        // AppKit writes an empty string for the original desktop.
        desktop.isEmpty || UUID(uuidString: desktop) != nil
    }

    static func capture(_ window: NSWindow) -> String? {
        guard window.isVisible, !window.isMiniaturized, !window.styleMask.contains(.fullScreen),
              !window.collectionBehavior.contains(.canJoinAllSpaces) else { return nil }
        let encoder = DesktopEncoder(requiringSecureCoding: true)
        window.encodeRestorableState(with: encoder)
        return encoder.desktop.flatMap { valid($0) ? $0 : nil }
    }

    static func place(_ window: NSWindow, on desktop: String?) {
        guard let desktop, valid(desktop), !window.styleMask.contains(.fullScreen) else { return }
        let encoder = NSKeyedArchiver(requiringSecureCoding: true)
        encoder.encode(desktop, forKey: workspaceKey)
        guard let decoder = try? DesktopDecoder(forReadingFrom: encoder.encodedData) else { return }
        decoder.requiresSecureCoding = true
        decoder.decodingFailurePolicy = .setErrorAndReturn
        window.restoreState(with: decoder)
        decoder.finishDecoding()
    }
}

/// Ignore AppKit's other objects, including window geometry and responders.
/// No native window archive is written to disk or read back from one.
private final class DesktopEncoder: NSKeyedArchiver {
    var desktop: String?

    override func encode(_ object: Any?, forKey key: String) {
        if key == DesktopRestore.workspaceKey { desktop = object as? String }
    }
}

private final class DesktopDecoder: NSKeyedUnarchiver {
    static var optionsClass: AnyClass? { NSClassFromString("NSWindowRestorationOptions") }

    // AppKit's normal quit/relaunch path ignores the desktop in restoreState.
    // Providing its private options object makes it honor the saved desktop.
    // See Chromium's window restoration investigation: crbug.com/369865047.
    @objc func _windowRestorationOptions() -> AnyObject? {
        (Self.optionsClass as AnyObject?)?.perform(NSSelectorFromString("new"))?.takeRetainedValue()
    }
}
