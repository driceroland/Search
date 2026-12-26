// Generated from Sources/Search/ICloudSync.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct DeviceTabs(string name, string platform, DateTimeOffset at, List<Page> tabs, List<Group>? groups = null)
{
    public record struct Page(string url, string title, Guid? group = null);

    public record struct Group(Guid id, string name, long? colour = null, bool? collapsed = null);
}

internal record struct SharedSettings(string? engine = null, string? custom = null, string? suggest = null, string? look = null);

internal record struct ICloudLedger(bool joined, Dictionary<string, DateTimeOffset> at, Dictionary<string, Data> values, Dictionary<string, Data> fields, Data? state, bool? folders, string? mac, List<Guid>? spacesAgreed)
{
    public string deviceKey
    {
        get
        {
            return ("device." + device);
        }
    }

    public ICloudLedger claimed(string? by)
    {
        if (!((by is { } __swiftOptional1) && (this.mac != __swiftOptional1)))
        {
            return this;
        }
        if ((this.mac == null))
        {
            var mine = this;
            mine.mac = __swiftOptional1;
            return mine;
        }
        return new ICloudLedger(folders: true, mac: __swiftOptional1);
    }

    public bool offer(string key, Data data, DateTimeOffset now)
    {
        if (!(joined && (values[key] != data)))
        {
            return false;
        }
        values[key] = data;
        at[key] = now;
        return true;
    }

    public enum Arrival
    {
        stale,
        taken,
    }

    public void removed(string key)
    {
        values[key] = null;
        at[key] = null;
        fields[key] = null;
    }

    public ICloudLedger fresh()
    {
        return new ICloudLedger(device: device, folders: true, mac: mac);
    }
}

internal static class ICloudMerge
{
    public enum Shape
    {
        device,
        pins,
        folders,
        bookmarks,
        spaces,
        settings,
    }

    public static readonly long recordBudget = 700_000;

    public static string bookmarksKey(long part)
    {
        return ((part <= 1) ? "bookmarks" : $"bookmarks.{(part)}");
    }

    public static List<DeviceTabs.Page> pages(List<(Uri? url, string title, bool shy, bool pinned)> tabs)
    {
        return pages(tabs.map((__swiftArg8_0) => (url: __swiftArg8_0.url, title: __swiftArg8_0.title, shy: __swiftArg8_0.shy, pinned: __swiftArg8_0.pinned, group: null)));
    }

    public static List<Space> union(List<Space> spaces, List<Space> ours)
    {
        return (spaces + ours.filter)((mine) => (!spaces.contains)((__swiftArg12_0) => (__swiftArg12_0.id == mine.id)));
    }

    public static string foldersKey(Guid space)
    {
        return ("pinfolders." + space.uuidString);
    }

    public record struct CloudFolder(Guid id, string name, Guid? parent = null, Uri? feed = null, long? color = null);

    public static CloudFolder forCloud(PinFolder folder)
    {
        return new CloudFolder(id: folder.id, name: folder.name, parent: folder.parent, feed: folder.feed, color: folder.color);
    }

    public static bool bringsRows(List<PinDef> defs)
    {
        return defs.contains((__swiftArg13_0) => (__swiftArg13_0.listed == true));
    }

    public static List<PinFolder> adopt(List<PinFolder> folders, List<PinFolder> local, bool joining)
    {
        var @out = folders.map((folder) => { var folder = folder; var mine = local.first((__swiftArg14_0) => (__swiftArg14_0.id == folder.id)); folder.collapsed = (mine?.collapsed ?? false); folder.items = (((folder.feed != null) && (mine?.feed == folder.feed)) ? mine?.items : null); return folder; });
        if (joining)
        {
            @out += local.filter((mine) => (!folders.contains)((__swiftArg15_0) => (__swiftArg15_0.id == mine.id)));
        }
        return @out;
    }

    public static Space forCloud(Space space)
    {
        var space = space;
        space.downloads = null;
        space.profile = null;
        return space;
    }

    public static SharedSettings settings(Preferences prefs)
    {
        return new SharedSettings(engine: prefs.engine.rawValue, custom: prefs.customEngine, suggest: prefs.customSuggest, look: prefs.look.rawValue);
    }
}

internal sealed class ICloudSync : ObservableObject
{
    public enum Account
    {
        unknown,
        signedIn,
        signedOut,
        restricted,
        offForSearch,
        needsAttention,
        unreachable,
    }

    public bool on;

    public Dictionary<string, DeviceTabs> others = new Dictionary<string, DeviceTabs> {  };

    public DateTimeOffset? lastSynced;

    public string? problem;

    public Account account = Account.unknown;

    public readonly bool available;

    public ICloudEngine? engine;

    private readonly ICloudLocal local;

    private readonly UserDefaults defaults;

    private readonly Uri? @file;

    private readonly Func<ICloudSync, Data?, ICloudEngine> makeEngine;

    private readonly string? mac;

    private Timer? timer;

    private DispatchWorkItem? pending;

    private bool joining = false;

    private long ticks = 0;

    private DispatchWorkItem? retry;

    public long retries = 0;

    public TimeInterval? retryDelay;

    public TimeInterval retryScale = 1;

    public ICloudSync(ICloudLocal local, UserDefaults defaults, Uri? @file, bool available, string? mac = ThisMac.fingerprint, Func<ICloudSync, Data?, ICloudEngine> makeEngine)
    {
        this.local = local;
        this.defaults = defaults;
        this.@file = @file;
        this.available = available;
        this.mac = mac;
        this.makeEngine = makeEngine;
        ledger.mac = mac;
        on = defaults.@bool(forKey: ICloudSync.onKey);
    }

