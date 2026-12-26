using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class StartupModeTests
{
    [Fact]
    public void ContinueWhereYouLeftOffByDefault()
    {
        var prefs = new Preferences();
        Assert.Equal(StartupMode.ContinueLast, prefs.StartupMode);
        Assert.False(prefs.StartsFresh);
    }

    [Theory]
    [InlineData(true, StartupMode.NewTab)]
    [InlineData(false, StartupMode.ContinueLast)]
    public void OlderSwitchAndNewPickerReadAndWriteTheSameKey(bool fresh, StartupMode expected)
    {
        var prefs = System.Text.Json.JsonSerializer.Deserialize<Preferences>(
            fresh ? """{"start.fresh":true}""" : """{"start.fresh":false}""")!;
        Assert.Equal(expected, prefs.StartupMode);
        prefs.StartupMode = fresh ? StartupMode.ContinueLast : StartupMode.NewTab;
        var saved = System.Text.Json.JsonSerializer.SerializeToElement(prefs);
        Assert.Equal(!fresh, saved.GetProperty("start.fresh").GetBoolean());
        Assert.False(saved.TryGetProperty("StartupMode", out _));
        Assert.False(saved.TryGetProperty("StartsFresh", out _));
        Assert.Equal(!fresh, System.Text.Json.JsonSerializer.Deserialize<Preferences>(saved)!.StartsFresh);
    }

    [Fact]
    public void LaunchKeepsNamedAndGroupedPagesAndCompleteSplitsAcrossSpaces()
    {
        var group = new TabGroup { Name = "News", Collapsed = true };
        var first = new Tab { Url = "https://a.example", Name = "A" };
        var second = new Tab { Url = "https://b.example", GroupId = group.Id };
        var pin = new Tab { Url = "https://c.example", Pinned = true };
        var stray = new Tab { Url = "https://d.example", GroupId = Guid.NewGuid() };
        var space = new Workspace
        {
            Tabs = [first, second, pin, stray, new Tab { Private = true, Name = "Private" }],
            Groups = [group, new TabGroup()], ActiveId = stray.Id,
            Splits = [[first.Id, second.Id], [pin.Id, stray.Id]], SplitWidths = new() { [first.Id] = .25, [second.Id] = .75 }
        };
        var other = new Workspace { Tabs = [new Tab { Url = "https://e.example" }] };
        var session = new WindowSession { Spaces = [space, other], SpaceId = space.Id };
        var prefs = new Preferences { StartsFresh = true };
        var result = Assert.Single(WindowSession.AtLaunch([session], prefs));
        var browser = new Browser(result, prefs);
        browser.Restore();
        Assert.Equal(Address.Blank, browser.Active?.Url);
        Assert.Equal([first, second, pin], browser.Space.Tabs.Where(tab => tab.Url != Address.Blank));
        Assert.Same(group, Assert.Single(browser.Space.Groups));
        Assert.Equal([first.Id, second.Id], Assert.Single(browser.Space.Splits));
        Assert.Equal(.25, browser.Space.PaneShare(first.Id));
        browser.SwitchSpace(result.Spaces[1]);
        Assert.Equal(Address.Blank, Assert.Single(browser.Space.Tabs).Url);
        Assert.Equal(5, space.Tabs.Count);
        Assert.Equal(stray.Id, space.ActiveId);
    }

    [Fact]
    public void FreshLaunchKeepsTheVisibleProfileOfAMergedGroupWithATuckedPin()
    {
        var group = Guid.NewGuid();
        var visible = new WindowSession { MergeId = group, Spaces = [new Workspace()] };
        var pin = new Tab { Pinned = true, Url = "https://pin.example/" };
        var background = new WindowSession
        {
            MergeId = group, Tucked = true, Spaces = [new Workspace { Profile = "Work", Tabs = [pin] }]
        };
        var prefs = new Preferences { StartsFresh = true, ProfilesInOneWindow = true };
        var kept = WindowSession.AtLaunch([new WindowSession(), visible, background], prefs).ToList();
        Assert.Equal(3, kept.Count);
        Assert.False(kept[1].Tucked);
        Assert.Equal(kept[1].MergeId, kept[2].MergeId);
        Assert.Contains(pin, kept[2].Spaces[0].Tabs);
        prefs.ProfilesInOneWindow = false;
        Assert.Equal(2, WindowSession.AtLaunch([new WindowSession(), visible, background], prefs).Count());
    }

    [Fact]
    public void FirstWindowAndOtherWindowsWithKeptPagesSurviveAColdLaunch()
    {
        var windows = new[] { new WindowSession { Width = 900 },
            new WindowSession { Spaces = [new Workspace { Tabs = [new Tab { Url = "https://loose.example" }] }] },
            new WindowSession { Width = 960, Spaces = [new Workspace { Tabs = [new Tab { Url = "https://example.org", Name = "Kept" }] }] } };
        var prefs = new Preferences();
        Assert.Equal(windows, WindowSession.AtLaunch(windows, prefs));
        prefs.StartupMode = StartupMode.NewTab;
        Assert.Equal([900d, 960d], WindowSession.AtLaunch(windows, prefs).Select(item => item.Width));
        prefs.RestoreSession = false;
        Assert.Empty(WindowSession.AtLaunch(windows, prefs));
    }
}
