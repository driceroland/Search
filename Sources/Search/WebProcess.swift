import Darwin
import WebKit

/// What a page's WebKit process holds, and which process it is.
enum WebProcess {
    /// The memory a page's process holds, as "183 MB"; nil when there is no
    /// process to ask, or no number to say.
    @MainActor static func memory(of web: WKWebView) -> String? {
        guard let pid = id(of: web),
              let footprint = usage(pid)?.ri_phys_footprint,
              let bytes = Int64(exactly: footprint),
              bytes > 0 else {
            return nil
        }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
    }

    @MainActor static func id(of web: WKWebView) -> pid_t? {
        let key = "_webProcessIdentifier"
        guard web.responds(to: NSSelectorFromString(key)),
              let value = web.value(forKey: key) as? Int,
              let pid = pid_t(exactly: value),
              pid > 0 else {
            return nil
        }
        return pid
    }

    static func usage(_ pid: pid_t) -> rusage_info_v2? {
        var usage = rusage_info_v2()
        let read = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
            }
        }
        return read == 0 ? usage : nil
    }
}
