// Generated from Sources/Search/PaneStage.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct PaneStageView(List<Tab> tabs, TabSplit? split, Tab.ID? focused, Action<Guid, List<double>, List<double>?> commit, Action<Tab> focus, Action frames, Action<PaneStage.Action> action, Action<Tab.ID?> hover, Browser? find = null, (Browser browser, Browser.Suggesting asked)? accounts = null, (Browser browser, Browser.ApplePairing pairing)? pairing = null, double corner = 0, bool squareTop = false, double paneHead = 0, Tab.ID? immersed = null, bool transparent = false) : NSViewRepresentable
{
    public List<Tab> tabs { get; init; } = tabs;
    public TabSplit? split { get; init; } = split;
    public Tab.ID? focused { get; init; } = focused;
    public Action<Guid, List<double>, List<double>?> commit { get; init; } = commit;
    public Action<Tab> focus { get; init; } = focus;
    public Action frames { get; init; } = frames;
    public Action<PaneStage.Action> action { get; init; } = action;
    public Action<Tab.ID?> hover { get; init; } = hover;
    public PaneStage makeNSView(Context context)
    {
        return new PaneStage();
    }

    public void updateNSView(PaneStage stage, Context context)
    {
        stage.corner = corner;
        stage.squareTop = squareTop;
        stage.paneHead = paneHead;
        stage.transparent = transparent;
        stage.immersedID = immersed;
        stage.onCommit = commit;
        stage.onFocus = focus;
        stage.onFrames = frames;
        stage.onAction = action;
        stage.onHover = hover;
        stage.show(tabs, split: split, focused: focused);
        stage.showFind(find);
        stage.showAccounts(accounts);
        stage.showPairing(pairing);
    }
}

internal sealed class PaneStage : NSView
{
    public double corner = 0;

    public double paneHead = 0;

    public bool squareTop = false;

    public bool transparent = false;

    private List<CALayer> shadows = new List<CALayer> {  };

    private Func<CGSize>? cardSize;

    private double? cardCorner;

    public void clip(Func<CGSize>? card, double corner)
    {
        cardSize = card;
        cardCorner = corner;
        needsLayout = true;
    }

    public Action<Guid, List<double>, List<double>?>? onCommit;

    public Action<Tab>? onFocus;

    public Action? onFrames;

    public Action<Action>? onAction;

    public Action<Tab.ID?>? onHover;

    private Tab.ID? hovered;

    public enum Action
    {
        swap,
        even,
        separate,
        closeBoth,
    }

    public static readonly double gutter = 7;

    public static readonly double narrowest = 250;

    public static readonly double lowest = 160;

    public static readonly double snap = 15;

    public static readonly double unsnap = 20;

    private List<Tab> tabs = new List<Tab> {  };

    private TabSplit? split;

    private Tab.ID? focused;

    private FindHost? findBar;

    private double? findWidth;

    private AccountHost? accountList;

    private Tab.ID? accountsFor;

    private PairingHost? pairingCard;

    private Tab.ID? pairingFor;

    private List<StageView> slots = new List<StageView> {  };

    private List<PaneDivider> moreDividers = new List<PaneDivider> {  };

    private List<PaneDivider> dividers
    {
        get
        {
            return (new[] { divider } + moreDividers);
        }
    }

    private List<AnyCancellable> watching = new List<AnyCancellable> {  };

    private List<ObjectIdentifier> watched = new List<ObjectIdentifier> {  };

    private bool queued = false;

    private Any? monitor;

    private Dictionary<Tab.ID, CGRect> told = new Dictionary<Tab.ID, CGRect> {  };

    private Dictionary<Tab.ID, CGRect> held = new Dictionary<Tab.ID, CGRect> {  };

    private DispatchWorkItem? rebacking;

    private record struct Live(List<double> sizes, List<double> across);

    private Live? live;

    private TabSplit.Seam? liveSeam;

    private bool snapped = false;

    private bool dragged = false;

    private long generation = 0;

    private List<NSImageView> pictures = new List<NSImageView> {  };

