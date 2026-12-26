// Generated from Sources/Search/App.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct SearchApp : App
{
    private Browser browser
    {
        get
        {
            return (front.browser ?? SceneSlot.shared.browser);
        }
    }
}

private record struct QuitAndHelp(Browser browser, bool pinless, bool offersPinless, bool iphoneAsk) : Commands
{
    public Browser browser { get; init; } = browser;
    public bool pinless { get; init; } = pinless;
    public bool offersPinless { get; init; } = offersPinless;
    public bool iphoneAsk { get; init; } = iphoneAsk;
}

private record struct MenuLine(string title, Uri url) : View
{
    public string title { get; init; } = title;
    public Uri url { get; init; } = url;
}

private record struct WidthBridge(bool active, WindowRoom windowRoom) : View
{
    public bool active { get; init; } = active;
    public WindowRoom windowRoom { get; init; } = windowRoom;
    public double width;
}

internal struct ContentView : View
{
    public ContentView() { }

    public Browser browser;

    private NSWindow? window
    {
        get
        {
            return held.window;
        }
    }

    private RestingLights? resting;

    private CGSize? room;

    private double? farRoom;

    private long roomTicket = 0;

    private long immersionRevision = 0;

    private double observedWidth = 0;

    private CGSize chrome
    {
        get
        {
            var top = (toolbarHeight + ((barShown ? BookmarksBar.height : 0)));
            if (cards)
            {
                var gap = (edgeToEdge ? 0 : Metrics.cardGap);
                return new CGSize(width: (sidebar ? columnRoom : gap), height: ((rowsInCard ? (gap + top) : (top > 0)) ? top : gap));
            }
            return new CGSize(width: (sidebar ? columnRoom : 0), height: (band + top));
        }
    }

    private double foldedWidth
    {
        get
        {
            return 0;
        }
    }

    private bool edgeToEdge
    {
        get
        {
            return ((cards && browser.folded) && (!browser.prefs.sideHides));
        }
    }

    private double cardCorner
    {
        get
        {
            return ((cards && (!edgeToEdge)) ? Metrics.cardRadius : 0);
        }
    }

    private EdgeInsets cardInsets
    {
        get
        {
            var far = (farGap + panelRoom);
            return new EdgeInsets(top: (rowsInCard ? Metrics.cardGap : chrome.height), leading: (sideOnRight ? far : chrome.width), bottom: farGap, trailing: (sideOnRight ? chrome.width : far));
        }
    }

    private double laidFar
    {
        get
        {
            return (farRoom ?? farGap);
        }
    }

    private double sideWidth
    {
        get
        {
            return (edges.side ?? browser.prefs.laidColumnWidth);
        }
    }

    private bool spreads
    {
        get
        {
            return ((browser.spacesSpread && sidebar) && browser.showsSpaces);
        }
    }

    private bool needsWidth
    {
        get
        {
            return (panelUp || spreads);
        }
    }

    private double columnRoom
    {
        get
        {
            return (spreads ? SpacesSpread.width(browser.spaces.count, least: sideWidth, across: observedWidth, place: browser.spreadShows) : sideWidth);
        }
    }

    private bool cards
    {
        get
        {
            return (browser.asCards && (fullscreenTab == null));
        }
    }

    private double farGap
    {
        get
        {
            return ((cards && (!edgeToEdge)) ? Metrics.cardGap : 0);
        }
    }

    private bool panelUp
    {
        get
        {
            return (((browser.sidePanelShown && (browser.sidePanel != null)) && (!browser.sidePanelHeld)) && (fullscreenTab == null));
        }
    }

    private double panelWidth
    {
        get
        {
            var asked = (edges.panel ?? browser.prefs.sidePanelWidth);
            var width = ((observedWidth > 0) ? observedWidth : windowRoom.size.width);
            if (!((width > 0)))
            {
                return asked;
            }
            var left = (((width - chrome.width) - (farGap * 2)) - 320);
            return Math.Max(240, Math.Min(asked, left));
        }
    }

    private double panelRoom
    {
        get
        {
            return (panelUp ? (panelWidth + ((panelCard ? Metrics.cardGap : 1))) : 0);
        }
    }

    private bool panelCard
    {
        get
        {
            return (cards && (!edgeToEdge));
        }
    }

    private bool panelBeside
    {
        get
        {
            return ((panelUp && browser.prefs.panelToolbarBeside) && toolbarShown);
        }
    }

    private double rowsPanelRoom
    {
        get
        {
            return (panelBeside ? panelRoom : 0);
        }
    }

