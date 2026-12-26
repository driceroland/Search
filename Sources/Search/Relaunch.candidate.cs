// Generated from Sources/Search/Relaunch.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Relaunch
{
    public static readonly string script = "pid=$1; id=$2; shift 2\nwhile kill -0 \"$pid\" 2>/dev/null; do sleep 0.1; done\nn=0\nwhile [ $n -lt 50 ] && [ -n \"$(/usr/bin/lsappinfo find pid=\"$pid\" 2>/dev/null)\" ]; do sleep 0.1; n=$((n+1)); done\nn=0\nwhile :; do\n  if \"$@\"; then\n    [ -z \"$id\" ] && exit 0\n    m=0\n    while [ $m -lt 30 ]; do\n      [ -n \"$(/usr/bin/lsappinfo find bundleid=\"$id\" 2>/dev/null)\" ] && exit 0\n      sleep 0.1; m=$((m+1))\n    done\n  fi\n  n=$((n+1)); [ $n -ge 5 ] && exit 1\n  sleep 0.5\ndone";
}
