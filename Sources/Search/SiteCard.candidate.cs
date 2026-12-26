// Generated from Sources/Search/SiteCard.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class SiteCardPanel
{
    private static Panel? panel;

    private static Any? resign;

    public static bool isShown
    {
        get
        {
            return (panel != null);
        }
    }

    private static Dictionary<Tab.ID, (CGRect frame, Guid owner)> squares = new Dictionary<Tab.ID, (CGRect frame, Guid owner)> {  };

    private static Dictionary<Tab.ID, (CGRect frame, Guid owner)> rows = new Dictionary<Tab.ID, (CGRect frame, Guid owner)> {  };

    private static NSView? mark;

    public static NSView? square(Tab.ID @for, NSWindow? @in)
    {
        return spot(squares[@for]?.frame, @in: @in);
    }

    public static NSView? pin(Tab.ID @for, NSWindow? @in)
    {
        return (square(@for: @for, @in: @in) ?? spot(rows[@for]?.frame, @in: @in));
    }

    public static bool hasSquare(Tab.ID id)
    {
        return (squares[id] != null);
    }

    public record struct Square(Tab.ID id, bool on = true, bool row = false) : ViewModifier
    {
        public Tab.ID id { get; init; } = id;
        private Tab.ID? registered;

        private record struct Position(Tab.ID id, CGRect frame)
        {
            public Tab.ID id { get; init; } = id;
            public CGRect frame { get; init; } = frame;
        }

        private void put(Tab.ID id, (CGRect frame, Guid owner)? place)
        {
            if (row)
            {
                rows[id] = place;
            }
            else
            {
                squares[id] = place;
            }
        }

        private (CGRect frame, Guid owner)? placed(Tab.ID id)
        {
            return (row ? rows[id] : squares[id]);
        }

        private void update(Position? position)
        {
            if ((registered != position?.id))
            {
                if ((registered is { } __swiftOptional1) && (placed(__swiftOptional1)?.owner == me))
                {
                    put(__swiftOptional1, null);
                }
                registered = position?.id;
            }
            if ((position is { } __swiftOptional2))
            {
                put(__swiftOptional2.id, (__swiftOptional2.frame, me));
            }
        }
    }

    private static string? original;

    private static Timer? follower;

    private static Any? clicks;

    public static void hide()
    {
        shownTab = null;
        follower?.invalidate();
        follower = null;
        if ((resign is { } __swiftOptional7))
        {
            NotificationCenter.@default.removeObserver(__swiftOptional7);
        }
        resign = null;
        if ((clicks is { } __swiftOptional8))
        {
            NSEvent.removeMonitor(__swiftOptional8);
        }
        clicks = null;
        if (!((panel is { } __swiftOptional9)))
        {
            return;
        }
        __swiftOptional9.parent?.removeChildWindow(__swiftOptional9);
        __swiftOptional9.orderOut(null);
        this.panel = null;
    }

    private sealed class FirstClick : NSHostingView<AnyView>
    {
        public Action<NSSize>? onResize;
    }
}

internal struct SiteCard : View
{
    public readonly Browser browser;

    public Preferences prefs;

    public Tab tab;

    public readonly Action close;

    private bool deeper;

    private bool showingPermissions = false;

    private bool? certified;

    public SiteCard(Browser browser, Tab tab, bool deeper = false, Action close)
    {
        this.browser = browser;
        this.prefs = browser.prefs;
        this.tab = tab;
        this.close = close;
        _deeper = new State(initialValue: deeper);
    }

    private View darken
    {
        get
        {
            if (browser.canDusk(tab))
            {
                new Darken(on: new Binding(get: () => tab.dusked, set: (__swiftArg12_0) => browser.dusk(__swiftArg12_0, tab)));
            }
        }
    }

    private struct ShareSignIn : View
    {
        public readonly string site;

        public readonly Browser browser;

        public readonly Tab tab;

        private bool on;

        public ShareSignIn(string site, Browser browser, Tab tab)
        {
            this.site = site;
            this.browser = browser;
            this.tab = tab;
            _on = new State(initialValue: SharedSignIns.isShared(site, of: browser.profileID));
        }
    }

    private struct Sound : View
    {
        public readonly string host;

        private readonly bool was;

        private bool on;

        public Sound(string host)
        {
            this.host = host;
            was = Autoplay.allowed(host);
            _on = new State(initialValue: was);
        }
    }

    private struct Blocker : View
    {
        public readonly string host;

        public readonly Action reload;

        private bool on;

        public Blocker(string host, Action reload)
        {
            this.host = host;
            this.reload = reload;
            _on = new State(initialValue: (!Shield.shared.isPaused)(on: host));
        }
    }

    private struct Ground : View
    {
        public readonly string host;

        private bool on;

        public Ground(string host)
        {
            this.host = host;
            _on = new State(initialValue: Grounded.holds(host));
        }
    }

    private struct Darken : View
    {
        public bool on;
    }

    private struct Developer : View
    {
        public Developer() { }

        public Tab tab;

        public View body
        {
            get
            {
                developer;
                if (mode.offersReach(tab.pageAddress, shy: tab.shy))
                {
                    reach;
                }
            }
        }
    }

    private record struct Safety(string symbol, string title, string detail, Color tint, SecTrust? trust)
    {
        public string symbol { get; init; } = symbol;
        public string title { get; init; } = title;
        public string detail { get; init; } = detail;
        public Color tint { get; init; } = tint;
        public SecTrust? trust { get; init; } = trust;
    }

    private void after(Action act)
    {
        close();
        DispatchQueue.main.async(execute: act);
    }

    private struct Row : View
    {
        public readonly string title;

        public string keys = "";

        public bool submenu = false;

        public readonly Action act;

        private bool hovering = false;

        public Row(string title, string keys = "", bool submenu = false, Action act)
        {
            this.title = title;
            this.keys = keys;
            this.submenu = submenu;
            this.act = act;
        }
    }

    private record struct Header(string title) : View
    {
        public string title { get; init; } = title;
    }

    private record struct Step(string symbol, string help, string? shortcut, Action act) : View
    {
        public string symbol { get; init; } = symbol;
        public string help { get; init; } = help;
        public Action act { get; init; } = act;
        private bool hovering = false;
    }
}

internal static class MenuMetrics
{
    public static readonly double row = 24;

    public static readonly double separator = 11;

    public static readonly double pad = 5;

    public static readonly double inset = 5;

    public static readonly double text = 17;

    public static readonly double trailing = 17;

    public static readonly double rule = 16;

    public static readonly double highlight = 6;

    public static readonly double corner = 12;
}

partial class Browser
{
    public static bool offersSiteInformation(Tab tab)
    {
        return ((!tab.isBlank) && (tab.address != null));
    }

    public void showSiteInformation(Tab tab)
    {
        if ((activeID != tab.id))
        {
            select(tab, taking: true);
        }
        if ((((tab.pin != null) || prefs.iconColumn) || prefs.iconsOpened) && SiteCardPanel.hasSquare(tab.id))
        {
            if ((editingTab != null))
            {
                cancelTabEdit();
            }
            SiteCardPanel.show(@for: tab, @in: this);
        }
        else
        {
            beginTabEdit(tab, card: true);
        }
    }
}
