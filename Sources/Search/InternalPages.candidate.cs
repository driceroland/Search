// Generated from Sources/Search/InternalPages.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct InternalPage
{
    public enum Kind
    {
        settings,
        history,
        downloads,
        bookmarks,
        passwords,
        archive,
        importing,
        notes,
    }

    public static class KindRawValues
    {
        public static string RawValue(Kind value) => value switch
        {
            Kind.settings => "settings",
            Kind.history => "history",
            Kind.downloads => "downloads",
            Kind.bookmarks => "bookmarks",
            Kind.passwords => "passwords",
            Kind.archive => "archive",
            Kind.importing => "import",
            Kind.notes => "release-notes",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public Kind kind;

    public string? detail;

    public InternalPage(Kind kind, string? detail = null)
    {
        this.kind = kind;
        this.detail = ((detail?.isEmpty == true) ? null : detail);
    }

    public static readonly string scheme = "search";

    public NSImage? glyph
    {
        get
        {
            var image = new NSImage(systemSymbolName: symbol, accessibilityDescription: title);
            image?.isTemplate = true;
            return image;
        }
    }
}

private struct AsTabKey : EnvironmentKey
{
    public static readonly bool defaultValue = false;
}

private record struct ListHeight(double cap) : ViewModifier
{
    public double cap { get; init; } = cap;
}

internal record struct OwnPageScale(double zoom) : ViewModifier
{
    public double zoom { get; init; } = zoom;
}

internal record struct InternalPageView(InternalPage page, double corner = 0, bool squareTop = false) : View
{
    public InternalPage page { get; init; } = page;
    public Browser browser;

    public Tab tab;
}

internal static class OwnPageWheel
{
    private static long depth = 0;

    private static Any? monitor;

    public static void ended()
    {
        depth = Math.Max(0, (depth - 1));
        if (!((depth == 0) && (monitor is { } __swiftOptional1)))
        {
            return;
        }
        NSEvent.removeMonitor(__swiftOptional1);
        this.monitor = null;
    }
}
