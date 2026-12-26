// Generated from Sources/Search/Import.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Chromium
{
    private static readonly string encryptedBookmarks = "EncryptedBookmarks2";

    public record struct Source(string name, string folder, string service, string account, string app, bool importsPasswords = true, Uri? rootOverride = null)
    {
        public string name { get; init; } = name;
        public string folder { get; init; } = folder;
        public string service { get; init; } = service;
        public string account { get; init; } = account;
        public string app { get; init; } = app;
        public string id
        {
            get
            {
                return name;
            }
        }

        public List<Uri> profiles
        {
            get
            {
                return discovery.profiles;
            }
        }

        public Uri? @file(string name, Uri? @in = null)
        {
            var root = root.resolvingSymlinksInPath();
            var url = ((@in ?? root)).appendingPathComponent(name);
            return (contains(url, @in: root) ? url.resolvingSymlinksInPath() : null);
        }

        private bool contains(Uri url, Uri @in)
        {
            var path = url.resolvingSymlinksInPath().standardizedFileURL.path;
            var @base = @in.standardizedFileURL.path;
            return ((path == @base) || path.hasPrefix((@base + "/")));
        }

        public List<Uri> profiles(string? only)
        {
            if (!((only is { } __swiftOptional4)))
            {
                return profiles;
            }
            return profiles.filter((__swiftArg5_0) => (__swiftArg5_0.lastPathComponent == __swiftOptional4));
        }

        public bool appInstalled
        {
            get
            {
                var home = FileManager.@default.homeDirectoryForCurrentUser.appendingPathComponent("Applications");
                return new[] { new URL(fileURLWithPath: "/Applications"), home }.contains((__swiftArg6_0) => FileManager.@default.fileExists(atPath: __swiftArg6_0.appendingPathComponent(app).path));
            }
        }
    }

    public static readonly List<Source> known = new List<Source> { new Source(name: "Dia", folder: "Dia/User Data", service: "Dia Safe Storage", account: "Dia", app: "Dia.app"), new Source(name: "Chrome", folder: "Google/Chrome", service: "Chrome Safe Storage", account: "Chrome", app: "Google Chrome.app"), new Source(name: "ego lite", folder: "Citro Labs/ego lite", service: "", account: "", app: "ego lite.app", importsPasswords: false), new Source(name: "Arc", folder: "Arc/User Data", service: "Arc Safe Storage", account: "Arc", app: "Arc.app"), new Source(name: "Brave", folder: "BraveSoftware/Brave-Browser", service: "Brave Safe Storage", account: "Brave", app: "Brave Browser.app"), new Source(name: "Edge", folder: "Microsoft Edge", service: "Microsoft Edge Safe Storage", account: "Microsoft Edge", app: "Microsoft Edge.app"), new Source(name: "Vivaldi", folder: "Vivaldi", service: "Vivaldi Safe Storage", account: "Vivaldi", app: "Vivaldi.app"), new Source(name: "Chromium", folder: "Chromium", service: "Chromium Safe Storage", account: "Chromium", app: "Chromium.app"), new Source(name: "Chrome Beta", folder: "Google/Chrome Beta", service: "Chrome Safe Storage", account: "Chrome", app: "Google Chrome Beta.app"), new Source(name: "Chrome Dev", folder: "Google/Chrome Dev", service: "Chrome Safe Storage", account: "Chrome", app: "Google Chrome Dev.app"), new Source(name: "Chrome Canary", folder: "Google/Chrome Canary", service: "Chrome Safe Storage", account: "Chrome", app: "Google Chrome Canary.app"), new Source(name: "Opera", folder: "com.operasoftware.Opera", service: "Opera Safe Storage", account: "Opera", app: "Opera.app"), new Source(name: "Opera GX", folder: "com.operasoftware.OperaGX", service: "Opera Safe Storage", account: "Opera", app: "Opera GX.app"), new Source(name: "Helium", folder: "net.imput.helium", service: "Helium Storage Key", account: "Helium", app: "Helium.app"), new Source(name: "Comet", folder: "Comet", service: "Comet Safe Storage", account: "Comet", app: "Comet.app"), new Source(name: "Thorium", folder: "Thorium", service: "Thorium Safe Storage", account: "Thorium", app: "Thorium.app"), new Source(name: "Naver Whale", folder: "Naver/Whale", service: "Whale Safe Storage", account: "Whale", app: "Whale.app"), new Source(name: "Island", folder: "Island", service: "Island Safe Storage", account: "Island", app: "Island.app"), new Source(name: "Sidekick", folder: "Sidekick", service: "Sidekick Safe Storage", account: "Sidekick", app: "Sidekick.app"), new Source(name: "Yandex", folder: "Yandex/YandexBrowser", service: "", account: "", app: "Yandex.app", importsPasswords: false), new Source(name: "ChatGPT Atlas", folder: "com.openai.atlas/browser-data/host", service: "", account: "", app: "ChatGPT Atlas.app", importsPasswords: false), new Source(name: "Ardia", folder: "com.ardia.browser/Chromium", service: "Ardia Safe Storage", account: "Ardia", app: "Ardia.app"), new Source(name: "Yab", folder: "Yab/Chromium", service: "", account: "", app: "Yab.app", importsPasswords: false) };

    public static List<Source> installed()
    {
        return known.filter((__swiftArg7_0) => (!__swiftArg7_0.profiles.isEmpty));
    }

    private static Dictionary<string, Uri> selectedRoots = new Dictionary<string, Uri> {  };

    public static Uri? chosenRoot(string @for)
    {
        selectionLock.@lock();
        try
        {
            return selectedRoots[@for];
        }
        finally
        {
            selectionLock.unlock();
        }
    }

    public static void useForSession(Uri folder, Source @for)
    {
        if (!((!Store.testing)))
        {
            return;
        }
        selectionLock.@lock();
        try
        {
            selectedRoots[@for.name] = folder.resolvingSymlinksInPath();
        }
        finally
        {
            selectionLock.unlock();
        }
    }

    public record struct Unavailable(Source source, Error? error, bool partial = false)
    {
        public Source source { get; init; } = source;
        public Error? error { get; init; } = error;
    }

    public record struct Found(List<Login> logins, List<string> never, long skipped = 0, long undecrypted = 0);

    public static List<Bookmark> bookmarks(Source @in, string? profile = null)
    {
        return bookmarkRead(@in: @in, profile: profile).nodes;
    }

    public record struct Place(Uri url, string title, long count, DateTimeOffset last)
    {
        public Uri url { get; init; } = url;
        public string title { get; init; } = title;
        public long count { get; init; } = count;
        public DateTimeOffset last { get; init; } = last;
    }

    public static long keyAsks = 0;

    public static string? safeStoragePassphrase(Source source)
    {
        return safeStorage(source);
    }

    public static List<byte> stretchedKey(string passphrase)
    {
        return stretch(passphrase);
    }

    private record struct Row(string origin, string user, Data blob, bool never, DateTimeOffset? used)
    {
        public string origin { get; init; } = origin;
        public string user { get; init; } = user;
        public Data blob { get; init; } = blob;
        public bool never { get; init; } = never;
        public DateTimeOffset? used { get; init; } = used;
    }
}

