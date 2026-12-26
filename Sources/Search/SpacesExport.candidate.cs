// Generated from Sources/Search/SpacesExport.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class SpacesExport
{
    public static readonly string format = "search-spaces";

    public static readonly long version = 1;

    public record struct Bundle(DateTimeOffset exported, List<Profile> profiles);

    public record struct Profile(string name, List<Pin> everySpace, List<Space> spaces);

    public record struct Space(string name, long colour, string? icon, SpaceGradient? gradient, List<Pin> pins, List<Folder> folders, List<Tab> tabs, List<Group> groups);

    public record struct Pin(string title, string url, bool listed = false, string? folder = null);

    public record struct Folder(string id, string name, string? parent = null, long? color = null, string? feed = null, List<Link>? items = null);

    public record struct Link(string title, string url);

    public record struct Tab(string title, string url, string? group = null);

    public record struct Group(string id, string name);

    private static ArcSidebar.Item? item(Pin pin)
    {
        return item(pin.title, pin.url);
    }
}

internal sealed class SpacesExportChooser : NSObject
{
    public SpacesExportChooser(NSSavePanel panel)
    {
        this.panel = panel;
    }
}