    private double panelTop
    {
        get
        {
            if (!(panelBeside))
            {
                return chrome.height;
            }
            return (cards ? ((edgeToEdge ? 0 : Metrics.cardGap)) : band);
        }
    }

    private double panelHead
    {
        get
        {
            if (!(panelBeside && browser.prefs.panelToolbar))
            {
                return 0;
            }
            return Math.Max(0, ((((rowsInCard ? Metrics.cardGap : 0)) + toolbarHeight) - panelTop));
        }
    }

    private bool barShown
    {
        get
        {
            return (((browser.bookmarksBarForTab && (!browser.prefs.sideBookmarks)) && (!browser.bookmarks.isEmpty)) && (fullscreenTab == null));
        }
    }

    private bool toolbarShown
    {
        get
        {
            return ((browser.prefs.toolbar && (fullscreenTab == null)) && (!browser.paneToolbarsShown));
        }
    }

    private double toolbarHeight
    {
        get
        {
            if (!(toolbarShown))
            {
                return 0;
            }
            return (rowsInCard ? Toolbar.inCard : Toolbar.rowHeight(browser));
        }
    }

    private bool rowsInCard
    {
        get
        {
            return (((toolbarShown && cards) && (!edgeToEdge)) && (!browser.homeBehindChrome));
        }
    }

    private CGSize roomed
    {
        get
        {
            return (room ?? chrome);
        }
    }

    private double windowFieldInset(double @for)
    {
        if (!(sidebar && (!Omnibox.clearsColumn)(window: @for, column: columnRoom)))
        {
            return 0;
        }
        return columnRoom;
    }

    private bool sidebar
    {
        get
        {
            return ((browser.prefs.sidebar && (!browser.folded)) && (fullscreenTab == null));
        }
    }

    private double band
    {
        get
        {
            if (!((fullscreenTab == null)))
            {
                return 0;
            }
            return ((browser.prefs.sidebar || browser.folded) ? 0 : Metrics.strip);
        }
    }

    private void immersing()
    {
        var still = new Transaction();
        still.disablesAnimations = true;
        withTransaction(still, () => { browser.objectWillChange.send(); immersionRevision += 1; roomTicket += 1; room = chrome; farRoom = farGap; });
    }

    private static Dictionary<ObjectIdentifier, Any> monitors = new Dictionary<ObjectIdentifier, Any> {  };

    private static Browser? popupKeys
    {
        get
        {
            var front = Browsers.frontBrowser;
            if ((monitors[new ObjectIdentifier(front)] != null))
            {
                return front;
            }
            return Browsers.all.first((__swiftArg14_0) => (monitors[new ObjectIdentifier(__swiftArg14_0)] != null));
        }
    }

    public static Dictionary<ObjectIdentifier, Func<NSEvent, NSEvent?>> keyHooks = new Dictionary<ObjectIdentifier, Func<NSEvent, NSEvent?>> {  };

    private static NSEvent? passed;

    public static readonly Dictionary<ushort, long> digits = new Dictionary<ushort, long> { [18] = 1, [19] = 2, [20] = 3, [21] = 4, [23] = 5, [22] = 6, [26] = 7, [28] = 8, [25] = 9, [29] = 0 };
}

private record struct TabImmersionWatch(Tab tab, Action changed) : View
{
    public Tab tab { get; init; } = tab;
    public Action changed { get; init; } = changed;
}

private struct UpdateMenuItem : View
{
    public UpdateMenuItem() { }

}

internal record struct SceneRoot(SceneSlot slot) : View
{
    public SceneSlot slot { get; init; } = slot;
    public record struct Slot(NSView slot) : NSViewRepresentable
    {
        public NSView slot { get; init; } = slot;
        public void updateNSView(NSView view, Context context)
        {
        }
    }
}

private record struct ImportProgress(Browser.FileImportJob job) : View
{
    public Browser.FileImportJob job { get; init; } = job;
    public Browser browser;
}

private record struct Focus(double blur, double scale, double opacity) : ViewModifier
{
    public double blur { get; init; } = blur;
    public double scale { get; init; } = scale;
    public double opacity { get; init; } = opacity;
    public View body(Content content)
    {
        return content.blur(radius: blur).scaleEffect(scale).opacity(opacity);
    }
}

private record struct RecentlyVisited(Browser browser) : View
{
    public Browser browser { get; init; } = browser;
    public RecentMenu menu;
}

internal sealed class RecentMenu : ObservableObject
{
}
