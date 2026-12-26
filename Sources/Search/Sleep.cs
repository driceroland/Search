using System.Text.Json.Serialization;

namespace Search.Core;

public enum SleepPace { Later = 120, Normal = 30, Sooner = 10 }
public enum MemoryPressure { Normal, Warning, Critical }

public sealed partial class Preferences
{
    public bool SleepsSelfSaving { get; set; }
    public bool KeepsSitesAwake { get; set; } = true;
    public HashSet<string> AwakeSites { get; set; } = [];
    public bool SavePower { get; set; } = true;
    public bool ShowsTabMemory { get; set; }
    public bool RingsKeptAwakeTabs { get; set; }

    public bool KeepsAwake(Tab tab) => KeepsSitesAwake && tab.AwakeHost is { } host &&
        (tab.Private ? tab.PrivateAwakeSites : AwakeSites).Contains(host);

    public void KeepAwake(Tab tab, bool keep)
    {
        if (tab.AwakeHost is not { } host) return;
        var sites = tab.Private ? tab.PrivateAwakeSites : AwakeSites;
        if (keep) sites.Add(host); else sites.Remove(host);
        tab.Awake = false; // Legacy Windows per-tab choice, now stored by exact host.
    }

    public bool AllowsTypedSleep(Tab tab) => SleepsSelfSaving && !tab.Private && Sleep.SavesByItself(tab.Url);
}

public sealed partial class Tab
{
    [JsonIgnore] public bool Suspended { get; set; }
    [JsonIgnore] public HashSet<string> PrivateAwakeSites { get; } = [];
    [JsonIgnore] public string? AwakeHost => Uri.TryCreate(Url, UriKind.Absolute, out var address) &&
        address.Scheme is "http" or "https" && address.Host.Length != 0 ? address.IdnHost.ToLowerInvariant() : null;
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTimeOffset? LeftScreen { get; set; }
    [JsonIgnore] public DateTimeOffset LastLook => LeftScreen is { } left && left > LastUsed ? left : LastUsed;
}

public static class Sleep
{
    public static TimeSpan Wait(Preferences prefs, bool energySaver, MemoryPressure pressure = MemoryPressure.Normal)
    {
        if (pressure == MemoryPressure.Critical) return TimeSpan.Zero;
        if (pressure == MemoryPressure.Warning) return TimeSpan.FromMinutes(5);
        // Keep custom minute values saved by earlier Windows builds.
        var minutes = Math.Clamp(prefs.SleepAfterMinutes, 1, 1440);
        return TimeSpan.FromMinutes(prefs.SavePower && energySaver ? Math.Min(minutes, (int)SleepPace.Sooner) : minutes);
    }

    public static bool SavesByItself(string address)
    {
        if (!Uri.TryCreate(address, UriKind.Absolute, out var uri) || uri.Scheme != "https" ||
            uri.IdnHost != "docs.google.com") return false;
        var parts = uri.AbsolutePath.Split('/', StringSplitOptions.RemoveEmptyEntries);
        var index = 0;
        while (index + 1 < parts.Length && parts[index] is "a" or "u") index += 2;
        return index < parts.Length && parts[index] is "document" or "spreadsheets" or "presentation";
    }

    // Playing audio, open dialogs, calls and downloads are also checked in the
    // live view. A parked pin keeps its notification page even when put down by hand.
    public static string? Reason(Tab tab, Preferences prefs, bool onScreen, bool currentSpace, bool manual,
        bool mayNotify = false)
    {
        if (onScreen) return "on screen";
        if (tab.IsPin && currentSpace && !manual) return "pinned";
        if (tab.IsPin && !tab.Private && prefs.SiteNotifications && mayNotify)
            return "pinned, and its site may send notifications";
        if (tab.Url == Address.Blank || Address.IsInternal(tab.Url)) return "blank";
        if (prefs.KeepsAwake(tab)) return "kept awake for this site";
        if (tab.PlayingAudio) return "playing sound";
        return null;
    }
}
