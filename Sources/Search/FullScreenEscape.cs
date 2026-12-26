namespace Search.Core;

public sealed partial class Preferences
{
    private bool inWindow;
    private bool keepsWindow;

    public bool EscapeTwice { get; set; }
    public bool CardsInFullScreen { get; set; }
    public bool LightsInFullScreen { get; set; }

    public bool FullScreenInWindow
    {
        get => inWindow;
        set
        {
            inWindow = value;
            if (value) keepsWindow = false;
        }
    }

    public bool KeepsWindow
    {
        get => keepsWindow;
        set
        {
            keepsWindow = value;
            if (value) inWindow = false;
        }
    }

    public bool DrawPageCard(bool top, bool hidden, bool fullScreen) =>
        PageCard && !top && !hidden && (!fullScreen || CardsInFullScreen);
}

/// One instance per window. A page and its surrounding browser window have
/// separate Escape sequences even when both fill the same monitor.
public sealed class FullScreenEscape
{
    public const int WithinMilliseconds = 2000;
    public const string Reminder = "Press Esc again to exit full screen";

    private object? armed;
    private long started;
    private bool keepRelease;

    public bool Waiting(object target, long now) => ReferenceEquals(armed, target) &&
        now >= started && now - started < WithinMilliseconds;

    public bool ShouldLeave(object target, long now, bool twice, bool repeat = false)
    {
        if (repeat) return false;
        keepRelease = true;
        if (!twice || Waiting(target, now))
        {
            Reset();
            return true;
        }
        armed = target;
        started = now;
        return false;
    }

    public bool ConsumeKeyUp()
    {
        var consumed = keepRelease;
        keepRelease = false;
        return consumed;
    }

    // A press that took the window down may still have its key-up to come.
    public void Reset() => armed = null;
}
