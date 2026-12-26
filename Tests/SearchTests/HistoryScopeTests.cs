using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HistoryScopeTests
{
    [Fact]
    public void ExistingHistorySeedsOnlyExistingIndependentSpacesAndPersistsSeparation()
    {
        var old = new Visit("Old shared visit", "http://localhost/old-shared", DateTimeOffset.UtcNow);
        var legacy = JsonSerializer.Deserialize<Library>(
            JsonSerializer.Serialize(new { History = new[] { old } }))!;
        legacy.LoadHistory();
        var independent = Guid.NewGuid();
        var newSpace = Guid.NewGuid();
        legacy.SeedSpaceHistories([independent]);
        var own = legacy.HistoryFor(independent);
        Assert.Equal(old, Assert.Single(own.History));
        Assert.Equal(old, Assert.Single(legacy.HistoryFor(null).History));
        Assert.Empty(legacy.HistoryFor(newSpace).History);

        const string apart = "http://localhost/independent-marker";
        const string privatePage = "http://localhost/private-marker";
        own.Record(new Tab { Url = apart, Title = "Independent visit" });
        own.Record(new Tab { Url = privatePage, Private = true });
        legacy.Record(new Tab { Url = privatePage, Private = true });

        var encoded = JsonSerializer.Serialize(legacy);
        Assert.DoesNotContain("private-marker", encoded);
        var restored = JsonSerializer.Deserialize<Library>(encoded)!;
        restored.LoadHistory();
        restored.SeedSpaceHistories([independent, newSpace]);
        Assert.Empty(restored.HistoryFor(newSpace).History);
        Assert.Equal(old, Assert.Single(restored.History));
        Assert.Contains(restored.HistoryFor(independent).History, item => item.Url == apart);
        Assert.Empty(restored.Offers("independent-marker"));
        Assert.Contains(History.Places(restored, "independent-marker", false, restored.HistoryFor(independent)),
            item => item.Url == apart);
        Assert.Equal(2, HistoryExport.Entries(restored.HistoryAcrossSpaces()).Length);
    }

    [Fact]
    public void ClearingAnIndependentHistoryKeepsOtherHistoriesAndArchiveUntilAllSpacesAreCleared()
    {
        var profile = new Library();
        var otherProfile = new Library();
        var apart = profile.HistoryFor(Guid.NewGuid());
        var another = profile.HistoryFor(Guid.NewGuid());
        var now = DateTimeOffset.UtcNow;
        var recent = new Visit("Recent page", "http://localhost/recent", now);
        var old = new Visit("Old page", "http://localhost/old", now.AddDays(-2));
        foreach (var library in new[] { profile, apart, another, otherProfile }) library.ImportHistory([recent, old]);
        var archived = new Archived(Guid.NewGuid(), recent.Url, recent.Title, now);
        profile.ArchivedTabs = [archived];

        Assert.Equal(1, apart.ForgetVisitsSince(now.AddHours(-1)));
        Assert.Equal(old, Assert.Single(apart.History));
        Assert.Equal(2, profile.History.Count);
        Assert.Equal(2, another.History.Count);
        Assert.Equal(archived, Assert.Single(profile.ArchivedTabs));

        Assert.Equal(2, profile.ForgetHistorySince(now.AddHours(-1)));
        Assert.Empty(profile.ArchivedTabs);
        Assert.Equal(3, profile.ForgetHistorySince(null));
        Assert.Empty(profile.HistoryAcrossSpaces());
        Assert.Equal(2, otherProfile.History.Count);
    }
}
