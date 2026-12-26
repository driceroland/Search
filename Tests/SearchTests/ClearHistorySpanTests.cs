using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ClearHistorySpanTests
{
    private static readonly DateTimeOffset Now = new(2026, 11, 30, 15, 30, 0, TimeSpan.Zero);

    [Fact]
    public void TitlesAndCalendarCutoffsFollowTheRelease()
    {
        Assert.Equal(["The last hour", "Today", "Today and yesterday", "Last 24 hours", "Last 7 days",
            "Last 30 days", "All history", "Custom…"], Enum.GetValues<HistorySpan>().Select(History.Title));
        Assert.Equal(Now.AddHours(-1), History.Cutoff(HistorySpan.LastHour, Now, TimeZoneInfo.Utc));
        Assert.Equal(Now.AddHours(-24), History.Cutoff(HistorySpan.LastDay, Now, TimeZoneInfo.Utc));
        Assert.Equal(Now.AddHours(-15.5), History.Cutoff(HistorySpan.Today, Now, TimeZoneInfo.Utc));
        Assert.Equal(Now.AddHours(-39.5), History.Cutoff(HistorySpan.TodayAndYesterday, Now, TimeZoneInfo.Utc));
        Assert.Null(History.Cutoff(HistorySpan.All, Now));
        Assert.Equal(Now.AddMinutes(-42), History.Cutoff(HistorySpan.Custom, Now, custom: Now.AddMinutes(-42)));
        Assert.Null(History.Cutoff(HistorySpan.Custom, Now, custom: Now.AddMinutes(1)));
        Assert.Null(History.Cutoff(HistorySpan.Custom, Now));
        Assert.False(History.TryCustom(null, "12:00", Now, out _));
        Assert.False(History.TryCustom(Now.Date, "invalid", Now, out _));
        Assert.False(History.TryCustom(Now.Date.AddDays(2), "12:00", Now, out _));
        Assert.True(History.TryCustom(Now.Date.AddDays(-2), "12:00", Now, out _));
    }

    [Fact]
    public void DayWeekAndMonthAcrossDaylightSavingTime()
    {
        var zone = TimeZoneInfo.FindSystemTimeZoneById(OperatingSystem.IsWindows() ? "Pacific Standard Time" : "America/Los_Angeles");
        var now = new DateTimeOffset(2026, 3, 9, 15, 0, 0, TimeSpan.FromHours(-7));
        Assert.Equal(now.AddHours(-24), History.Cutoff(HistorySpan.LastDay, now, zone));
        Assert.Equal(now.AddDays(-7).AddHours(1), History.Cutoff(HistorySpan.LastWeek, now, zone));
        Assert.Equal(now.AddDays(-30).AddHours(1), History.Cutoff(HistorySpan.LastMonth, now, zone));
        Assert.Equal(new DateTimeOffset(2026, 3, 8, 0, 0, 0, TimeSpan.FromHours(-8)),
            History.Cutoff(HistorySpan.TodayAndYesterday, now, zone));
    }

    [Fact]
    public void RangeRemovalIsInclusiveAndPublishesOnlyWhenPagesChange()
    {
        var library = new Library();
        var cutoff = Now.AddHours(-1);
        library.ImportHistory([
            new Visit("Old", "https://kept.example/old", cutoff.AddSeconds(-1)),
            new Visit("First", "https://kept.example/first", cutoff),
            new Visit("Later", "https://other.example/later", Now)
        ]);
        var updates = 0;
        library.HistoryChanged += () => updates++;
        Assert.Equal(2, library.ForgetHistorySince(cutoff));
        Assert.Equal("Old", Assert.Single(History.Recent(library.History, [], false)).Title);
        Assert.Equal(0, library.ForgetHistorySince(cutoff));
        Assert.Equal(1, updates);
    }

    [Fact]
    public void LastHourTodayYesterdayAndEverythingRemoveProgressively()
    {
        var library = new Library();
        var dates = new[] { Now.AddMinutes(-30), Now.AddHours(-3), Now.AddDays(-1), Now.AddDays(-3) };
        library.ImportHistory(dates.Select((date, index) => new Visit("Page", $"https://range.example/{index}", date)));
        foreach (var span in new[] { HistorySpan.LastHour, HistorySpan.Today, HistorySpan.TodayAndYesterday, HistorySpan.All })
        {
            var cutoff = History.Cutoff(span, Now, TimeZoneInfo.Utc);
            Assert.Equal(1, library.ForgetHistorySince(cutoff));
            Assert.Equal(dates.Where(date => date < cutoff), library.History.Select(item => item.At));
        }
    }

    [Fact]
    public void PartialClearForgetsOnlyRecentDownloadAddresses()
    {
        var files = new List<Download>
        {
            new("old.zip", "https://old.example/file.zip", "old.zip", "Complete", Now.AddHours(-3)),
            new("new.zip", "https://new.example/file.zip", "new.zip", "Complete", Now.AddMinutes(-10))
        };
        Loot.ForgetAddresses(files, Now.AddHours(-1));
        Assert.Equal("https://old.example/file.zip", files[0].Url);
        Assert.Empty(files[1].Url);
        Loot.ForgetAddresses(files);
        Assert.All(files, file => Assert.Empty(file.Url));
    }
}
