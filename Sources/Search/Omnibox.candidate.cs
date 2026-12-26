// Generated from Sources/Search/Omnibox.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class FieldState : ObservableObject
{
    public string typed = "";

    public List<Suggestion> offers = new List<Suggestion> {  };

    public string? ending;

    public long? picked;

    public bool pickedByTyping = false;

    public SearchSite? siteOffer;
}

internal struct Omnibox : View
{
    public Browser browser;

    private FieldState typing;

    private Preferences prefs;

    public readonly bool over;

    private static readonly double fieldHeight = (22 + (14 * 2));

    private static readonly double centrePadding = 60;

    private double shake = 0;

    private bool refused = false;

    public bool fitted = false;

    public Tab.ID? tab;

    public double? listOnly;

    public bool high = false;

    public double corner = 0;

    public bool squareTop = false;

    public Omnibox(Browser browser, bool over, bool fitted = false, Tab.ID? tab = null, double? listOnly = null, bool high = false, double corner = 0, bool squareTop = false)
    {
        this.high = high;
        this.corner = corner;
        this.squareTop = squareTop;
        this.browser = browser;
        this.typing = browser.typing;
        this.prefs = browser.prefs;
        this.over = over;
        this.fitted = fitted;
        this.tab = tab;
        this.listOnly = listOnly;
    }

    private bool showsList
    {
        get
        {
            return ((!preview) && ((((!browser.offers.isEmpty) || (browser.siteOffer != null)) || (browser.switcherNote != null))));
        }
    }

    public static HomeTuning? themedTuning(Preferences prefs, bool high)
    {
        return (((!high) && HomeBackground.behind(prefs)) ? prefs.homeTuning : null);
    }

    public static double width(double @in, double scale = 1)
    {
        return Math.Min((Metrics.fieldWidth * scale), Math.Max(0, (@in - 28)));
    }

    public static bool clearsColumn(double window, double column)
    {
        if (!((column > 0)))
        {
            return true;
        }
        return ((((window - width)(@in: window)) / 2) >= (column + 14));
    }

    public record struct Row(Suggestion offer, bool picked) : View
    {
        public Suggestion offer { get; init; } = offer;
        public bool picked { get; init; } = picked;
        private bool hovering = false;
    }
}

private record struct SiteIcon(SearchSite site) : View
{
    public SearchSite site { get; init; } = site;
}

private record struct SiteChip(SearchSite site) : View
{
    public SearchSite site { get; init; } = site;
}

private record struct SiteOfferRow(SearchSite site) : View
{
    public SearchSite site { get; init; } = site;
    private bool hovering = false;
}

private struct Breath : NSViewRepresentable
{
    public static readonly Swift.float strength = 0.07;

    public NSView makeNSView(Context context)
    {
        return new Lung();
    }

    public void updateNSView(NSView view, Context context)
    {
    }

    private sealed class Lung : NSView
    {
        private CGSize breathed = CGSize.zero;
    }
}

internal struct AddressField : NSViewRepresentable
{
    public Browser browser;

    private FieldState typing;

    public Tab.ID? tab;

    private static readonly double defaultSize = 15.5;

    public double size;

    public AddressField(Browser browser, Tab.ID? tab = null, double size = AddressField.defaultSize)
    {
        this.browser = browser;
        this.typing = browser.typing;
        this.tab = tab;
        this.size = size;
    }

    public Coordinator makeCoordinator()
    {
        return new Coordinator(browser: browser);
    }

    public static bool putsOnShow(Tab.ID? tab, Browser @for)
    {
        return (((tab == null) || (tab == @for.activeID)) || (shown.@object(forKey: @for)?.wanted() != true));
    }

    private static readonly string blankPrompt = "Enter a web address";

    private static AttributedString blankPlaceholder(double size)
    {
        return new AttributedString(placeholder(blankPrompt, size: size));
    }

    public sealed class Field : WebsiteAddressField
    {
        public Action? arrived;

        public Func<bool>? isNewTabField;

        private NSTrackingArea? cursorExitArea;

        public NSRange? leftAt;

        private Dictionary<NSAttributedString.Key, Any>? leftLook;

        public Func<bool>? wanted;

        private bool movingWithKeys = false;

        private bool lostWithoutAsking = false;

        public bool handedOff = false;

        public static bool dropsKeysOnMove
        {
            get
            {
                return (Store.testing && Store.settings.@bool(forKey: "test.fieldDropsKeysOnMove"));
            }
        }
    }

    public sealed class Coordinator : NSObject, NSTextFieldDelegate
    {
        public Browser browser;

        public Tab.ID? tab;

        public long answered = (-1);

        public string? placeheld;

        public string synced = "";

        private bool deleting = false;

        public Coordinator(Browser browser)
        {
            this.browser = browser;
        }
    }
}

internal class WebsiteAddressField : RoomyField
{
    public Action<Uri>? pasteAndGo;

    public Func<bool> canPasteAndGo = () => true;

    public Func<string, NSRange, string?>? copyExpandedAddress;
}

internal sealed class RoomyFieldCell : NSTextFieldCell
{
    public static readonly double margin = 4;

    private static NSRect @short(NSRect rect)
    {
        var inner = rect;
        inner.size.width = Math.Max(0, (inner.width - margin));
        return inner;
    }
}