internal static class Mozilla
{
    public record struct Source(string name, List<string> folders)
    {
        public string name { get; init; } = name;
        public List<string> folders { get; init; } = folders;
        public string id
        {
            get
            {
                return name;
            }
        }

        public bool keepsSpaces
        {
            get
            {
                return (name == "Zen");
            }
        }

        public List<Uri> files(string? only)
        {
            if (!((only is { } __swiftOptional14)))
            {
                return files;
            }
            return files.filter((__swiftArg15_0) => (__swiftArg15_0.deletingLastPathComponent().lastPathComponent == __swiftOptional14));
        }
    }

    public static readonly List<Source> known = new List<Source> { new Source(name: "Firefox", folders: new[] { "Firefox/Profiles", "Firefox" }), new Source(name: "Zen", folders: new[] { "zen/Profiles", "Zen/Profiles", "zen", "Zen" }), new Source(name: "Floorp", folders: new[] { "Floorp/Profiles", "Floorp" }), new Source(name: "LibreWolf", folders: new[] { "librewolf/Profiles", "LibreWolf/Profiles", "librewolf", "LibreWolf" }), new Source(name: "Waterfox", folders: new[] { "Waterfox/Profiles", "Waterfox" }), new Source(name: "Mullvad Browser", folders: new[] { "MullvadBrowser/Profiles", "MullvadBrowser" }) };

    public static List<Source> installed()
    {
        return known.filter((__swiftArg16_0) => (!__swiftArg16_0.files.isEmpty));
    }

    public static List<Bookmark> bookmarks(Source @in, string? profile = null)
    {
        return bookmarkRead(@in: @in, profile: profile).nodes;
    }

    private record struct Raw(long id, long type, long parent, string title, string? url, string guid)
    {
        public long id { get; init; } = id;
        public long type { get; init; } = type;
        public long parent { get; init; } = parent;
        public string title { get; init; } = title;
        public string? url { get; init; } = url;
        public string guid { get; init; } = guid;
    }

    private static long integer(List<byte> body)
    {
        return body.reduce(0, (__swiftArg21_0, __swiftArg21_1) => (((__swiftArg21_0 << 8)) | checked((long)(__swiftArg21_1))));
    }
}

internal sealed class Snapshot
{
    public readonly Uri @file;

    private readonly Uri folder;
}
