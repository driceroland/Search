// Generated from Sources/Search/Archive.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Archived(Uri url, string title, DateTimeOffset closed)
{
    public Uri url { get; init; } = url;
    public string title { get; init; } = title;
    public DateTimeOffset closed { get; init; } = closed;
    public string label
    {
        get
        {
            return (title.isEmpty ? Address.withoutWWW(Address.editable(url)) : title);
        }
    }

    public string site
    {
        get
        {
            return Address.withoutWWW((url.host() ?? Address.editable(url)));
        }
    }
}

internal sealed class Archive : ObservableObject
{
    public List<Archived> tabs = new List<Archived> {  };

    public readonly Uri @file;

    private bool retired = false;

    private static Dictionary<Guid, Archive> made = new Dictionary<Guid, Archive> {  };

    public static string fileName(Guid of)
    {
        return ((of == Profile.personalID) ? "archive.json" : $"archive-{(of.uuidString)}.json");
    }

    public static void forget(Guid profile)
    {
        made.removeValue(forKey: profile)?.retired = true;
        Disk.remove(Store.@file(fileName(of: profile)));
    }

    public void remove(Archived.ID id)
    {
        if (!(tabs.contains(where: (__swiftArg3_0) => (__swiftArg3_0.id == id))))
        {
            return;
        }
        tabs.removeAll((__swiftArg4_0) => (__swiftArg4_0.id == id));
        save();
    }

    public void clear(DateTimeOffset? since)
    {
        if (!((since is { } __swiftOptional5)))
        {
            clear();
            return;
        }
        var kept = tabs.filter((__swiftArg6_0) => (__swiftArg6_0.closed < __swiftOptional5));
        if (!((kept.count != tabs.count)))
        {
            return;
        }
        tabs = kept;
        save();
    }
}

partial class Browser
{
    public Archive archive
    {
        get
        {
            return Archive.of(profileID);
        }
    }
}

internal struct ArchivePanel : View
{
    public ArchivePanel() { }

    public Browser browser;

    public Archive archive;

    private bool hunting;

    private string hunt = "";

    private List<Archived> listed
    {
        get
        {
            return archive.listed(matching: hunt);
        }
    }

    private string empty
    {
        get
        {
            return ((browser.prefs.tabLife.interval == null) ? "Tabs never close by themselves (Settings › Tabs)." : "Nothing yet. Tabs Search closes for you land here.");
        }
    }

    private record struct Line(string id, Kind kind, bool first = false)
    {
        public string id { get; init; } = id;
        public Kind kind { get; init; } = kind;
    }

    private record struct Row(Archived tab, Action go, Action remove) : View
    {
        public Archived tab { get; init; } = tab;
        public Action go { get; init; } = go;
        public Action remove { get; init; } = remove;
        private bool hovering = false;
    }
}
