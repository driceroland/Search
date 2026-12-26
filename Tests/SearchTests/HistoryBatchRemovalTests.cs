using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HistoryBatchRemovalTests
{
    private static readonly DateTimeOffset First = DateTimeOffset.UnixEpoch.AddDays(20000);

    [Fact]
    public void RemovalPreservesOtherPagesOnTheSameHostAndOnlyPublishesOnce()
    {
        var library = new Library();
        library.ImportHistory([
            new Visit("Kept", "https://shared.example/keep", First),
            new Visit("Removed", "https://shared.example/remove", First),
            new Visit("Other", "https://other.example/", First)
        ]);
        var updates = 0;
        library.HistoryChanged += () => updates++;
        var keys = library.History.Where(item => item.Title != "Kept").Select(item => item.Key).ToArray();
        Assert.Equal(2, library.ForgetHistory(keys));
        Assert.Equal("Kept", Assert.Single(History.Recent(library.History, [], false)).Title);
        Assert.Empty(library.Offers("other.example"));
        Assert.Equal("Kept", Assert.Single(library.Offers("shared.example")).Label);
        Assert.Equal(0, library.ForgetHistory(keys));
        Assert.Equal(0, library.ForgetHistory([]));
        Assert.Equal(1, updates);
    }

    [Fact]
    public void LastPageTakesOnlyItsOwnHiddenHomeAndKeepsExplicitHomes()
    {
        var library = new Library();
        foreach (var path in new[] { "https://atlas.example/one", "https://atlas.example/two",
            "http://atlas.example/one", "https://atlas.example:8443/one", "https://www.atlas.example/one" })
            library.Record(new Tab { Title = path, Url = path }, First);
        Assert.Equal(9, library.History.Count);
        Assert.Equal(5, History.Everything(library.History).Count());
        library.ForgetHistory(["https://atlas.example/one"]);
        Assert.Contains(library.History, item => item.Key == "https://atlas.example");
        library.ForgetHistory(["https://atlas.example/two"]);
        Assert.DoesNotContain(library.History, item => item.Key == "https://atlas.example");
        Assert.Contains(library.History, item => item.Key == "http://atlas.example");
        Assert.Contains(library.History, item => item.Key == "https://www.atlas.example");
        library.Record(new Tab { Title = "Home", Url = "https://atlas.example:8443/" }, First);
        library.ForgetHistory(["https://atlas.example:8443/one"]);
        Assert.Contains(library.History, item => item.Key == "https://atlas.example:8443" && item.Title == "Home");
        var reloaded = System.Text.Json.JsonSerializer.Deserialize<Library>(
            System.Text.Json.JsonSerializer.Serialize(library))!;
        reloaded.LoadHistory();
        Assert.DoesNotContain(reloaded.History, item => item.Key == "https://atlas.example");
    }

    [Fact]
    public void OldWindowsRecordsMergeByIdentityAndSanitizeCredentials()
    {
        var library = System.Text.Json.JsonSerializer.Deserialize<Library>("""
            {"History":[
                {"Title":"First","Url":"https://name:secret@example.com/A/","At":"2026-01-01T10:00:00Z"},
                {"Title":"Second","Url":"https://EXAMPLE.com/A#changed","At":"2026-01-01T11:00:00Z","Count":8},
                {"Title":"Lowercase","Url":"https://example.com/a","At":"2026-01-01T12:00:00Z","Count":3},
                {"Title":"Private","Url":"file:///local","At":"2026-01-01T10:00:00Z"}]}
            """)!;
        library.LoadHistory();
        Assert.Equal(2, library.History.Count);
        Assert.Equal(9, library.History.Single(item => item.Title == "Second").Count);
        Assert.Equal(3, library.History.Single(item => item.Title == "Lowercase").Count);
        Assert.DoesNotContain("secret", System.Text.Json.JsonSerializer.Serialize(library));
        library.Retitle("https://user:name@example.com/A///", "Updated");
        Assert.Equal("Updated", library.History.Single(item => item.Count == 9).Title);
    }

    [Fact]
    public void ExplicitVisitOverridesTheStarterSiteAndDeletionRestoresIt()
    {
        var library = new Library();
        Assert.Equal("GitHub", library.Offers("github").First().Label);
        library.Record(new Tab { Url = "https://www.github.com/", Title = "My projects" });
        Assert.Equal("My projects", Assert.Single(library.Offers("github")).Label);
        library.ForgetHistory(["https://www.github.com"]);
        Assert.Equal("GitHub", Assert.Single(library.Offers("github")).Label);
    }

    [Fact]
    public void BareLegacyCreditsMoveOnlyToAnOriginThePagesUse()
    {
        var library = new Library { History = [
            new("", "https://site.example/", First, 5),
            new("A", "https://www.site.example/a", First, 3),
            new("B", "https://www.site.example/b", First, 2),
            new("", "https://localhost/", First, 4),
            new("App", "http://localhost:3000/app", First, 4),
            new("", "https://bare.example/", First, 6),
            new("X", "https://bare.example/x", First, 6),
            new("Titled", "https://titled.example/", First, 2),
            new("X", "https://www.titled.example/x", First, 2)
        ] };
        library.LoadHistory();
        Assert.Contains(library.History, item => item.Url == "https://www.site.example/" && item.Count == 5);
        Assert.Contains(library.History, item => item.Url == "http://localhost:3000/" && item.Count == 4);
        Assert.Contains(library.History, item => item.Url == "https://bare.example/" && item.Count == 6);
        Assert.Contains(library.History, item => item.Url == "https://titled.example/" && item.Title == "Titled");
        Assert.DoesNotContain(library.History, item => item.Url is "https://localhost/" or "https://site.example/");
    }

    [Fact]
    public void ASelectionFromTheSavedProfileTakesOnlyTheRequestedOrigins()
    {
        var saved = new Library();
        string[] links = ["http://www.glacier-notes.example:8080/one", "http://www.glacier-notes.example:8080/two",
            "https://glacier-notes.example/three"];
        foreach (var link in links) saved.Record(new Tab { Url = link, Title = "Walk" });
        var reloaded = System.Text.Json.JsonSerializer.Deserialize<Library>(
            System.Text.Json.JsonSerializer.Serialize(saved))!;
        reloaded.LoadHistory();
        Assert.Equal(3, reloaded.ForgetHistory(links.Take(2).Select(History.Identity).Append("missing")));
        var kept = reloaded.Offers("glacier-not").Select(place => place.Url).ToArray();
        Assert.Equal(["https://glacier-notes.example/", links[2]], kept);
        reloaded.ForgetHistory([History.Identity(links[2])]);
        Assert.Empty(reloaded.Offers("glacier-not"));
        Assert.Empty(History.Everything(reloaded.History));
        Assert.Empty(reloaded.SavedHistory);
    }
}
