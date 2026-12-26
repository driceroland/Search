using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PageFindTests
{
    private static PageFind.Result Read(string json)
    {
        using var document = JsonDocument.Parse(json);
        return PageFind.Read(document.RootElement);
    }

    [Fact]
    public void ANewSearchRetiresTheOldAnswerAndAccumulatesOnlyItsOwnMoves()
    {
        var queue = new PageFind.Requests();
        Assert.Null(queue.Take());
        Assert.True(queue.Set(new("a")));
        var pending = queue.Take()!;
        queue.Move(false);
        queue.Move(false);
        queue.Set(new("ab"));
        queue.Set(new("abc", WholeWords: true));
        queue.Move(true);
        queue.Move(false);
        queue.Move(true);
        var latest = queue.Take()!;
        Assert.True(latest.Generation > pending.Generation);
        Assert.Equal("abc", latest.Search.Query);
        Assert.True(latest.Search.WholeWords);
        Assert.Equal(-1, latest.Steps);
        Assert.False(queue.Pending);
        Assert.False(queue.Set(latest.Search));
        queue.Move(false);
        queue.Move(true);
        Assert.Null(queue.Take());
        queue.Move(false);
        var next = queue.Take()!;
        Assert.Equal(latest.Generation, next.Generation);
        Assert.Equal(1, next.Steps);
        Assert.True(queue.Set(latest.Search with { MatchCase = true }));
        Assert.True(queue.Generation > next.Generation);
        Assert.Equal(0, queue.Take()!.Steps);
    }

    [Fact]
    public void ReopeningFindInTheSameDocumentAdvancesPastTheClear()
    {
        var first = new PageFind.Requests();
        first.Set(new("orchid"));
        var result = first.Take()!;
        first.Set(new(""));
        var clear = first.Take()!;
        var second = new PageFind.Requests();
        second.Set(result.Search);
        Assert.True(second.Generation > clear.Generation && clear.Generation > result.Generation);
    }

    [Theory]
    [InlineData(0, 0, false, "No matches")]
    [InlineData(17, 3, false, "3 of 17")]
    [InlineData(1000, 1, true, "1 of 1000+")]
    [InlineData(1125, 1001, false, "1001 of 1125")]
    public void CountsAreOneBasedAndIncludeTheWalkLimit(int count, int index, bool more, string expected)
    {
        var result = Read(JsonSerializer.Serialize(new { status = "ok", count, index, more }));
        Assert.Equal(expected, result.Status("orchid", false));
        Assert.Equal(count == 0, result.Missed(false));
        Assert.Equal(index == 0 ? (int?)null : index, result.Index);
        Assert.Null(result.Status("\n\t ", false));
    }

    [Theory]
    [InlineData("cut")]
    [InlineData("pdf")]
    public void UnsupportedWholeWordRequestsNeverReportAFalseMiss(string status)
    {
        var result = Read(JsonSerializer.Serialize(new { status }));
        Assert.True(result.NativeFallback);
        Assert.Equal("Whole words unavailable", result.Status("a", true));
        Assert.False(result.Missed(true));
        Assert.Equal("No matches", result.Status("a", false));
        Assert.True(result.Missed(false));
        Assert.Equal("Match found", (result with { Found = true }).Status("a", false));
    }

    [Theory]
    [InlineData("null")]
    [InlineData("{}")]
    [InlineData("""{"status":"ok","count":1}""")]
    [InlineData("""{"status":"ok","count":1,"index":2}""")]
    [InlineData("""{"status":"ok","count":-1,"index":0}""")]
    [InlineData("""{"status":"ok","count":"seven","index":1}""")]
    public void DamagedCountsAreUnavailableRatherThanMisses(string raw)
    {
        var result = Read(raw);
        Assert.Equal("Search unavailable", result.Status("orchid", false));
        Assert.False(result.Missed(false));
        Assert.Null(Read("""{"status":"stale"}""").Status("orchid", false));
    }

    [Fact]
    public void IndicatorRequiresFiniteCoordinatesAndPositiveDimensions()
    {
        const string query = """
            {"status":"ok","count":1,"index":1,"indicator":{
            "x":17,"y":22,"width":46,"height":14,"offsetX":2,"offsetY":6,"scale":1.5,"gliding":1}}
            """;
        Assert.Equal(new PageFind.Indicator(17, 22, 46, 14, 2, 6, 1.5, true), Read(query).Mark);
        foreach (var invalid in new[] { query.Replace("1.5", "0"), query.Replace("46", "-3"),
            query.Replace("17", "1e1000"), query.Replace("offsetX", "missing") })
        {
            var result = Read(invalid);
            Assert.Null(result.Mark);
            Assert.True(result.Found);
        }
    }

    [Fact]
    public void CenteringIsOptIn() => Assert.False(new Preferences().FindCenters);
}
