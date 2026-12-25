using System.Text.Json;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed class SettingsTransfer
{
    private const string FileFormat = "search-settings";
    private const int VersionNumber = 1;
    public const int Limit = 1024 * 1024;
    private static readonly JsonSerializerOptions Options = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
        WriteIndented = true
    };

    public string? Format { get; init; }
    public int Version { get; init; }
    public string? Look { get; init; }
    public bool? Sidebar { get; init; }
    public string? SidebarPosition { get; init; }
    public bool? SidebarHides { get; init; }
    public bool? RoomyTabs { get; init; }
    public bool? ShowsBookmarksBar { get; init; }
    public string? NewTabPosition { get; init; }
    public bool? NewTabAfterCurrent { get; init; }
    public bool? SleepsTabs { get; init; }
    public bool? BlocksAdsAndTrackers { get; init; }
    public bool? RemovesClickIDs { get; init; }
    public bool? SendsPrivacySignal { get; init; }

    public static SettingsTransfer Capture(Preferences preferences) => new()
    {
        Format = FileFormat,
        Version = VersionNumber,
        Look = preferences.Look.ToString().ToLowerInvariant(),
        Sidebar = preferences.Layout == TabLayout.Sidebar,
        SidebarPosition = preferences.SidebarOnRight ? "right" : "left",
        SidebarHides = preferences.HideSidebarUntilHover,
        RoomyTabs = preferences.RoomyTabs,
        ShowsBookmarksBar = preferences.ShowBookmarksBar,
        NewTabPosition = preferences.NewTabPosition switch
        {
            NewTabPlacement.End => "end",
            NewTabPlacement.Top => "top",
            _ => "next"
        },
        NewTabAfterCurrent = preferences.NewTabPosition == NewTabPlacement.BesideCurrent,
        SleepsTabs = preferences.SleepTabs,
        BlocksAdsAndTrackers = preferences.Shield,
        RemovesClickIDs = preferences.StripTracking,
        SendsPrivacySignal = preferences.GlobalPrivacyControl
    };

    public static SettingsTransfer Read(ReadOnlySpan<byte> bytes)
    {
        if (bytes.Length > Limit) throw new InvalidDataException("This settings file is larger than 1 MiB.");
        if (bytes.StartsWith(System.Text.Encoding.UTF8.Preamble))
            bytes = bytes[System.Text.Encoding.UTF8.Preamble.Length..];
        var settings = JsonSerializer.Deserialize<SettingsTransfer>(bytes, Options);
        if (settings?.Format != FileFormat) throw new InvalidDataException("This file is not a Search settings export.");
        if (settings.Version != VersionNumber) throw new InvalidDataException("This settings file needs a supported Search version.");
        return settings;
    }

    public byte[] Encode() => JsonSerializer.SerializeToUtf8Bytes(this, Options);

    public IReadOnlyList<string> ProtectionsTurnedOff(Preferences preferences)
    {
        var disabled = new List<string>();
        if (preferences.Shield && BlocksAdsAndTrackers == false) disabled.Add("Block ads and trackers");
        if (preferences.StripTracking && RemovesClickIDs == false) disabled.Add("Remove tracking parameters");
        if (preferences.GlobalPrivacyControl && SendsPrivacySignal == false) disabled.Add("Send Global Privacy Control");
        return disabled;
    }

    public void Apply(Preferences preferences)
    {
        preferences.Look = Look switch
        {
            "system" => global::Search.Core.Look.System,
            "light" => global::Search.Core.Look.Light,
            "dark" => global::Search.Core.Look.Dark,
            _ => preferences.Look
        };
        if (Sidebar is bool sidebar)
            preferences.Layout = sidebar ? TabLayout.Sidebar : TabLayout.AcrossTop;
        if (SidebarPosition is "left" or "right")
            preferences.SidebarOnRight = SidebarPosition == "right";
        if (SidebarHides is bool hidden)
            preferences.HideSidebarUntilHover = hidden;
        if (RoomyTabs is bool roomy)
            preferences.RoomyTabs = roomy;
        if (ShowsBookmarksBar is bool bookmarks)
            preferences.ShowBookmarksBar = bookmarks;
        preferences.NewTabPosition = NewTabAfterCurrent == true ? NewTabPlacement.BesideCurrent : NewTabPosition switch
        {
            "top" => NewTabPlacement.Top,
            "end" => NewTabPlacement.End,
            "next" => NewTabPlacement.BesideCurrent,
            _ => preferences.NewTabPosition
        };
        if (SleepsTabs is bool sleep)
            preferences.SleepTabs = sleep;
        if (BlocksAdsAndTrackers is bool shield)
            preferences.Shield = shield;
        if (RemovesClickIDs is bool cleanLinks)
            preferences.StripTracking = cleanLinks;
        if (SendsPrivacySignal is bool privacySignal)
            preferences.GlobalPrivacyControl = privacySignal;
    }
}
