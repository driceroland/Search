// Generated from Sources/Search/Updater.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class Updater : ObservableObject
{
    public static bool overridden
    {
        get
        {
            return (Store.testing && (ProcessInfo.processInfo.environment["SEARCH_FEED"] != null));
        }
    }

    public record struct Release(string version, long build, Uri archive, Uri dmg, string? sha256, string? dmgSha256, string? notes, string? minimumSystemVersion)
    {
        public string version { get; init; } = version;
        public long build { get; init; } = build;
        public Uri archive { get; init; } = archive;
        public Uri dmg { get; init; } = dmg;
        public string? sha256 { get; init; } = sha256;
        public string? notes { get; init; } = notes;
        public string? minimumSystemVersion { get; init; } = minimumSystemVersion;
    }

    public Stage stage = Stage.none;

    public bool checking = false;

    public DateTimeOffset? lastChecked;

    private string lastKey
    {
        get
        {
            return "update.checked";
        }
    }

    private Action<string>? say;

    private Timer? clock;

    public static readonly string failedBuildKey = "update.failedBuild";

    public static readonly string failedAtKey = "update.failedAt";

    public static readonly string failedShaKey = "update.failedSha";

    public static readonly string failedCountKey = "update.failedCount";

    public bool fetchingDisk = false;

    public static string diskVerdict = "";

    public void setStageForTest(Stage stage)
    {
        if (!(Store.testing))
        {
            return;
        }
        this.stage = stage;
    }

    public void relaunch()
    {
        relaunchRequested = true;
        NSApp.terminate(null);
    }

    private bool relaunchRequested = false;

    public void cancelRelaunch()
    {
        relaunchRequested = false;
    }

    public enum PostQuantum
    {
        valid,
        invalid,
        unsigned,
        noKey,
        unsupported,
    }
}

private static class Swap
{
    public static Uri target
    {
        get
        {
            return Bundle.main.bundleURL;
        }
    }

    public static Uri aside
    {
        get
        {
            return target.deletingLastPathComponent().appendingPathComponent((target.lastPathComponent + ".old"));
        }
    }

    public static void unzip(Uri zip, Uri into)
    {
        extract(zip, into: into);
    }
}