    public bool isScheduled
    {
        get
        {
            return ((((engine != null) || (timer != null)) || (pending != null)) || (!bag.isEmpty));
        }
    }

    public bool joined
    {
        get
        {
            return ledger.joined;
        }
    }

    public void turnOn()
    {
        if (!(available && (!on)))
        {
            return;
        }
        on = true;
        defaults.set(true, forKey: ICloudSync.onKey);
        defaults.removeObject(forKey: ICloudSync.offKey);
        ledger = new ICloudLedger(folders: true, mac: mac);
        save();
        begin();
    }

    public void turnOnOrWait()
    {
        if (!((!on)))
        {
            return;
        }
        if (available)
        {
            turnOn();
            return;
        }
        on = true;
        defaults.set(true, forKey: ICloudSync.onKey);
        defaults.removeObject(forKey: ICloudSync.offKey);
    }

    private void stop()
    {
        bag.removeAll();
        timer?.invalidate();
        timer = null;
        pending?.cancel();
        pending = null;
        engine = null;
        joining = false;
        retry?.cancel();
        retry = null;
        retries = 0;
        retryDelay = null;
    }

    private long order(string key)
    {
        return ((((key == "spaces") ? 0 : key.hasPrefix("pinfolders.")) ? 1 : key.hasPrefix("pins.")) ? 2 : 3);
    }

    public void catchUp()
    {
        if (!(ledger.joined && (ledger.folders != true)))
        {
            return;
        }
        var keys = ledger.values.keys.filter((__swiftArg28_0) => __swiftArg28_0.hasPrefix("pinfolders.")).sorted();
        foreach (var key in keys)
        {
            apply(key, joining: true);
        }
        ledger.folders = true;
        save();
    }

    private Dictionary<string, Data> raw = new Dictionary<string, Data> {  };

    public void forgetAgreedSpaces()
    {
        ledger.spacesAgreed = null;
    }

    public void forgetFields(string key)
    {
        ledger.fields[key] = null;
        engine?.save(new[] { key });
        save();
    }

    public void engineState(Data? state)
    {
        ledger.state = state;
        save();
    }

    public void synced()
    {
        lastSynced = DateTimeOffset.UtcNow;
    }

    public void failed(string message)
    {
        problem = message;
        uploadFailed = true;
    }

    public void sent()
    {
        if (uploadFailed)
        {
            problem = null;
            uploadFailed = false;
        }
        synced();
    }

    private bool uploadFailed = false;

    public static readonly string deletedElsewhere = "Off: Search's data was deleted from iCloud, on another device. Turn on to start again";

    public string? offReason
    {
        get
        {
            return (on ? null : defaults.@string(forKey: ICloudSync.offKey));
        }
    }

    private bool saving = false;

    public static string title(DeviceTabs device)
    {
        return (device.name.isEmpty ? (((device.platform == "ios") ? "iPhone" : "Mac")) : device.name);
    }
}

internal sealed class MacSide : ICloudLocal
{
    public string deviceName
    {
        get
        {
            return Sync.macName;
        }
    }

    public List<DeviceTabs.Page> openTabs()
    {
        var grouped = Shared.prefs.usesTabGroups;
        var windows = Browsers.all.filter((__swiftArg37_0) => ((__swiftArg37_0.profileID == Profile.personalID) && (!__swiftArg37_0.isPopup)));
        List<(Uri? url, string title, bool shy, bool pinned, Guid? group)> rows = new List<(Uri? url, string title, bool shy, bool pinned, Guid? group)> {  };
        foreach (var browser in windows)
        {
            foreach (var tab in (browser.tabs + browser.parkedTabs))
            {
                Guid? group = ((grouped && (tab.pin == null)) ? tab.groupID : null);
                rows.append((url: tab.address, title: tab.title, shy: tab.shy, pinned: (tab.pin != null), group: group));
            }
        }
        return ICloudMerge.pages(rows);
    }

    public List<Space> spaces()
    {
        return Spaces.read(profile: Profile.personalID);
    }

    public void adopt(List<Space> spaces, bool removing)
    {
        var before = spaces();
        if (removing)
        {
            foreach (var gone in before)
            {
                remove(gone);
            }
        }
        Store.settings.set(true, forKey: "spaces.orderKept");
        Spaces.write(spaces, profile: Profile.personalID);
    }

    public List<PinDef> pins(Guid space)
    {
        return Pins.defs(space);
    }

    public List<PinFolder> pinFolders(Guid space)
    {
        return PinFolders.folders(space);
    }

    public void adopt(List<PinFolder> pinFolders, Guid space)
    {
        PinFolders.set(space, pinFolders, from: null);
    }

    public void showRows()
    {
        var prefs = Shared.prefs;
        if (!((!prefs.listsPins) && (Store.settings.@object(forKey: "pins.list") == null)))
        {
            return;
        }
        prefs.listsPins = true;
    }

    public void showSpaces()
    {
        var prefs = Shared.prefs;
        if (!((!prefs.usesSpaces) && (Store.settings.@object(forKey: "spaces") == null)))
        {
            return;
        }
        prefs.usesSpaces = true;
    }

    public List<Bookmark> bookmarks()
    {
        return Profiles.bookmarks(Profile.personalID).roots;
    }

    public void adopt(List<Bookmark> bookmarks)
    {
        Profiles.bookmarks(Profile.personalID).adopt(bookmarks);
    }

    public SharedSettings settings()
    {
        return ICloudMerge.settings(Shared.prefs);
    }

    public void adopt(SharedSettings settings)
    {
        ICloudMerge.apply(settings, to: Shared.prefs);
    }

    public bool spacesOn
    {
        get
        {
            return Shared.prefs.usesSpaces;
        }
    }

    public Guid home()
    {
        return Spaces.home(of: Profile.personalID);
    }
}
