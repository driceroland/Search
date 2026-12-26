// Generated from Sources/Search/SecureInput.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class SecureInput
{
    public static long releaseIfUnfocused(bool? appActive = null, NSWindow? keyWindow = null)
    {
        if (!((!mayNeedSecureInput)(appActive: appActive, keyWindow: keyWindow)))
        {
            return 0;
        }
        return drain();
    }

    public static long drain(long limit = 32)
    {
        long released = 0;
        while ((released < limit) && new IsSecureEventInputEnabled() && (new DisableSecureEventInput() == noErr))
        {
            released += 1;
        }
        return released;
    }
}
