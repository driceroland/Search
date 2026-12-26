namespace Search.Core;

public enum HistorySpan { LastHour, Today, TodayAndYesterday, LastDay, LastWeek, LastMonth, All, Custom }

public static partial class History
{
    public static string Title(HistorySpan span) => span switch
    {
        HistorySpan.LastHour => "The last hour",
        HistorySpan.Today => "Today",
        HistorySpan.TodayAndYesterday => "Today and yesterday",
        HistorySpan.LastDay => "Last 24 hours",
        HistorySpan.LastWeek => "Last 7 days",
        HistorySpan.LastMonth => "Last 30 days",
        HistorySpan.All => "All history",
        HistorySpan.Custom => "Custom…",
        _ => throw new ArgumentOutOfRangeException(nameof(span))
    };

    // Calendar days retain local wall time across DST transitions. Last 24 hours
    // and Last hour are durations, measured from the instant of confirmation.
    public static DateTimeOffset? Cutoff(HistorySpan span, DateTimeOffset now,
        TimeZoneInfo? zone = null, DateTimeOffset? custom = null)
    {
        zone ??= TimeZoneInfo.Local;
        var local = TimeZoneInfo.ConvertTime(now, zone).DateTime;
        DateTimeOffset FromLocal(DateTime start)
        {
            while (zone.IsInvalidTime(start)) start = start.AddMinutes(1);
            return new DateTimeOffset(start, zone.GetUtcOffset(start));
        }
        return span switch
        {
            HistorySpan.LastHour => now.AddHours(-1),
            HistorySpan.Today => FromLocal(local.Date),
            HistorySpan.TodayAndYesterday => FromLocal(local.Date.AddDays(-1)),
            HistorySpan.LastDay => now.AddHours(-24),
            HistorySpan.LastWeek => FromLocal(local.AddDays(-7)),
            HistorySpan.LastMonth => FromLocal(local.AddDays(-30)),
            HistorySpan.All => null,
            HistorySpan.Custom => custom <= now ? custom : null,
            _ => throw new ArgumentOutOfRangeException(nameof(span))
        };
    }

    public static bool TryCustom(DateTime? date, string time, DateTimeOffset now, out DateTimeOffset cutoff)
    {
        cutoff = default;
        if (date == null || !TimeOnly.TryParse(time, out var clock)) return false;
        var chosen = DateOnly.FromDateTime(date.Value).ToDateTime(clock, DateTimeKind.Unspecified);
        if (TimeZoneInfo.Local.IsInvalidTime(chosen)) return false;
        cutoff = new DateTimeOffset(chosen, TimeZoneInfo.Local.GetUtcOffset(chosen));
        return cutoff <= now;
    }
}

public sealed class HistoryPick
{
    private readonly HashSet<string> picked = new(StringComparer.Ordinal);
    public IReadOnlySet<string> Picked => picked;
    public string? Anchor { get; private set; }
    public bool Picking { get; private set; }

    public void Begin() => Picking = true;

    public void RememberAnchor(string key) => Anchor = key;

    public void RetainVisible(string[] order)
    {
        if (Anchor != null && !order.Contains(Anchor, StringComparer.Ordinal)) Anchor = null;
        if (picked.Count == 0) return;
        picked.IntersectWith(order);
        if (picked.Count == 0) Cancel();
    }

    public void Cancel()
    {
        Picking = false;
        picked.Clear();
        Anchor = null;
    }

    public void SelectAll(string[] order)
    {
        picked.Clear();
        picked.UnionWith(order);
        Picking = true;
        Anchor = order.FirstOrDefault();
    }

    public void Click(string[] order, string key, bool control, bool shift)
    {
        var end = Array.IndexOf(order, key);
        if (end < 0) return;
        if (shift)
        {
            Picking = true;
            var anchor = Anchor ?? order.FirstOrDefault(picked.Contains) ?? key;
            var start = Array.IndexOf(order, anchor);
            if (start < 0) start = end;
            if (!control) picked.Clear();
            for (var index = Math.Min(start, end); index <= Math.Max(start, end); index++) picked.Add(order[index]);
            Anchor ??= order[Math.Min(start, end)];
        }
        else if (control)
        {
            Picking = true;
            if (!picked.Add(key)) picked.Remove(key);
            Anchor = key;
        }
        else if (Picking)
        {
            picked.Clear();
            picked.Add(key);
            Anchor = key;
        }
    }
}
