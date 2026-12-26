// Generated from Sources/Search/ApplePasswordsOffer.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct ApplePasswordsOffer(UserDefaults store)
{
    public UserDefaults store { get; init; } = store;
    public static readonly string offeredKey = "passwords.apple.offered";

    public static readonly string unansweredKey = "passwords.apple.offer.unanswered";

    public static readonly string neverKey = "passwords.apple.offer.never";

    public static readonly long patience = 2;

    public static bool benchAsks = false;

    public static bool? benchHelper;

    public record struct Field(Uri? page, bool privateTab, string? frameHost, bool passwords, long kept);

    public record struct Settings(bool appleOn = false, bool fills = true, bool helper = true, bool testRun = false, bool benchAsks = false);

    public void shown(string on)
    {
        var sites = offered;
        if (!(sites.insert(on).inserted))
        {
            return;
        }
        store.set(sites.sorted(), forKey: Self.offeredKey);
    }

    public void unanswered()
    {
        store.set((store.integer(forKey: Self.unansweredKey) + 1), forKey: Self.unansweredKey);
    }

    public void dismissed()
    {
        store.set(true, forKey: Self.neverKey);
    }

    public bool retired
    {
        get
        {
            return (store.@bool(forKey: Self.neverKey) || (store.integer(forKey: Self.unansweredKey) >= Self.patience));
        }
    }

    public void forget()
    {
        foreach (var key in new[] { Self.offeredKey, Self.unansweredKey, Self.neverKey })
        {
            store.removeObject(forKey: key);
        }
    }
}