    private List<(NSImageView, CGRect, CGRect)> motionLog = new List<(NSImageView, CGRect, CGRect)> {  };

    private NSView? page(Tab tab)
    {
        return ((((!tab.isWeb) || tab.asleep) || tab.floating) ? null : tab.web);
    }

    private List<ObjectIdentifier?> fed = new List<ObjectIdentifier?> {  };

    private bool fits(TabSplit shape)
    {
        return shape.fits(@in: bounds.size, gutter: Self.gutter, least: Self.least);
    }

    private bool paired
    {
        get
        {
            return (((tabs.count >= 2) && (immersed == null)) && fits(shape));
        }
    }

    private TabSplit.Geometry geometry
    {
        get
        {
            return shape.geometry(@in: bounds.size, gutter: Self.gutter, least: Self.least, sizes: live?.sizes, across: live?.across);
        }
    }

    public Tab.ID? immersedID = null;

    private NSKeyValueObservation? leaving;

    private bool shown(long index)
    {
        if ((tabs.count < 2))
        {
            return true;
        }
        if ((immersed is { } __swiftOptional8))
        {
            return (index == __swiftOptional8);
        }
        if ((fits(shape) || (bounds.width == 0)))
        {
            return true;
        }
        return (tabs[index].id == ((focused ?? tabs[0].id)));
    }

    private static bool drawsBackground(WKWebView web, bool on)
    {
        if (!(web.responds(to: new NSSelectorFromString("_setDrawsBackground:"))))
        {
            return false;
        }
        web.setValue(on, forKey: "drawsBackground");
        return true;
    }

    private long pageCount
    {
        get
        {
            return tabs.count;
        }
    }

    private void act(Action action)
    {
        onAction(action);
    }

    private void hover(Tab.ID? id)
    {
        if (!((hovered != id)))
        {
            return;
        }
        hovered = id;
        onHover(id);
    }
}

internal sealed class PaneDivider : NSView
{
    public long index = 0;

    public bool upright = true;

    public bool card = false;

    private bool hovering = false;

    private DispatchWorkItem? dwell;

    private bool dragging = false;

    private bool lit
    {
        get
        {
            return (hovering || dragging);
        }
    }

    private void paint()
    {
        effectiveAppearance.performAsCurrentDrawingAppearance(() => { pill.backgroundColor = ((lit ? Palette.NS.muted : Palette.NS.faint)).cgColor; seam.backgroundColor = Palette.NS.hairline.cgColor; });
        seam.isHidden = card;
    }

    private void place()
    {
        if (upright)
        {
            var length = Math.Min(bounds.height, (lit ? Grip.lit : Grip.rest));
            pill.frame = new CGRect(x: (((bounds.width - Grip.width)) / 2), y: (((bounds.height - length)) / 2), width: Grip.width, height: length);
            seam.frame = new CGRect(x: (((bounds.width - 1)) / 2), y: 0, width: 1, height: bounds.height);
        }
        else
        {
            var length = Math.Min(bounds.width, (lit ? Grip.lit : Grip.rest));
            pill.frame = new CGRect(x: (((bounds.width - length)) / 2), y: (((bounds.height - Grip.width)) / 2), width: length, height: Grip.width);
            seam.frame = new CGRect(x: 0, y: (((bounds.height - 1)) / 2), width: bounds.width, height: 1);
        }
        pill.cornerRadius = (Grip.width / 2);
    }
}

internal record struct CardsOverPage(Tab.ID tab) : View
{
    public Tab.ID tab { get; init; } = tab;
    public Browser browser;
}

private record struct AccountsOver(Browser browser, Browser.Suggesting asked) : NSViewRepresentable
{
    public Browser browser { get; init; } = browser;
    public Browser.Suggesting asked { get; init; } = asked;
}

private record struct PairingOver(Browser browser, Browser.ApplePairing pairing) : NSViewRepresentable
{
    public Browser browser { get; init; } = browser;
    public Browser.ApplePairing pairing { get; init; } = pairing;
    private ApplePairingCard card
    {
        get
        {
            return new ApplePairingCard(browser: browser, apple: browser.applePasswords, pairing: pairing);
        }
    }
}
