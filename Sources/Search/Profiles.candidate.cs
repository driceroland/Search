// Generated from Sources/Search/Profiles.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Profile(Guid id, string name, Guid home, string? downloads = null)
{
    public bool isPersonal
    {
        get
        {
            return (id == Profile.personalID);
        }
    }
}

internal sealed class Profiles : ObservableObject
{
    public List<Profile> list;

    private Profiles()
    {
        list = Profiles.read();
    }

    public bool several
    {
        get
        {
            return (list.count > 1);
        }
    }

    private static Dictionary<Guid, WKWebsiteDataStore> stores = new Dictionary<Guid, WKWebsiteDataStore> {  };

    public static List<WKWebsiteDataStore> madeStores
    {
        get
        {
            return new Array(stores.values);
        }
    }

    private static Dictionary<Guid, History> histories = new Dictionary<Guid, History> {  };

    private static Dictionary<Guid, Bookmarks> bookmarkLists = new Dictionary<Guid, Bookmarks> {  };

    public static void flushHistories()
    {
        foreach (var history in histories.values)
        {
            history.flush();
        }
    }

    public Profile add(string named, Space? home = null)
    {
        var id = Guid.NewGuid();
        var space = (home ?? new Space(id: Guid.NewGuid(), name: named, colour: 0, icon: "house"));
        space.profile = id;
        space.sharesSignIns = true;
        var made = new Profile(id: id, name: named, home: space.id);
        list.append(made);
        write();
        Spaces.write((Spaces.read() + new[] { space }));
        return made;
    }

    public List<Space> spaces(Guid of)
    {
        return Spaces.read(profile: of);
    }
}

internal struct ProfileBadge : View
{
    public ProfileBadge() { }

    public static readonly double width = 26;

    public Browser browser;

    private bool hovering = false;

    private string name
    {
        get
        {
            return profiles.profile(browser.profileID).name;
        }
    }
}

internal static class ProfileMenu
{
    private sealed class Action : NSObject
    {
        public readonly Action run;

        public Action(Action run)
        {
            this.run = run;
        }

        public void fire()
        {
            run();
        }
    }

    private static List<Action> actions = new List<Action> {  };

    public static void askNew()
    {
        Ask.name("New Profile", detail: (OneWindow.on ? "A separate set of spaces with its own sign-ins, history and bookmarks." : "A separate set of spaces with its own sign-ins, history and bookmarks, in a window of its own."), placeholder: "Work", confirm: "Create", (name) => { var made = Profiles.shared.add(named: name); Browsers.open(profile: made.id); });
    }
}

internal struct ProfileList : View
{
    public ProfileList() { }

    public Browser browser;
}

internal record struct OrderButtons(string name, long index, long count, Action<long> move) : View
{
    public string name { get; init; } = name;
    public long index { get; init; } = index;
    public long count { get; init; } = count;
    public Action<long> move { get; init; } = move;
    public View body
    {
        get
        {
            return new HStack(spacing: 4, () => { new OrderButton(symbol: "chevron.up", label: $"Move {(name)} up", enabled: (index > 0), step: (-1), move: move); new OrderButton(symbol: "chevron.down", label: $"Move {(name)} down", enabled: ((index + 1) < count), step: 1, move: move); });
        }
    }
}

private record struct OrderButton(string symbol, string label, bool enabled, long step, Action<long> move) : View
{
    public string symbol { get; init; } = symbol;
    public string label { get; init; } = label;
    public bool enabled { get; init; } = enabled;
    public long step { get; init; } = step;
    public Action<long> move { get; init; } = move;
    private bool hovering = false;
}

internal struct ProfilesSettings : View
{
    public ProfilesSettings() { }

    public Browser browser;

    public View body
    {
        get
        {
            return new Card(() => { new Line("Profiles", "Separate sets of spaces, each with its own sign-ins, history and bookmarks, in windows of their own. Passwords and settings are shared. Extensions can be kept separate.", () => new Pill("New Profile…", () => ProfileMenu.askNew())); new ProfileList(browser: browser); });
        }
    }

    public record struct Row(Profile profile, bool current, List<string> spaces, long index, long count) : View
    {
        public Profile profile { get; init; } = profile;
        public bool current { get; init; } = current;
        public List<string> spaces { get; init; } = spaces;
        public long index { get; init; } = index;
        public long count { get; init; } = count;
    }
}
