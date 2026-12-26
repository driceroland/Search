namespace Search.Core;

public enum PagePowerSource
{
    Unknown,
    Battery,
    PluggedIn,
}

public readonly record struct PageFrameRateStatus(int? DisplayRefreshHz, PagePowerSource PowerSource, bool? PowerSaving);

public static class FrameRate
{
    public const string Title = "Page refresh rate";

    public static string Describe(PageFrameRateStatus status)
    {
        var display = status.DisplayRefreshHz is > 1
            ? $"Windows reports {status.DisplayRefreshHz} Hz for this display."
            : "The display refresh rate is unavailable.";
        var power = status.PowerSource switch
        {
            PagePowerSource.Battery => " On battery.",
            PagePowerSource.PluggedIn => " Plugged in.",
            _ => "",
        };
        var saving = status.PowerSaving == true ? " Power saving is on." : "";
        return "WebView2 and Windows manage page refresh. " + display + power + saving;
    }
}
