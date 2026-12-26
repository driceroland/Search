// Generated from Sources/Search/AddressLine.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal enum AddressWidth
{
    small,
    medium,
}

internal static class AddressWidthRawValues
{
    public static string RawValue(AddressWidth value) => value switch
    {
        AddressWidth.small => "small",
        AddressWidth.medium => "medium",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum AddressPlace
{
    side,
    page,
}

internal static class AddressPlaceRawValues
{
    public static string RawValue(AddressPlace value) => value switch
    {
        AddressPlace.side => "side",
        AddressPlace.page => "page",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct AddressLine(double height = 28, bool towardsWindow = true, AnyView? trailing = null, bool cardAtEnd = false, Tab? tab = null) : View
{
    public Browser browser;

    public static readonly double after = 8;

    public static (CGRect label, double wants)? drawn;

    public static CGRect? drawnLine;

    public static Look? drawnLook;

    public enum Look
    {
        full,
        centred,
        pill,
    }

    public static class LookRawValues
    {
        public static string RawValue(Look value) => value switch
        {
            Look.full => "full",
            Look.centred => "centred",
            Look.pill => "pill",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    private record struct Shown(bool pane, double height, AnyView? trailing, bool cardAtEnd, bool towardsWindow) : View
    {
        public bool pane { get; init; } = pane;
        public double height { get; init; } = height;
        public AnyView? trailing { get; init; } = trailing;
        public bool cardAtEnd { get; init; } = cardAtEnd;
        public bool towardsWindow { get; init; } = towardsWindow;
        public Browser browser;

        public Preferences prefs;

        public Tab tab;

        private CGRect frame = CGRect.zero;

        private bool hovered = false;

        private bool copied = false;

        private long copies = 0;

        private CGRect middle = CGRect.zero;

        private double site = 0;

        private Any? clicks;

        private Uri? pageURL
        {
            get
            {
                return (tab.page?.url ?? tab.address);
            }
        }

        private string address
        {
            get
            {
                return (pageURL?.absoluteString ?? "");
            }
        }

        private bool bare
        {
            get
            {
                return ((prefs.siteOnlyAddress && tab.isWeb) && (!address.isEmpty));
            }
        }

        private AddressLine.Look look
        {
            get
            {
                return AddressLine.look(siteOnly: prefs.siteOnlyAddress, arc: prefs.usesArcSidebar, inColumn: (!towardsWindow));
            }
        }

        private bool editing
        {
            get
            {
                return (browser.editingInline && (((!pane) || (browser.activeID == tab.id))));
            }
        }
    }
}

private record struct ViewAnchor(Box box) : NSViewRepresentable
{
    public Box box { get; init; } = box;
    public NSView makeNSView(Context context)
    {
        var view = new NSView();
        box.view = view;
        return view;
    }

    public void updateNSView(NSView view, Context context)
    {
        box.view = view;
    }
}
