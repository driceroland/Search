// Generated from Sources/Search/Shield.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class Shield : ObservableObject
{
    private readonly WKContentRuleListStore? store;

    private readonly UserDefaults settings;

    public WKContentRuleList? list;

    private List<WKContentRuleList> customLists = new List<WKContentRuleList> {  };

    private bool preparing = false;

    private bool restoringCustomFilters = false;

    private List<Action> held = new List<Action> {  };

    private bool settled = false;

    public void setRestoringCustomFilters(bool restoring)
    {
        if (!((restoring != restoringCustomFilters)))
        {
            return;
        }
        restoringCustomFilters = restoring;
        releaseIfReady();
    }

    private void releaseIfReady()
    {
        if (((!preparing) && (!restoringCustomFilters)))
        {
            release();
        }
    }

    public string? trouble;

    public bool enabled = true;

    public HashSet<string> paused;

    public static string? normalizedHost(string text)
    {
        return SiteAccess.host(from: text);
    }

    public bool isPaused(string? on)
    {
        if (!((on is { } __swiftOptional1)))
        {
            return false;
        }
        return paused.contains((__swiftArg2_0) => Self.matches(__swiftArg2_0, host: __swiftOptional1));
    }

    private static bool matches(string site, string host)
    {
        var host = host.lowercased().trimmingCharacters(@in: new CharacterSet(charactersIn: "."));
        if ((host == site))
        {
            return true;
        }
        return (site.contains(".") && host.hasSuffix(("." + site)));
    }

    public void pause(string host, bool off)
    {
        var sites = paused;
        if (off)
        {
            sites.insert(host);
        }
        else
        {
            sites.remove(host);
        }
        savePaused(sites);
    }

    public void resumeBlocking(string on)
    {
        savePaused(paused.filter((__swiftArg3_0) => (!Self.matches)(__swiftArg3_0, host: on)));
    }

    private void savePaused(HashSet<string> sites)
    {
        if (!((sites != paused)))
        {
            return;
        }
        paused = sites;
        settings.set(sites.sorted(), forKey: "shield.paused");
        apply();
    }

    private sealed class Page
    {
        public string? host;

        public WKContentRuleList? builtIn;

        public List<WKContentRuleList> custom = new List<WKContentRuleList> {  };
    }

    public void tune(WKUserContentController controller, string? @for)
    {
        var page = (pages.@object(forKey: controller) ?? new Page());
        page.host = @for;
        pages.setObject(page, forKey: controller);
        set(controller, page: page, on: (enabled && (!isPaused)(on: @for)));
    }

    private void disableResponses(WKWebView @in)
    {
        @in.evaluateJavaScript("window.dispatchEvent(new Event('search-disable-filter-responses'))", completionHandler: null);
        responding.remove(@in);
    }

    private static readonly List<(List<string> sites, string selector)> slotsBySite = new List<(List<string> sites, string selector)> { (new[] { "*as.com", "*elpais.com" }, ".ad"), (new[] { "*theguardian.com" }, ".top-fronts-banner-ad-container"), (new[] { "*independent.co.uk", "*the-independent.com" }, "#billboard-wrapper"), (new[] { "*cnn.com" }, ".ad-slot-header__wrapper"), (new[] { "*albumoftheyear.org" }, ".headerAd, .homePageAdSquare") };

    public static string networkFilter(string @for)
    {
        var escaped = @for.replacingOccurrences(of: ".", with: "\\.");
        return $"^https?://([^/]+\\.)?{(escaped)}[:/]";
    }

    public (bool watched, string? host) tuned(WKUserContentController controller)
    {
        var page = pages.@object(forKey: controller);
        return ((page != null), page?.host);
    }

    public void protect(WKUserContentController controller)
    {
        tune(controller, @for: pages.@object(forKey: controller)?.host);
    }
}
