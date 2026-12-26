using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName(Swipe.CloseKey)] public bool SwipeBackCloses { get; set; } = true;
    [JsonPropertyName(Swipe.TapsKey)] public bool SwipeTaps { get; set; } = true;
    [JsonPropertyName(Swipe.HistoryKey)] public bool HoldsSwipeHistory { get; set; } = true;
}

public sealed partial class Tab
{
    // OpenedFrom is cleared when leaving a run of related tabs. The swipe
    // origin lasts for the life of this tab, including moving it to a new row.
    [JsonIgnore] public Guid? LinkOpener { get; set; }
}

public sealed partial class TabSwitcher
{
    internal Guid? LastViewedForSwipe(IEnumerable<Tab> eligible)
    {
        var candidates = eligible.Select(tab => tab.Id).ToHashSet();
        return recent.Where(candidates.Contains).Select(id => (Guid?)id).FirstOrDefault();
    }
}

public static class Swipe
{
    public const string CloseKey = "tabs.swipeBackCloses";
    public const string TapsKey = "swipe.taps";
    public const string HistoryKey = "swipe.history";
    public const int HoldMilliseconds = 450;
    public const int HistoryLimit = 8;

    public static bool CanClose(Preferences prefs, Tab tab, bool auxiliaryPage) =>
        prefs.SwipeBackCloses && tab.LinkOpener.HasValue && !tab.IsPin && !auxiliaryPage;

    public static SwipeAction Destination(bool back, bool canGoBack, bool canGoForward, bool closesTab) =>
        back ? (canGoBack ? SwipeAction.Back : closesTab ? SwipeAction.CloseTab : SwipeAction.None)
             : (canGoForward ? SwipeAction.Forward : SwipeAction.None);
}

public enum SwipeAction { None, Back, Forward, CloseTab }

/// <summary>Tracks a single contact gesture using cumulative WPF device-independent coordinates.</summary>
public sealed class SwipePull(long started)
{
    private const double ShowDistance = 6;
    private const double ArmDistance = 70;
    private const double TakeBackDistance = 20;
    private const double FlickDistance = 30;
    private const int FlickMilliseconds = 250;
    private const double StepDistance = 22;
    private double peak;
    private double lastX, lastY;
    private double across, down;
    private double climb;

    public bool? Back { get; private set; }
    public bool Rejected { get; private set; }
    public bool Armed { get; private set; }
    public double Travel { get; private set; }
    public int HistoryCount { get; private set; }
    public int Picked { get; private set; }

    public void Move(double x, double y, double scale)
    {
        if (Rejected) return;
        if (Math.Abs(scale - 1) > 0.04)
        {
            Reject();
            return;
        }

        var dx = x - lastX;
        var dy = y - lastY;
        lastX = x;
        lastY = y;
        if (HistoryCount >= 2)
        {
            // Entries are kept in chronological order. Pushing down brings
            // the row above the current selection into place.
            climb -= dy;
            var steps = (int)(climb / StepDistance);
            var next = Math.Clamp(Picked + steps, 0, HistoryCount - 1);
            climb = next == Picked && steps != 0 ? 0 : climb - steps * StepDistance;
            Picked = next;
            return;
        }

        across += Math.Abs(dx);
        down += Math.Abs(dy);
        if (across + down < ShowDistance) return;
        if (across <= down * 1.3)
        {
            Reject();
            return;
        }

        Back ??= x > 0;
        Travel = Math.Max(0, Back == true ? x : -x);
        peak = Math.Max(peak, Travel);
        Armed = Travel >= ArmDistance && NearPeak;
    }

    public bool OpenHistory(int count)
    {
        if (Rejected || !Armed || HistoryCount != 0 || count < 2) return false;
        HistoryCount = Math.Min(count, Swipe.HistoryLimit);
        Picked = Back == true ? HistoryCount - 1 : 0;
        return true;
    }

    public bool Commits(long now) => !Rejected && Back.HasValue &&
        (Armed || Travel >= FlickDistance && NearPeak && now - started <= FlickMilliseconds);

    public void Reject()
    {
        Rejected = true;
        Armed = false;
    }

    private bool NearPeak => Travel > peak - TakeBackDistance;
}
