import Foundation

/// How Search comes back after Restart (Updater.relaunch): a shell, started
/// before the quit, that waits for this process to be gone and then asks
/// macOS to open the bundle again. Foundation only, so the relaunch probe
/// (Tests/relaunch_probe.sh) compiles this very file into a throwaway app.
///
/// Waiting for the process alone wasn't enough (idea 1599): LaunchServices
/// can still list a GUI app for a moment after it has exited, and `open` in
/// that moment talks to the app that is gone — measured: it failed with
/// -600 (procNotFound) and opened nothing. So the shell also waits for
/// LaunchServices to let go of it (`lsappinfo`, five seconds at most), then
/// opens the bundle and checks LaunchServices lists the app again, trying
/// `open` again, five times at most, while it doesn't. Another `open` is
/// harmless: on an app that is running, or starting, it only brings it
/// forward.
enum Relaunch {
    /// The shell's script. $1 is the pid to outlive, $2 the bundle
    /// identifier to see come back (empty: not checked); the rest is the
    /// `open` command, run as given and never through the shell's parser.
    static let script = """
        pid=$1; id=$2; shift 2
        while kill -0 "$pid" 2>/dev/null; do sleep 0.1; done
        n=0
        while [ $n -lt 50 ] && [ -n "$(/usr/bin/lsappinfo find pid="$pid" 2>/dev/null)" ]; do sleep 0.1; n=$((n+1)); done
        n=0
        while :; do
          if "$@"; then
            [ -z "$id" ] && exit 0
            m=0
            while [ $m -lt 30 ]; do
              [ -n "$(/usr/bin/lsappinfo find bundleid="$id" 2>/dev/null)" ] && exit 0
              sleep 0.1; m=$((m+1))
            done
          fi
          n=$((n+1)); [ $n -ge 5 ] && exit 1
          sleep 0.5
        done
        """

    /// `/bin/sh` and what to give it.
    static func arguments(pid: Int32, bundleIdentifier: String?, open command: [String]) -> [String] {
        ["-c", script, "sh", String(pid), bundleIdentifier ?? ""] + command
    }

    /// `open` and what to give it: the bundle, and the variables that made
    /// this a test run, since `open` starts from a fresh environment and a
    /// relaunch must not land on the real data.
    static func open(bundle: String, environment: [String: String]) -> [String] {
        var arguments = ["/usr/bin/open"]
        for key in ["SEARCH_PROBE", "SEARCH_FEED"] {
            if let value = environment[key] {
                arguments += ["--env", "\(key)=\(value)"]
            }
        }
        return arguments + [bundle]
    }
}
