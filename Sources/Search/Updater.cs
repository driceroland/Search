using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("update.install")] public bool InstallsUpdates { get; set; } = true;
    [JsonPropertyName("update.notice")] public bool ShowsUpdateReady { get; set; } = true;

    [JsonPropertyName("update.notice.hidden"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? HiddenUpdateVersion { get; set; }
}

public enum UpdateStage { Idle, Unavailable, Checking, UpToDate, Available, Installing, Ready, Failed }

public sealed record UpdateState(UpdateStage Stage, string Message, DateTimeOffset? LastChecked = null,
    string? Version = null, bool CanInstall = false)
{
    public bool IsBusy => Stage is UpdateStage.Checking or UpdateStage.Installing;

    public bool ShowsNotice(Preferences prefs, bool dismissedForSession = false) =>
        prefs.ShowsUpdateReady && (Stage == UpdateStage.Ready || Stage == UpdateStage.Available && CanInstall) &&
        (Version is { } version ? version != prefs.HiddenUpdateVersion : !dismissedForSession);
}
