// Generated from Sources/Search/DevMode.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class DevMode : ObservableObject
{
    public Dictionary<string, bool> sites;

    private Dictionary<string, bool> shySites = new Dictionary<string, bool> {  };

    public HashSet<string> reach;

    public Dictionary<Tab.ID, Spin> reloadSpins = new Dictionary<Tab.ID, Spin> {  };

    public record struct Spin(long count, DateTimeOffset at);

    private readonly UserDefaults store;

    public bool? localOverride;

    public bool local
    {
        get
        {
            return (localOverride ?? Shared.prefs.developerLocal);
        }
    }

    public bool isOn(Tab tab)
    {
        return isOn(tab.pageAddress, shy: tab.shy);
    }

    public void toggle(Tab tab)
    {
        set((!isOn)(tab), @for: tab.pageAddress, shy: tab.shy);
    }

    public bool offersReach(Uri? url, bool shy)
    {
        return (((url?.scheme?.lowercased() == "https") && isOn(url, shy: shy)) && LocalServers.possible);
    }

    public void setReachesLocal(bool on, Tab @for)
    {
        setReachesLocal(on, @for: @for.pageAddress, shy: @for.shy);
        @for.rearm();
        if (on)
        {
            @for.reload();
        }
    }

    public void spinReload(Tab.ID tab)
    {
        var now = DateTimeOffset.UtcNow;
        var count = (((reloadSpins[tab]?.count ?? 0)) + 1);
        reloadSpins = reloadSpins.filter((__swiftArg7_0) => (now.timeIntervalSince(__swiftArg7_0.value.at) < 5));
        reloadSpins[tab] = new Spin(count: count, at: now);
    }
}

internal record struct DevBar(Browser browser) : View
{
    public Browser browser { get; init; } = browser;
    public Tab tab;

    private bool barHovered = false;

    private DevTool? hoveredTool;

    private bool tipShown = false;

    private bool copied = false;

    private bool inspectorOpen = false;

    private void hover(DevTool tool, bool inside)
    {
        if (inside)
        {
            hoveredTool = tool;
        }
        else
        {
            if ((hoveredTool == tool))
            {
                hoveredTool = null;
            }
        }
    }
}

private record struct DevToolButton(string symbol, string? activeSymbol, string title, string? detail, string? keys, bool on, long spinCount, DateTimeOffset spinAt, bool danger, bool hovered, bool tipShown, Action action) : View
{
    public string symbol { get; init; } = symbol;
    public string title { get; init; } = title;
    public Action action { get; init; } = action;
}

private record struct DevTipContent(string title, string? detail = null, string? keys = null) : View
{
    public string title { get; init; } = title;
}

private record struct DevToolIcon(string symbol, string? activeSymbol, bool on, Color foreground, Color fill, AnyShape shape, long spinCount, DateTimeOffset spinAt) : View
{
    public string symbol { get; init; } = symbol;
    public bool on { get; init; } = on;
    public Color foreground { get; init; } = foreground;
    public Color fill { get; init; } = fill;
    public AnyShape shape { get; init; } = shape;
    private double angle = 0;

    private void followSpin()
    {
        if (!((spinCount > 0)))
        {
            return;
        }
        var target = (checked((double)(spinCount)) * 360);
        if ((DateTimeOffset.UtcNow.timeIntervalSince(spinAt) < 0.6))
        {
            var @base = (target - 360);
            if ((angle != @base))
            {
                var quiet = new Transaction();
                quiet.disablesAnimations = true;
                withTransaction(quiet, () => { angle = @base; });
            }
            DispatchQueue.main.async(() => { if ((angle != target)) {     angle = target; } });
        }
        else
        {
            if ((angle != target))
            {
                angle = target;
            }
        }
    }
}

private record struct DevTip(string title, string? detail = null, string? keys = null) : View
{
    public string title { get; init; } = title;
}

private struct DevTipHeightKey : PreferenceKey
{
    public static readonly double defaultValue = 0;

    public static void reduce(double value, Func<double> nextValue)
    {
        value = Math.Max(value, nextValue());
    }
}

private record struct DevPress(double scale = 0.92) : ButtonStyle
{
}

private record struct DevAddressFit(double cap) : Layout
{
    public void placeSubviews(CGRect @in, ProposedViewSize proposal, Subviews subviews, void cache)
    {
        subviews.first?.place(at: @in.origin, proposal: new ProposedViewSize(width: @in.width, height: @in.height));
    }
}

internal record struct DevAddressText(Uri url) : View
{
    public Uri url { get; init; } = url;
}

internal record struct DevAddress
{
    public string lead;

    public string host;

    public string rest;

    public DevAddress(string lead, string host, string rest)
    {
        this.lead = lead;
        this.host = host;
        this.rest = rest;
    }

    public string joined
    {
        get
        {
            return ((lead + host) + rest);
        }
    }
}
