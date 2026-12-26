using System.Collections.Concurrent;
using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class TidyTitlesTests
{
    private const string Long = "How to bake sourdough bread at home: a beginner's guide | The Kitchen Blog";
    private const string Rye = "Rye bread with seeds, a recipe for the weekend | The Kitchen Blog";
    private const string Kitchen = "https://kitchen.example/sourdough";

    [Fact]
    public void TheAnswerIsCleanedToOneShortLine()
    {
        Assert.Equal("Sourdough bread guide", TidyTitles.Clean("Short title: \"Sourdough bread guide.\"\nand more", Long));
        Assert.Equal("Inbox", TidyTitles.Clean("  “Inbox” ", Long));
        Assert.Equal("", TidyTitles.Clean("YouTube", "YouTube"));
        Assert.Equal("", TidyTitles.Clean("", Long));
        Assert.Equal("", TidyTitles.Clean("Twenty-six letters, near", "Twenty-six letters, nearly"));
        Assert.Equal("Twenty-six", TidyTitles.Clean("Twenty-six", "Twenty-six letters, nearly"));
        var cut = TidyTitles.Clean(string.Concat(Enumerable.Repeat("word ", 30)), new string('x', 400));
        Assert.EndsWith("…", cut);
        Assert.InRange(cut.Length, 1, TidyTitles.Longest + 1);
        var combined = string.Concat(Enumerable.Repeat("e\u0301", 60));
        Assert.Equal(string.Concat(Enumerable.Repeat("e\u0301", 48)) + "…", TidyTitles.Clean(combined, new string('x', 400)));
        Assert.Equal("Inbox", TidyTitles.Clean("\r\nShort title: Inbox。\u2028another line", Long));
    }

    [Fact]
    public void TheShortenerIsToldWhereAPageIsOnTheWebOnly()
    {
        Assert.Equal("kitchen.example/sourdough", TidyTitles.Place(new(Kitchen + "?q=secret#step-3")));
        Assert.Equal("", TidyTitles.Place(new("file:///C:/Users/someone/Documents/notes.html")));
        Assert.Equal("", TidyTitles.Place(new("about:blank")));
        Assert.Equal("", TidyTitles.Place(new("search", UriKind.Relative)));
        Assert.Equal("", TidyTitles.Place(null));
        Assert.Equal("kitchen.example", TidyTitles.Place(new("https://kitchen.example?q=secret")));
        Assert.Equal("kitchen.example/", TidyTitles.Place(new("https://kitchen.example/?q=secret")));
        Assert.Equal("kitchen.example/a b", TidyTitles.Place(new("https://user:secret@kitchen.example:8443/a%20b")));
        Assert.Equal("kitchen.example/" + new string('p', 79), TidyTitles.Place(new("https://kitchen.example/" + new string('p', 100))));
    }

    [Fact]
    public void ThePreferenceDefaultsOffAndRoundTripsUnderItsReleaseKey()
    {
        Assert.False(new Preferences().TidiesTitles);
        var restored = JsonSerializer.Deserialize<Preferences>("""{"tabs.tidy":true}""");
        Assert.True(Assert.IsType<Preferences>(restored).TidiesTitles);
        using var settings = JsonDocument.Parse(JsonSerializer.Serialize(restored));
        Assert.True(settings.RootElement.GetProperty("tabs.tidy").GetBoolean());
    }

    [Fact]
    public async Task TheQueuePassesOnlyHostAndPathToTheShortener()
    {
        var places = new ConcurrentQueue<string>();
        using var test = new Tidying((title, place, _) =>
        {
            places.Enqueue(place);
            return Task.FromResult<string?>(MadeUp(title));
        });
        var web = test.Tab();
        test.Restore(web, "https://user:password@kitchen.example:8443/search?q=secret#results", Long);
        await Until(() => web.Tidy is not null);
        var file = test.Tab();
        test.Restore(file, "file:///C:/Users/someone/Documents/notes.html", Rye);
        await Until(() => file.Tidy is not null);
        Assert.Equal(["kitchen.example/search", ""], places.ToArray());
    }

    [Fact]
    public async Task ShownForItsOwnTitleOnlyAndNeverOverAName()
    {
        using var test = new Tidying();
        var tab = test.Tab();
        test.Restore(tab, Kitchen, Long);
        Assert.Equal(Long, tab.Label);
        await Until(() => tab.Label == "Tidy How to bake");

        test.Restore(tab, "https://kitchen.example/rye", Rye);
        Assert.Equal(Rye, tab.Label);
        await Until(() => tab.Label == "Tidy Rye bread with");

        test.Restore(tab, Kitchen, Long);
        Assert.Equal("Tidy How to bake", tab.Label);
        tab.Name = "Bread";
        Assert.Equal("Bread", tab.Label);
        tab.Name = null;
        Assert.Equal("Tidy How to bake", tab.Label);

        test.Restore(tab, "https://example.com", "Example Domain");
        Assert.Equal("Example Domain", tab.Label);
        test.Restore(tab, Kitchen, Long);
        Assert.Equal("Tidy How to bake", tab.Label);
        test.Titles.Turned(false, [tab]);
        Assert.Equal(Long, tab.Label);
        Assert.Null(tab.Tidy);
    }

    [Fact]
    public async Task ACountInFrontIsTheSameTitle()
    {
        Assert.Equal("Inbox - Example Mail", TidyTitles.Plain("(3) Inbox - Example Mail"));
        Assert.Equal("Inbox", TidyTitles.Plain("[12] • Inbox"));
        Assert.Equal("Inbox", TidyTitles.Plain("(99+) Inbox"));
        Assert.Equal("Inbox", TidyTitles.Plain(" ● [٢,⁹] * Inbox"));
        Assert.Equal("(Draft) Inbox", TidyTitles.Plain("(Draft) Inbox"));
        Assert.Equal("(3)", TidyTitles.Plain("(3)"));

        using var test = new Tidying();
        var tab = test.Tab();
        test.Restore(tab, Kitchen, "(3) " + Long);
        await Until(() => tab.Tidy is not null);
        var worn = tab.Label;
        test.Restore(tab, Kitchen, "(4) " + Long);
        Assert.Equal(worn, tab.Label);
        test.Restore(tab, Kitchen, Long);
        Assert.Equal(worn, tab.Label);
        Assert.Single(test.Asked);
    }

    [Fact]
    public async Task APrivateTabsTitleIsNeverAsked()
    {
        using var test = new Tidying();
        var shy = test.Tab(isPrivate: true);
        test.Restore(shy, Kitchen, Long);
        Assert.Equal(Long, shy.Label);

        var open = test.Tab();
        test.Restore(open, Kitchen, Long);
        await Until(() => open.Label == "Tidy How to bake");
        Assert.Single(test.Asked);
        test.Titles.Saw(shy);
        Assert.Equal(Long, shy.Label);
        Assert.Null(shy.Tidy);
    }

    [Fact]
    public async Task ANameOrTurningOffWhileTheShortenerAnswers()
    {
        var answer = NewAnswer();
        using var test = new Tidying((_, _, _) => Volatile.Read(ref answer).Task);
        var tab = test.Tab();
        test.Restore(tab, Kitchen, Long);
        await Until(() => test.Asked.Count == 1);
        tab.Name = "Bread";
        answer.SetResult(MadeUp(Long));

        // A subsequent request starts only after the previous answer was handled.
        var next = NewAnswer();
        Volatile.Write(ref answer, next);
        var other = test.Tab();
        test.Restore(other, "https://kitchen.example/rye", Rye);
        await Until(() => test.Asked.Count == 2);
        Assert.Null(tab.Tidy);
        Assert.Equal("Bread", tab.Label);
        tab.Name = null;
        test.Titles.Saw(tab);
        Assert.Equal("Tidy How to bake", tab.Label);

        test.Titles.Turned(false, [tab, other]);
        next.SetResult(MadeUp(Rye));
        test.Titles.Turned(true, []);
        Assert.Null(other.Tidy);
        Assert.Equal(Rye, other.Label);
        Assert.Null(tab.Tidy);
    }

    [Fact]
    public async Task TabsThatDontShowTheirTitleAreNotAsked()
    {
        using var test = new Tidying();
        var named = test.Tab();
        named.Name = "Bread";
        test.Restore(named, Kitchen, Long);
        var popup = test.Tab();
        popup.TidyTitlePopup = true;
        test.Restore(popup, Kitchen, Long);
        var pin = test.Tab();
        pin.Url = Kitchen;
        pin.SetPin(true);
        pin.PinTitle = "Pinned bread";
        test.Restore(pin, Kitchen, Long);
        var settings = test.Tab();
        test.Restore(settings, Address.Settings, Long);
        var regular = test.Tab();
        test.Restore(regular, Kitchen, Long);
        await Until(() => regular.Tidy is not null);
        Assert.Equal("Bread", named.Label);
        Assert.Equal("kitchen.example", popup.Label);
        Assert.Equal("Pinned bread", pin.Label);
        Assert.Null(settings.Tidy);
        Assert.Single(test.Asked);
    }

    [Fact]
    public async Task OneTabIsAskedAboutOnceWhileItWaits()
    {
        var firstAnswer = NewAnswer();
        var secondAnswer = NewAnswer();
        using var test = new Tidying((title, _, _) => (title == Long ? firstAnswer : secondAnswer).Task);
        var first = test.Tab();
        test.Restore(first, Kitchen, Long);
        await Until(() => test.Asked.Count == 1);
        var second = test.Tab();
        test.Restore(second, "https://kitchen.example/rye", "(1) " + Rye);
        await Task.Delay(60);
        test.Restore(second, "https://kitchen.example/rye", "(2) " + Rye);
        await Task.Delay(60);
        firstAnswer.SetResult(MadeUp(Long));
        await Until(() => test.Asked.Count == 2);
        test.Restore(second, "https://kitchen.example/rye", "(3) " + Rye);
        secondAnswer.SetResult(MadeUp(Rye));
        await Until(() => second.Label == "Tidy Rye bread with");
        Assert.Equal(2, test.Asked.Count);
    }

    [Fact]
    public async Task CacheUsesTheHostAndTabsRestoredAsleepStayQuiet()
    {
        using var test = new Tidying();
        var tab = test.Tab();
        tab.Waiting = true;
        test.Restore(tab, Kitchen, Long);
        await Until(() => tab.Tidy is not null);
        Assert.Equal("Tidy How to bake", tab.Label);
        Assert.Null(tab.GlintTitle);
        test.Restore(tab, "https://kitchen.example/another-path?q=private", Long);
        Assert.Equal("Tidy How to bake", tab.Label);
        Assert.Single(test.Asked);

        tab.Waiting = false;
        test.Restore(tab, "https://recipes.example/", Long);
        Assert.Equal(Long, tab.Label);
        await Until(() => tab.GlintTitle is not null);
        Assert.Equal("Tidy How to bake", tab.GlintTitle);
        Assert.Equal(2, test.Asked.Count);
    }

    [Fact]
    public async Task AClosedTabCannotReceiveOrSeedALateAnswer()
    {
        var answer = NewAnswer();
        using var test = new Tidying((_, _, _) => Volatile.Read(ref answer).Task);
        var closed = test.Tab();
        test.Restore(closed, Kitchen, Long);
        await Until(() => test.Asked.Count == 1);
        test.Titles.Closed(closed);
        answer.SetResult("Old answer");
        var next = NewAnswer();
        Volatile.Write(ref answer, next);
        var open = test.Tab();
        test.Restore(open, Kitchen, Long);
        await Until(() => test.Asked.Count == 2);
        next.SetResult(MadeUp(Long));
        await Until(() => open.Tidy is not null);
        Assert.Equal("Tidy How to bake", open.Label);
        Assert.Null(closed.Tidy);
    }

    [Theory]
    [InlineData("(3) Inbox - someone@example.com - Example Mail", "https://example.com/inbox", "Inbox")]
    [InlineData("Pull Request #1502 · Custom engine suggestions · driceroland/Search · GitHub", "https://github.example/pull/1502", "Custom engine suggestions")]
    [InlineData("How to bake sourdough bread at home: a beginner's guide | The Kitchen Blog", Kitchen, "How to bake sourdough bread")]
    [InlineData("Éclipse solaire totale : quand et où la voir en avril — Le Journal", "https://journal.example/", "Éclipse solaire totale : quand")]
    [InlineData("Best sourdough bread recipes - Google Search", "https://www.google.com/search?q=private", "Best sourdough bread recipes")]
    [InlineData("https://kitchen.example/sourdough?secret=yes", Kitchen, "")]
    public void TheBuiltInShortenerUsesLocalExtractiveRules(string title, string url, string expected) =>
        Assert.Equal(expected, TidyTitles.Shorten(title, new(url)));

    private static string MadeUp(string title) => "Short title: Tidy " +
        string.Join(' ', title.Split(' ', StringSplitOptions.RemoveEmptyEntries).Take(3));

    private static TaskCompletionSource<string?> NewAnswer() => new(TaskCreationOptions.RunContinuationsAsynchronously);

    internal static async Task Until(Func<bool> done)
    {
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(3));
        while (!done())
        {
            if (timeout.IsCancellationRequested) Assert.True(done(), "The expected tidied title did not arrive.");
            await Task.Delay(10);
        }
    }

    private sealed class Tidying : IDisposable
    {
        private readonly List<Tab> tabs = [];
        public readonly ConcurrentQueue<string> Asked = new();
        public TidyTitles Titles { get; }

        public Tidying(Func<string, string, CancellationToken, Task<string?>>? fake = null)
        {
            Titles = new((title, place, token) =>
            {
                var response = fake?.Invoke(title, place, token) ?? Task.FromResult<string?>(MadeUp(title));
                Asked.Enqueue(title);
                return response;
            }, TimeSpan.FromMilliseconds(10));
            Titles.Turned(true, []);
        }

        public Tab Tab(bool isPrivate = false)
        {
            var tab = new Tab { Private = isPrivate, Waiting = false };
            tabs.Add(tab);
            return tab;
        }

        public void Restore(Tab tab, string url, string title)
        {
            tab.Url = url;
            tab.Title = title;
            Titles.Saw(tab);
        }

        public void Dispose() => Titles.Turned(false, tabs);
    }
}
