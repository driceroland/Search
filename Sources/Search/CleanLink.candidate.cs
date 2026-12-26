// Generated from Sources/Search/CleanLink.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class CleanLink
{
    public static readonly HashSet<string> tracking = new[] { "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "twclid", "ttclid", "mc_eid", "igshid", "igsh", "_hsenc", "_hsmi", "mkt_tok" };

    public static readonly Dictionary<string, HashSet<string>> trackingOn = new Dictionary<string, HashSet<string>> { ["si"] = new[] { "youtube.com", "youtu.be", "spotify.com" } };

    public static readonly HashSet<string> signatures = new[] { "x-amz-signature", "x-goog-signature", "signature", "sig" };
}
