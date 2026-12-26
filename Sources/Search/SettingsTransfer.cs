using System.Text.Encodings.Web;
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
        // These are standalone UTF-8 files. Escaping every non-ASCII rule as \uXXXX would
        // make some valid Search exports exceed the one-megabyte limit on Windows.
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        WriteIndented = true
    };

    public SettingsTransfer() : this(FileFormat, VersionNumber) { }

    // Absent header fields in input have to stay absent, even though a newly created
    // transfer is a valid v1 file without the caller having to set format and version.
    [JsonConstructor]
    public SettingsTransfer(string? format, int version) => (Format, Version) = (format, version);

    // Search writes keys in alphabetical order.
    public bool? BlocksAdsAndTrackers { get; init; }
    public bool? CompactTabStrip { get; init; }
    public string? CustomFilters { get; init; }
    public string[]? FilterSubscriptions { get; init; }
    public string? Format { get; init; }
    public bool? GroupsCommandLinks { get; init; }
    public string? Look { get; init; }
    public bool? NavigationOnLeft { get; init; }
    public bool? NewTabAfterCurrent { get; init; }
    public string? NewTabPosition { get; init; }
    public bool? RemovesClickIDs { get; init; }
    public bool? RoomyTabs { get; init; }
    public bool? SendsPrivacySignal { get; init; }
    public bool? ShowsBookmarksBar { get; init; }
    public bool? ShowsGroupColourBelowTabs { get; init; }
    public bool? Sidebar { get; init; }
    public bool? SidebarHides { get; init; }
    public string? SidebarPosition { get; init; }
    public bool? SleepsTabs { get; init; }
    public bool? UsesCustomFilters { get; init; }
    public int Version { get; init; }

    public static SettingsTransfer Capture(Preferences preferences) => new()
    {
        Format = FileFormat,
        Version = VersionNumber,
        Look = preferences.Look.ToString().ToLowerInvariant(),
        Sidebar = preferences.Layout == TabLayout.Sidebar,
        SidebarPosition = preferences.SidebarOnRight ? "right" : "left",
        SidebarHides = preferences.HideSidebarUntilHover,
        RoomyTabs = preferences.RoomyTabs,
        ShowsGroupColourBelowTabs = preferences.ShowGroupColourBelowTabs,
        CompactTabStrip = preferences.CompactTabStrip,
        NavigationOnLeft = preferences.NavigationOnLeft,
        ShowsBookmarksBar = preferences.ShowBookmarksBar,
        NewTabPosition = preferences.NewTabPosition switch
        {
            NewTabPlacement.End => "end",
            NewTabPlacement.Top => "top",
            _ => "next"
        },
        NewTabAfterCurrent = preferences.NewTabAfterCurrent,
        GroupsCommandLinks = preferences.GroupControlLinks,
        SleepsTabs = preferences.SleepTabs,
        BlocksAdsAndTrackers = preferences.Shield,
        RemovesClickIDs = preferences.StripTracking,
        SendsPrivacySignal = preferences.GlobalPrivacyControl,
        UsesCustomFilters = preferences.UsesCustomFilters,
        CustomFilters = preferences.CustomFilters,
        FilterSubscriptions = global::Search.Core.CustomFilters.NewSubscriptions(preferences.FilterSubscriptions, []).ToArray()
    };

    public string[] NewSubscriptions(Preferences preferences) =>
        global::Search.Core.CustomFilters.NewSubscriptions(FilterSubscriptions ?? [], preferences.FilterSubscriptions).ToArray();

    public static SettingsTransfer ReadFile(string path)
    {
        if (!string.Equals(Path.GetExtension(path), ".json", StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("Choose a regular Search settings JSON file.");
        return Read(ImportFile.Read(path, Limit));
    }

    public void WriteFile(string path)
    {
        var data = Encode();
        var temp = Path.Combine(Path.GetDirectoryName(Path.GetFullPath(path))!, $".search-settings-{Guid.NewGuid():N}.tmp");
        try
        {
            using (var file = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None)) file.Write(data);
            File.Move(temp, path, overwrite: true);
        }
        finally
        {
            try { File.Delete(temp); }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException) { }
        }
    }

    public static SettingsTransfer Read(ReadOnlySpan<byte> bytes)
    {
        if (bytes.Length > Limit) throw new InvalidDataException("This settings file is larger than 1 MiB.");
        if (bytes.StartsWith(System.Text.Encoding.UTF8.Preamble))
            bytes = bytes[System.Text.Encoding.UTF8.Preamble.Length..];
        var settings = JsonSerializer.Deserialize<SettingsTransfer>(bytes, Options);
        if (settings?.Format != FileFormat) throw new InvalidDataException("This file is not a Search settings export.");
        if (settings.Version != VersionNumber) throw new InvalidDataException("This settings file needs a supported Search version.");
        if (settings.FilterSubscriptions?.Any(address => address == null) == true)
            throw new InvalidDataException("Each filter subscription must be a URL string.");
        return settings;
    }

    public byte[] Encode()
    {
        if (CustomFilters?.Length > Limit) throw new InvalidDataException("This settings file is larger than 1 MiB.");
        var data = JsonSerializer.SerializeToUtf8Bytes(this, Options);
        if (data.Length > Limit) throw new InvalidDataException("This settings file is larger than 1 MiB.");
        return data;
    }

    public IReadOnlyList<string> ProtectionsTurnedOff(Preferences preferences)
    {
        var disabled = new List<string>();
        if (preferences.Shield && BlocksAdsAndTrackers == false) disabled.Add("Block ads and trackers");
        if (preferences.StripTracking && RemovesClickIDs == false) disabled.Add("Remove tracking parameters");
        if (preferences.GlobalPrivacyControl && SendsPrivacySignal == false) disabled.Add("Send Global Privacy Control");
        if (preferences.UsesCustomFilters && UsesCustomFilters == false) disabled.Add("your custom filters");
        return disabled;
    }

    public void Apply(Preferences preferences, bool addSubscriptions = false)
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
        preferences.ShowGroupColourBelowTabs = ShowsGroupColourBelowTabs ?? preferences.ShowGroupColourBelowTabs;
        preferences.CompactTabStrip = CompactTabStrip ?? preferences.CompactTabStrip;
        preferences.NavigationOnLeft = NavigationOnLeft ?? preferences.NavigationOnLeft;
        preferences.GroupControlLinks = GroupsCommandLinks ?? preferences.GroupControlLinks;
        preferences.NewTabAfterCurrent = NewTabAfterCurrent ?? preferences.NewTabAfterCurrent;
        preferences.NewTabPosition = NewTabPosition switch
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
        if (addSubscriptions) preferences.FilterSubscriptions.AddRange(NewSubscriptions(preferences));
        preferences.CustomFilters = CustomFilters ?? preferences.CustomFilters;
        preferences.UsesCustomFilters = UsesCustomFilters ?? preferences.UsesCustomFilters;
    }
}
