// Generated from Sources/Search/EmailTypo.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class EmailTypo
{
    public static readonly HashSet<string> alsoReal = new[] { "mail.com", "email.com", "ymail.com", "foxmail.com", "googlemail.com", "126.com", "msn.com", "gmx.de", "gmx.net" };

    private static long reach(string provider)
    {
        return (((provider.count >= 9) ? 2 : (provider.count >= 7)) ? 1 : 0);
    }
}
