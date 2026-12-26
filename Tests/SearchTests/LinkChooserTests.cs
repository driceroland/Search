using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class LinkChooserTests
{
    private static Workspace Space(string name, string profile = "Default") => new() { Name = name, Profile = profile };

    [Fact]
    public void RowsFollowProfileOrderAndNumberTen()
    {
        Workspace[] spaces =
        [
            Space("Home"), Space("Family"), Space("Work", "office"), Space("Mail", "office"),
            Space("Reading"), Space("Travel"), Space("Health"), Space("Calendar", "office"),
            Space("Docs", "office"), Space("Clients", "side"), Space("Studio", "side")
        ];
        spaces[1].Icon = "heart";
        spaces[1].Color = "#33AABB";
        spaces[2].Gradient = new SpaceGradient(["#44CCAA", "#2200AA"]);
        var rows = LinkChooser.Rows(spaces.Append(spaces[0]), id => id switch
        {
            "office" => "Work",
            "side" => "Side",
            _ => null
        });
        Assert.Equal(["Home", "Family", "Reading", "Travel", "Health", "Work", "Mail", "Calendar", "Docs", "Clients", "Studio"],
            rows.Select(row => row.Name));
        Assert.Equal(new int?[] { 1, 2, 3, 4, 5, 6, 7, 8, 9, 0, null }, rows.Select(row => row.Digit));
        Assert.Equal(Enumerable.Repeat("Personal", 5).Concat(Enumerable.Repeat("Work", 4)).Concat(["Side", "Side"]),
            rows.Select(row => row.Profile));
        Assert.Equal("heart", rows[1].Symbol);
        Assert.Equal("#33AABB", rows[1].Tint);
        Assert.Equal(spaces[2].Gradient!.Drawn[0].Hex(), rows[5].Tint);
        Assert.Equal(spaces[10].Id, rows[10].Space);
    }

    [Fact]
    public void DigitsByKeyCode()
    {
        for (var digit = 0; digit < 10; digit++)
        {
            Assert.Equal(digit, LinkChooser.Digit(0x30 + digit));
            Assert.Equal(digit, LinkChooser.Digit(0x60 + digit));
        }
        Assert.Null(LinkChooser.Digit(0x20));
        Assert.Null(LinkChooser.Digit(0x41));
        Assert.Null(LinkChooser.Digit(0x6A));
    }

    [Fact]
    public void RowForDigit()
    {
        var rows = LinkChooser.Rows(Enumerable.Range(0, 11).Select(index => Space("S" + index)), _ => null);
        Assert.Equal("S0", LinkChooser.RowForDigit(1, rows)?.Name);
        Assert.Equal("S9", LinkChooser.RowForDigit(0, rows)?.Name);
        Assert.Null(LinkChooser.RowForDigit(5, rows.Take(2)));
    }

    [Fact]
    public void PreselectsMemoryThenFront()
    {
        var rows = LinkChooser.Rows([Space("Home"), Space("Work"), Space("Mail")], _ => null);
        LinkChooser.Choice[] memory = [new("a.test", rows[2].Space)];
        Assert.Equal(2, LinkChooser.Preselected("a.test", rows, memory, rows[1].Space));
        Assert.Equal(1, LinkChooser.Preselected("b.test", rows, memory, rows[1].Space));
        Assert.Equal(0, LinkChooser.Preselected(null, rows, memory, null));
        Assert.Equal(1, LinkChooser.Preselected("a.test", rows, [new("a.test", Guid.NewGuid())], rows[1].Space));
    }

    [Fact]
    public void RememberedMovesToFrontAndCaps()
    {
        var first = Guid.NewGuid();
        var second = Guid.NewGuid();
        var list = LinkChooser.Remembered([], "a.test", first);
        list = LinkChooser.Remembered(list, "b.test", first);
        list = LinkChooser.Remembered(list, "a.test", second);
        Assert.Equal([new LinkChooser.Choice("a.test", second), new LinkChooser.Choice("b.test", first)], list);
        for (var index = 0; index <= 200; index++)
            list = LinkChooser.Remembered(list, $"site{index}.test", first);
        Assert.Equal(200, list.Count);
        Assert.Equal("site200.test", list.First().Site);
        Assert.Equal("site1.test", list.Last().Site);
    }

    [Fact]
    public void PrunedDropsGoneSpaces()
    {
        var here = Guid.NewGuid();
        LinkChooser.Choice[] list = [new("a.test", Guid.NewGuid()), new("b.test", here)];
        Assert.Equal([list[1]], LinkChooser.Pruned(list, [here]));
    }

    [Fact]
    public void ClearingAProfileDropsItsChoices()
    {
        var home = Space("Home");
        var mail = Space("Mail");
        var work = Space("Work", "office");
        LinkChooser.Choice[] list = [new("a.test", home.Id), new("b.test", work.Id), new("c.test", mail.Id)];
        Assert.Equal([list[1]], LinkChooser.Cleared(list, [home.Id, mail.Id]));
        Assert.Equal(list, LinkChooser.Cleared(list, []));
    }

    [Fact]
    public void TitleNamesSenderWhenKnown()
    {
        Assert.Equal("Open a link from Chat", LinkChooser.Title("Chat"));
        Assert.Equal("Open a link", LinkChooser.Title(null));
    }

    [Fact]
    public void QueueKeepsOrderAndSurvivesCancel()
    {
        var queue = new LinkChooser.Queue();
        Assert.Null(queue.Current);
        queue.Add(new Uri("https://a.test/"), "Chat");
        queue.Add(new Uri("https://b.test/"), pid: 42);
        queue.Add(new Uri("https://c.test/"), "Mail");
        Assert.Equal("a.test", queue.Current?.Url.Host);
        Assert.Equal("Chat", queue.Current?.Sender);
        Assert.Equal(2, queue.Behind);
        queue.FinishCurrent();
        Assert.Equal("b.test", queue.Current?.Url.Host);
        Assert.Equal(42, queue.Current?.Pid);
        queue.FinishCurrent();
        Assert.Equal("c.test", queue.Current?.Url.Host);
        Assert.Equal(0, queue.Behind);
        queue.FinishCurrent();
        queue.FinishCurrent();
        Assert.Null(queue.Current);
        Assert.Equal(0, queue.Behind);
    }

    [Fact]
    public void AskIsOffByDefault()
    {
        var prefs = new Preferences();
        Assert.False(prefs.AsksSpaceForLinks);
        Assert.Empty(prefs.LinkChoices);
    }

    [Fact]
    public void LinkChoicesRoundTrip()
    {
        var prefs = new Preferences
        {
            AsksSpaceForLinks = true,
            LinkChoices = [new("a.test", Guid.NewGuid()), new("b.test", Guid.NewGuid())]
        };
        var json = JsonSerializer.Serialize(prefs);
        using var document = JsonDocument.Parse(json);
        Assert.True(document.RootElement.GetProperty("links.ask").GetBoolean());
        var entry = document.RootElement.GetProperty("links.ask.last")[0];
        Assert.Equal("a.test", entry.GetProperty("site").GetString());
        Assert.Equal(prefs.LinkChoices[0].Space, entry.GetProperty("space").GetGuid());
        var restored = JsonSerializer.Deserialize<Preferences>(json)!;
        Assert.True(restored.AsksSpaceForLinks);
        Assert.Equal(prefs.LinkChoices, restored.LinkChoices);
    }

    [Fact]
    public void OnlyAsksForWebLinksWithMultipleDistinctSpacesAndBothSwitches()
    {
        var prefs = new Preferences { AsksSpaceForLinks = true, UsesSpaces = true };
        var url = new Uri("https://a.test");
        var home = Space("Home");
        var work = Space("Work", "office");
        Assert.True(LinkChooser.ShouldAsk(url, prefs, [home, work]));
        Assert.True(LinkChooser.ShouldAsk(new Uri("http://localhost/"), prefs, [home, work]));
        Assert.False(LinkChooser.ShouldAsk(new Uri("file:///W:/page.html"), prefs, [home, work]));
        Assert.False(LinkChooser.ShouldAsk(url, prefs, [home, home]));
        Assert.False(LinkChooser.ShouldAsk(url, prefs, []));
        prefs.AsksSpaceForLinks = false;
        Assert.False(LinkChooser.ShouldAsk(url, prefs, [home, work]));
        prefs.AsksSpaceForLinks = true;
        prefs.UsesSpaces = false;
        Assert.False(LinkChooser.ShouldAsk(url, prefs, [home, work]));
    }
}
