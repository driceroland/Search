// Generated from Sources/Search/Sync.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class SyncSettings
{
    public record struct Setting(string key, Func<Preferences, string?> read, Action<Preferences, string> write)
    {
        public string key { get; init; } = key;
        public Func<Preferences, string?> read { get; init; } = read;
        public Action<Preferences, string> write { get; init; } = write;
    }

    public static readonly HashSet<string> known = new[] { "look", "glyph", "search.engine", "search.custom", "search.customSuggest", "search.suggest", "search.keywords", "spaces", "pins.list", "pins.home", "tabs.close.after", "tabs.newPlace", "tabs.shortcuts", "shield", "privacy.clickIDs", "privacy.gpc", "bookmarks.bar", "bookmarks.side", "quit.confirm" };

    private static Setting retired(Setting setting)
    {
        return new Setting(key: setting.key, read: setting.read, write: (prefs, text) => { if (Retired.synced) {     setting.write(prefs, text); } });
    }

    public static readonly HashSet<string> defaultChanged = new[] { "glyph" };
}

internal sealed class Sync : ObservableObject
{
    public Uri? folder;

    public DateTimeOffset? lastSynced;

    public string? problem;

    public List<string> others = new List<string> {  };

    public bool on
    {
        get
        {
            return (folder != null);
        }
    }

    public readonly string device = Sync.device(@in: Store.settings, mac: ThisMac.fingerprint);

    private Timer? timer;

    private DispatchWorkItem? pending;

    private Dictionary<string, DispatchSourceFileSystemObject> watchers = new Dictionary<string, DispatchSourceFileSystemObject> {  };

    private bool running = false;

    private long generation = 0;

    private Sync()
    {
    }

    private Uri? root
    {
        get
        {
            return folder?.appendingPathComponent(Sync.inside, isDirectory: true);
        }
    }

    private List<string> scopes
    {
        get
        {
            return (new[] { "app" } + Profiles.shared.list.map)((__swiftArg5_0) => Sync.scope(__swiftArg5_0.id));
        }
    }

    private record struct Read(bool made, Dictionary<string, SyncEntry>? state, List<Dictionary<string, SyncEntry>> theirs, List<string> names, SyncFile? written);

    public string summary
    {
        get
        {
            if (!((folder is { } __swiftOptional7)))
            {
                return "";
            }
            var place = __swiftOptional7.path;
            var drive = (new NSHomeDirectory() + "/Library/Mobile Documents/com~apple~CloudDocs");
            if (place.hasPrefix(drive))
            {
                place = ("iCloud Drive" + place.dropFirst)(drive.count);
            }
            place = place.replacingOccurrences(of: new NSHomeDirectory(), with: "~");
            if ((problem is { } __swiftOptional8))
            {
                return $"{(place)}: {(__swiftOptional8.lowercased())}";
            }
            if (!((lastSynced is { } __swiftOptional9)))
            {
                return place;
            }
            var when = new RelativeDateTimeFormatter().localizedString(@for: __swiftOptional9, relativeTo: DateTimeOffset.UtcNow);
            var with = (others.isEmpty ? "no other Mac yet" : others.joined(separator: ", "));
            return $"{(place)} · {(with)} · {(when)}";
        }
    }
}
