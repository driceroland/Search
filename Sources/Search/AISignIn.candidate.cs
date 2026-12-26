// Generated from Sources/Search/AISignIn.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class AISignIn
{
    private record struct Flow(Tab.ID tab, string verifier, DateTimeOffset started)
    {
        public Tab.ID tab { get; init; } = tab;
        public string verifier { get; init; } = verifier;
        public DateTimeOffset started { get; init; } = started;
    }

    private static Flow? flow;

    public static Action<bool, string?>? ended;

    public static bool waiting
    {
        get
        {
            return (flow.map((__swiftArg2_0) => (DateTimeOffset.UtcNow.timeIntervalSince(__swiftArg2_0.started) < 600)) ?? false);
        }
    }

    private static bool finish(bool kept, string? why, Tab tab, Browser browser)
    {
        if (kept)
        {
            browser.close(tab);
        }
        browser.announce((kept ? "Signed in with OpenRouter" : ((why ?? "The sign-in didn't work"))));
        ended(kept, why);
        return true;
    }
}
