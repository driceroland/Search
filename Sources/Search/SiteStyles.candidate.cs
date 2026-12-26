// Generated from Sources/Search/SiteStyles.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class SiteStyles : ObservableObject
{
    public static readonly string element = "office-style";

    public bool on = false;

    public Dictionary<string, string> byHost = new Dictionary<string, string> {  };

    private readonly Uri @file;

    private bool saving = false;

    public SiteStyles(Uri @file)
    {
        this.@file = @file;
        load();
    }

    public static string? host(Uri? of)
    {
        return Dusk.host(of: of);
    }

    public string written(string on)
    {
        return (byHost[on] ?? "");
    }

    public List<string> hosts
    {
        get
        {
            return byHost.keys.sorted();
        }
    }

    public void remove(string on)
    {
        set("", on: on);
    }

    public static string script(string css)
    {
        return $"({(apply)})({(literal(css))});";
    }

    public static readonly string live = $"({(apply)})(css);";

    public void writeNow()
    {
        Self.write(byHost, to: @file);
    }
}

internal record struct StylePanel(string host) : View
{
    public string host { get; init; } = host;
    public Browser browser;

    private string text = "";

    private DispatchWorkItem? pending;

    private bool typing;

    private CGSize? start;

    private bool over = false;

    public static CGSize kept
    {
        get
        {
            var width = Store.settings.@double(forKey: "sitestyle.width");
            var height = Store.settings.@double(forKey: "sitestyle.height");
            if (!((width > 0) && (height > 0)))
            {
                return first;
            }
            return new CGSize(width: Math.Max(width, least.width), height: Math.Max(height, least.height));
        }
    }

    public static void keep(CGSize size)
    {
        Store.settings.set(checked((double)(size.width)), forKey: "sitestyle.width");
        Store.settings.set(checked((double)(size.height)), forKey: "sitestyle.height");
    }

    public static CGSize most(CGSize? @in)
    {
        if (!((@in is { } __swiftOptional1) && (__swiftOptional1.width > 0) && (__swiftOptional1.height > 0)))
        {
            return new CGSize(width: 1200, height: 900);
        }
        return new CGSize(width: Math.Max(least.width, (__swiftOptional1.width - 28)), height: Math.Max(least.height, ((((__swiftOptional1.height - Metrics.strip) - 8) - 14) - 150)));
    }

    public static CGSize pulled(CGSize from, CGSize by, CGSize? room)
    {
        var most = most(@in: room);
        return new CGSize(width: Math.Min(Math.Max((from.width - by.width), least.width), most.width), height: Math.Min(Math.Max((from.height + by.height), least.height), most.height));
    }

    private CGSize? room
    {
        get
        {
            return browser.window?.contentView?.bounds.size;
        }
    }

    private void close()
    {
        pending?.cancel();
        SiteStyles.shared.set(text, on: host);
        browser.styling = null;
    }
}

internal struct SiteStylesControl : View
{
    public SiteStylesControl() { }

    public Preferences prefs;
}
