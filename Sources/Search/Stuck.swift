import Darwin
import WebKit

/// A page process still running flat out after its tab let it go.
///
/// Closing or sleeping a tab drops its view, and WebKit then asks the page's
/// process to wind down. A process whose main thread never comes back to
/// hear that keeps going with no tab left to show it. WebKit's accessibility
/// tree update can loop like that for good once anything on the Mac reads
/// the screen through Accessibility (Siri, 1Password, a window manager, an
/// agent): Safari does the same on the same pages (#1264, FB25656366), so
/// the loop itself waits on Apple. What Search can do is not leave it
/// burning a core all night with nothing to blame.
///
/// A process can also be out of threads. WebKit decodes each large animated
/// image on a thread of its own, which waits there between frames, and macOS
/// allows a process 512: a wiki's page of GIFs takes them all. Nothing is left
/// to run the close on, nor WebKit's own timer that ends a process which
/// doesn't answer it, and macOS then suspends it, at no CPU and with all its
/// memory (3.6 GB), until Search quits.
///
/// A while after the view goes, the process is looked at once. Only one
/// that spent most of that time on the CPU or has no thread left, that is
/// still a WebKit page process, and that no other view of Search's still uses
/// is ended. An idle one WebKit keeps around for reuse is left alone.
@MainActor
enum Stuck {
    /// Time for a healthy page to wind down after its view is gone.
    static let wait: TimeInterval = 10
    /// Share of one core that counts as stuck over `wait`.
    static let busy = 0.8
    /// Threads macOS lets a process have for queued work (kern.wq_max_threads).
    static let mostThreads = 512

    static func watch(_ web: WKWebView) {
        // An extension's page runs in that extension's own process, with
        // its background page, popup and offscreen documents, none of which
        // are in Web.pages: busy there is the extension at work, not a
        // page left behind.
        if #available(macOS 15.4, *), Extensions.ownsPages(web.configuration.userContentController) { return }
        guard let pid = WebProcess.id(of: web), let born = started(pid), let start = cpu(pid) else { return }
        weak let gone = web
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            MainActor.assumeIsolated {
                guard let end = cpu(pid), end >= start,
                      Double(end - start) / 1e9 >= wait * busy || outOfThreads(pid),
                      isPage(pid) else { return }
                // A page a link opened can share its opener's process; that
                // one is still somebody's.
                let shared = Web.pages.allObjects.contains { $0 !== gone && WebProcess.id(of: $0) == pid }
                guard !shared else { return }
                // The number could have gone to another process since: end
                // only the one that was there when the view went. Its parent
                // can't tell, as launchd starts every page process.
                guard started(pid) == born else { return }
                kill(pid, SIGKILL)
            }
        }
    }

    /// CPU time the process has used, in nanoseconds. The kernel counts it
    /// in Mach ticks, which on Apple silicon aren't nanoseconds.
    private static func cpu(_ pid: pid_t) -> UInt64? {
        guard let usage = WebProcess.usage(pid) else { return nil }
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        guard base.denom > 0 else { return nil }
        let ticks = usage.ri_user_time &+ usage.ri_system_time
        return ticks.multipliedReportingOverflow(by: UInt64(base.numer)).partialValue / UInt64(base.denom)
    }

    /// Whether the process has as many threads as macOS allows it.
    private static func outOfThreads(_ pid: pid_t) -> Bool {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return false }
        return Int(info.pti_threadnum) >= mostThreads
    }

    /// When the process started, in microseconds: with its number, which
    /// process it is.
    private static func started(_ pid: pid_t) -> UInt64? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info.pbi_start_tvsec &* 1_000_000 &+ info.pbi_start_tvusec
    }

    /// End only a WebKit page process.
    private static func isPage(_ pid: pid_t) -> Bool {
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &path, UInt32(path.count))
        guard length > 0 else { return false }
        return String(decoding: path.prefix(Int(length)), as: UTF8.self).hasSuffix("/com.apple.WebKit.WebContent")
    }
}
