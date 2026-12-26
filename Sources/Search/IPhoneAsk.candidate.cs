// Generated from Sources/Search/IPhoneAsk.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class IPhoneAsk
{
    public static readonly bool on = true;

    public static readonly long newTabDays = 3;

    public static readonly string pitch = "Want Search on your iPhone? Leave your email and we'll send you the beta.";

    public static readonly string @short = "Want Search on your iPhone?";

    public static readonly string action = "Get the beta";

    public static readonly string notNow = "Not now";

    public static readonly string menuTitle = "Search for iPhone…";

    public static readonly string cardTitle = "Search for iPhone";

    public enum Spot
    {
        about,
        help,
        newTab,
    }

    public static class SpotRawValues
    {
        public static string RawValue(Spot value) => value switch
        {
            Spot.about => "about",
            Spot.help => "help",
            Spot.newTab => "newTab",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public static bool open(UserDefaults store = Store.settings)
    {
        return ((on && (!OptIn.askedBeta)(store)) && (!store.@bool)(forKey: dismissedKey));
    }

    public static void dismiss(UserDefaults store = Store.settings)
    {
        store.set(true, forKey: dismissedKey);
    }

    public static void seenOnNewTab(UserDefaults store = Store.settings, DateTimeOffset now = DateTimeOffset.UtcNow)
    {
        if ((store.@object(forKey: newTabSinceKey) == null))
        {
            store.set(now, forKey: newTabSinceKey);
        }
    }

    public static bool newTabShows(Browser @in, UserDefaults store = Store.settings)
    {
        return ((((on && (@in.active?.isBlank == true)) && @in.typing.typed.isEmpty) && (!@in.prefs.recentInNewTab)) && onNewTab(store));
    }
}

internal record struct IPhoneAskLine(IPhoneAsk.Spot spot, bool centred = false, bool opened = false) : View
{
    public IPhoneAsk.Spot spot { get; init; } = spot;
    private bool beta = false;

    private bool dismissed = false;

    private bool asking = false;

    private bool thanked = false;
}

internal struct IPhoneAskNewTab : View
{
    public readonly Browser browser;

    private FieldState typing;

    private Preferences prefs;

    private bool dismissed = false;

    public IPhoneAskNewTab(Browser browser)
    {
        this.browser = browser;
        typing = browser.typing;
        prefs = browser.prefs;
    }
}

internal record struct IPhoneAskCard(Action close, Action<Uri> open) : View
{
    public Action close { get; init; } = close;
}

internal sealed class IPhoneAskWatch : ObservableObject
{
    private NSObjectProtocol? watching;
}
