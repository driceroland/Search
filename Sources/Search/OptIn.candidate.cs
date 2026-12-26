// Generated from Sources/Search/OptIn.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class OptIn
{
    public enum Source
    {
        whatsNew,
        welcome,
        settings,
        about,
        help,
        newTab,
    }

    public static class SourceRawValues
    {
        public static string RawValue(Source value) => value switch
        {
            Source.whatsNew => "app-whats-new",
            Source.welcome => "app-welcome",
            Source.settings => "app-settings",
            Source.about => "app-about",
            Source.help => "app-help",
            Source.newTab => "app-newtab",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public static bool joined(UserDefaults store = Store.settings)
    {
        return store.@bool(forKey: joinedKey);
    }

    public static bool askedBeta(UserDefaults store = Store.settings)
    {
        return store.@bool(forKey: betaKey);
    }

    public static bool offered(UserDefaults store = Store.settings)
    {
        return (!joined)(store);
    }

    public static readonly string shownSince = "1.0.18";

    public static bool cardOffers(UserDefaults store = Store.settings)
    {
        return (((offered(store) && (!askedBeta)(store)) && (!store.@bool)(forKey: IPhoneAsk.dismissedKey)) && (!store.@bool)(forKey: shownKey));
    }

    public static void markShown(UserDefaults store = Store.settings)
    {
        if ((!store.@bool)(forKey: shownKey))
        {
            store.set(true, forKey: shownKey);
        }
    }

    public static readonly URLSession session = () => { var config = URLSessionConfiguration.ephemeral; config.httpCookieStorage = null; config.httpShouldSetCookies = false; config.urlCache = null; config.urlCredentialStorage = null; config.timeoutIntervalForRequest = 15; config.timeoutIntervalForResource = 20; config.waitsForConnectivity = false; return new URLSession(configuration: config); }();

    public sealed class Reach : ObservableObject
    {
        public bool online = true;
    }
}

internal struct OptInForm : View
{
    public readonly OptIn.Source source;

    public readonly bool betaOnly;

    public readonly string button;

    public readonly bool offersBeta;

    public readonly UserDefaults store;

    public readonly bool compact;

    public readonly Action<bool> joined;

    private string email;

    private bool beta;

    private Phase phase;

    private bool betaSent;

    private string? suggestion;

    private string? suggestedFor;

    private string thanksLine
    {
        get
        {
            if (betaOnly)
            {
                return "Thanks. We'll email you when your iPhone beta spot opens.";
            }
            return (betaSent ? "Thanks, you're on the list. We'll email you when your iPhone beta spot opens." : "Thanks, you're on the list.");
        }
    }

    private record struct Tick(string title) : View
    {
        public string title { get; init; } = title;
        public bool on;
    }
}

internal record struct OptInFinePrint(Action<Uri> open) : View
{
}

internal record struct OptInBlock(OptIn.Source source, Action<Uri> open, OptInForm.Phase start, string startEmail = "") : View
{
    public OptIn.Source source { get; init; } = source;
}

internal record struct OptInWelcomePage(OptInForm.Phase start, string startEmail, bool forceOnline, Action<Uri> open) : View
{
}

internal record struct OptInSettingsField(bool betaOnly, Action<Uri> open) : View
{
    public bool betaOnly { get; init; } = betaOnly;
    private bool another = false;

    private bool given = false;
}
