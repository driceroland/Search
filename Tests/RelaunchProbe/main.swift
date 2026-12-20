// A throwaway app for Tests/relaunch_probe.sh: it swaps its own bundle the
// way the updater does (rename aside, move the fresh one in), then quits
// through Relaunch — Sources/Search/Relaunch.swift, compiled in as is — and
// the fresh one logs that it came back. No window, no Dock icon, no sound.
import AppKit

let log = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PROBE_LOG"] ?? "/dev/null")
func note(_ line: String) {
    let data = Data("pid=\(getpid()) \(line)\n".utf8)
    if let handle = try? FileHandle(forWritingTo: log) {
        handle.seekToEndOfFile()
        handle.write(data)
        try? handle.close()
    } else {
        try? data.write(to: log)
    }
}

final class Probe: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let bundle = Bundle.main.bundleURL
        let gen = Bundle.main.infoDictionary?["ProbeGen"] as? String ?? "?"
        note("launched gen=\(gen)")
        // The fresh one stays a moment, as Search would, so the relaunch
        // sees it come back; then it goes.
        guard gen == "1" else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NSApp.terminate(nil) }
            return
        }
        let folder = bundle.deletingLastPathComponent()
        let aside = folder.appendingPathComponent(bundle.lastPathComponent + ".old")
        do {
            try FileManager.default.moveItem(at: bundle, to: aside)
            try FileManager.default.moveItem(at: folder.appendingPathComponent("fresh/Probe.app"), to: bundle)
        } catch {
            note("swap failed: \(error)")
        }
        let waiter = Process()
        waiter.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The probe's log follows it, as SEARCH_PROBE follows Search.
        var open = Relaunch.open(bundle: bundle.path, environment: ProcessInfo.processInfo.environment)
        open.insert(contentsOf: ["--env", "PROBE_LOG=\(log.path)"], at: 1)
        waiter.arguments = Relaunch.arguments(pid: getpid(), bundleIdentifier: Bundle.main.bundleIdentifier, open: open)
        do {
            try waiter.run()
        } catch {
            note("waiter failed: \(error)")
        }
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        let bundle = Bundle.main.bundleURL
        try? FileManager.default
            .removeItem(
                at: bundle.deletingLastPathComponent()
                    .appendingPathComponent(bundle.lastPathComponent + ".old")
            )
    }
}

let probe = Probe()
NSApplication.shared.delegate = probe
NSApplication.shared.setActivationPolicy(.prohibited)
NSApplication.shared.run()
