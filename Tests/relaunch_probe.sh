#!/bin/sh
# Restart to Update comes back (idea 1599). Builds a throwaway agent app
# (LSUIElement: LaunchServices tracks it as it does Search, with no Dock
# icon and no window) around Sources/Search/Relaunch.swift, lets it swap its
# own bundle and relaunch, and checks the fresh one launched. Runs it RUNS
# times (default 5). Before Relaunch waited for LaunchServices, every run
# failed: `open` said -600 and nothing came back.
#
# Hold the probe lock: one probe world at a time.
#   until mkdir /private/tmp/claude-501/search-probe.lock 2>/dev/null; do sleep 20; done
#   Tests/relaunch_probe.sh; rmdir /private/tmp/claude-501/search-probe.lock
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/relaunch-probe.XXXXXX")
trap 'for a in "$work"/run*/Probe.app; do /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$a" 2>/dev/null; done; rm -rf "$work"' EXIT
swiftc -O "$root/Tests/RelaunchProbe/main.swift" "$root/Sources/Search/Relaunch.swift" -o "$work/probe" || exit 1

bundle() { # bundle <path> <gen>
    mkdir -p "$1/Contents/MacOS"
    cp "$work/probe" "$1/Contents/MacOS/Probe"
    cat > "$1/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.officecommun.search.relaunchprobe</string>
<key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$2</string>
<key>LSUIElement</key><true/>
<key>ProbeGen</key><string>$2</string>
</dict></plist>
P
    codesign -s - -f "$1" >/dev/null 2>&1
}

runs=${RUNS:-5}; failed=0; i=1
while [ "$i" -le "$runs" ]; do
    dir="$work/run$i"; logfile="$dir.log"
    bundle "$dir/Probe.app" 1; bundle "$dir/fresh/Probe.app" 2
    open -g --env PROBE_LOG="$logfile" "$dir/Probe.app"
    n=0; while [ $n -lt 100 ] && ! grep -q "gen=2" "$logfile" 2>/dev/null; do sleep 0.1; n=$((n+1)); done
    sleep 2.5
    launches=$(grep -c "gen=2" "$logfile" 2>/dev/null)
    if [ "$launches" = 1 ]; then echo "run $i: came back"; elif [ "${launches:-0}" -gt 1 ]; then echo "run $i: came back $launches times"; failed=$((failed+1)); else echo "run $i: did NOT come back"; cat "$logfile" 2>/dev/null; failed=$((failed+1)); fi
    i=$((i+1))
done
[ "$failed" -eq 0 ] && echo "PASS: $runs/$runs relaunched" || { echo "FAIL: $failed of $runs did not relaunch"; exit 1; }
