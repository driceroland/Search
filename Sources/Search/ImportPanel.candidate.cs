// Generated from Sources/Search/ImportPanel.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct ImportPanel : View
{
    public ImportPanel() { }

    public Browser browser;

    private List<ImportSource> sources = new List<ImportSource> {  };

    private List<Chromium.Unavailable> unreadable = new List<Chromium.Unavailable> {  };

    private string? folderError;

    private bool looking = true;

    private ImportSource? pick;

    private Dictionary<string, List<ImportSource.Profile>> profiles = new Dictionary<string, List<ImportSource.Profile>> {  };

    private Dictionary<string, string> usual = new Dictionary<string, string> {  };

    private Dictionary<string, string> chosen = new Dictionary<string, string> {  };

    private Dictionary<string, ImportSource.Preview> previews = new Dictionary<string, ImportSource.Preview> {  };

    private bool wantsPasswords = true;

    private bool wantsBookmarks = true;

    private bool wantsHistory = true;

    private bool wantsExtensions = false;

    private Guid? extensionDestination;

    private bool wantsTabs = false;

    private bool replaceBookmarks = false;

    private bool wantsArc = true;

    private Dictionary<string, (long spaces, long pinned)> arcCounts = new Dictionary<string, (long spaces, long pinned)> {  };

    private bool forExtensions = false;

    private bool bringing = false;

    private List<Said>? brought;

    private bool marksLanded = false;

    private bool safariSteps = false;

    private bool arcLanded = false;

    private string? arcSaid;

    public record struct Said(bool ok, string text)
    {
        public bool ok { get; init; } = ok;
        public string text { get; init; } = text;
    }

    private string arcDetail((long spaces, long pinned) arc, ImportSource source)
    {
        var spaces = ((arc.spaces == 1) ? "1 space" : $"{(arc.spaces)} spaces");
        var favourites = ((source.name == "Zen") ? "Essentials" : "favourites");
        var head = (source.sidebarAsksKey ? $"Its spaces, pinned tabs and folders, read with {(source.name)}'s key when you bring them in — each a space here, the {(favourites)} as pins" : $"{(spaces)}, {(arc.pinned)} pinned — each a space here, the {(favourites)} as pins");
        if ((browser.prefs.listsPins && browser.prefs.pinFolders))
        {
            return (head + ", its pinned pages as rows under them, in its folders as folders of rows");
        }
        return (browser.prefs.listsPins ? (head + ", its pinned pages as rows under them, and the ones it filed in a folder as tabs in a group of that name") : (head + ", its pinned tabs asleep in it"));
    }

    private bool takesArc(ImportSource source)
    {
        return ((wantsArc && source.sessionRepeatsSpaces) && (arcCounts[key(source, profile(of: source))] != null));
    }

    private bool bringsTabs(ImportSource source)
    {
        return ((((previews[key(source, profile(of: source))]?.session.tabs ?? 0)) > 0) && (!takesArc)(source));
    }

    private string key(ImportSource source, string? profile)
    {
        return $"{(source.id)}/{((profile ?? ""))}";
    }

    private string? profile(ImportSource of)
    {
        var id = (chosen[of.id] ?? (usual[of.id] ?? ""));
        return (id.isEmpty ? null : id);
    }

    private record struct Row(string name, string detail, string can, bool chosen, Action pick) : View
    {
        public string name { get; init; } = name;
        public string detail { get; init; } = detail;
        public string can { get; init; } = can;
        public bool chosen { get; init; } = chosen;
        public Action pick { get; init; } = pick;
        private bool hovering = false;
    }
}
