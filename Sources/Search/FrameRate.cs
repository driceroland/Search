namespace Search.Core;

public enum FastPages { Never, OnPower, Always }

public enum PagePowerSource
{
    Unknown,
    Battery,
    PluggedIn,
}

public readonly record struct PageFrameRateStatus(int? DisplayRefreshHz, PagePowerSource PowerSource, bool? PowerSaving);

public static class FrameRate
{
    public const string Title = "Pages at 120 Hz";

    // Capture only whole frames. A slower or unknown monitor should never
    // lose frames just because the user has left high refresh off.
    public static int Divider(FastPages mode, PageFrameRateStatus status)
    {
        if (mode == FastPages.Always || mode == FastPages.OnPower && status.PowerSource == PagePowerSource.PluggedIn)
            return 1;
        return status.DisplayRefreshHz is >= 119 and <= 1000 ? (status.DisplayRefreshHz.Value + 1) / 60 : 1;
    }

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
