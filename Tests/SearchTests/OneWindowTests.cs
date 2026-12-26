using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class OneWindowTests
{
    [Fact]
    public void OneWindowPreferenceIsOptIn()
    {
        Assert.False(new Preferences().ProfilesInOneWindow);
        Assert.False(Preferences.FreshInstall().ProfilesInOneWindow);
        var stored = JsonSerializer.Serialize(new Preferences { ProfilesInOneWindow = true });
        using var document = JsonDocument.Parse(stored);
        Assert.True(document.RootElement.GetProperty("profiles.oneWindow").GetBoolean());
        Assert.True(JsonSerializer.Deserialize<Preferences>(stored)!.ProfilesInOneWindow);
    }

    [Fact]
    public void LegacyMixedSessionSplitsOnlyWhenEnabled()
    {
        var personal = Space("Default");
        var work = Space("Profile-work");
        var secondWork = Space(work.Profile);
        var source = new WindowSession
        {
            SpaceId = secondWork.Id, Spaces = [personal, work, secondWork], FreshOnReopen = true,
            Left = -300, Top = 124, Width = 849, Height = 584, Maximized = true
        };

        var off = Assert.Single(OneWindow.Restore([source], enabled: false));
        Assert.Equal(source.Spaces, off.Spaces);
        Assert.Equal(secondWork.Id, off.SpaceId);

        var opened = OneWindow.Restore([source], enabled: true);
        Assert.Equal(2, opened.Count);
        var front = Assert.Single(opened, window => !window.Tucked);
        var tucked = Assert.Single(opened, window => window.Tucked);
        Assert.NotNull(front.MergeId);
        Assert.Equal(front.MergeId, tucked.MergeId);
        Assert.Equal([work, secondWork], front.Spaces);
        Assert.Equal(secondWork.Id, front.SpaceId);
        Assert.Equal(personal, Assert.Single(tucked.Spaces));
        Assert.Equal(3, source.Spaces.Count);
        Assert.All(opened, window =>
        {
            Assert.True(window.FreshOnReopen);
            Assert.True(window.Maximized);
            Assert.Equal((source.Left, source.Top, source.Width, source.Height),
                (window.Left, window.Top, window.Width, window.Height));
        });
    }

    [Fact]
    public void SessionAndClosedHistoryPreserveGroupPlacementAndFrontProfile()
    {
        var merge = Guid.NewGuid();
        var work = Space("Profile-work");
        var personal = Space("Default");
        var head = new WindowSession
        {
            MergeId = merge, SpaceId = work.Id, Spaces = [work], Left = -320, Top = 145,
            MergedWindows = [new WindowSession { MergeId = merge, Tucked = true, SpaceId = personal.Id, Spaces = [personal] }]
        };
        var record = JsonSerializer.Deserialize<WindowSession>(JsonSerializer.Serialize(head.Snapshot()))!;
        var restored = OneWindow.Restore([record], enabled: true);
        Assert.Collection(restored,
            front =>
            {
                Assert.Equal(merge, front.MergeId);
                Assert.False(front.Tucked);
                Assert.Equal(work.Id, front.SpaceId);
                Assert.Equal(-320, front.Left);
                Assert.Equal(145, front.Top);
            },
            tucked =>
            {
                Assert.Equal(merge, tucked.MergeId);
                Assert.True(tucked.Tucked);
                Assert.Equal(personal.Id, tucked.SpaceId);
            });
        Assert.All(OneWindow.Restore([record], enabled: false), window =>
        {
            Assert.Null(window.MergeId);
            Assert.False(window.Tucked);
        });
    }

    [Fact]
    public void RestorePromotesAnOrphanAndSeparatesDuplicateProfiles()
    {
        var merge = Guid.NewGuid();
        var first = new WindowSession { MergeId = merge, Tucked = true, Spaces = [Space("Default")] };
        var duplicate = new WindowSession { MergeId = merge, Tucked = true, Spaces = [Space("Default")] };
        var orphan = new WindowSession { MergeId = Guid.NewGuid(), Tucked = true, Spaces = [Space("Profile-orphan")] };
        var third = new WindowSession { MergeId = merge, Tucked = true, Spaces = [Space("Profile-work")] };
        var restored = OneWindow.Restore([first, duplicate, orphan, third], enabled: true);

        Assert.Equal(4, restored.Count);
        Assert.Equal(merge, restored[0].MergeId);
        Assert.False(restored[0].Tucked);
        Assert.Null(restored[1].MergeId);
        Assert.False(restored[1].Tucked);
        Assert.Null(restored[2].MergeId);
        Assert.False(restored[2].Tucked);
        Assert.Equal(merge, restored[3].MergeId);
        Assert.True(restored[3].Tucked);
    }

    [Fact]
    public void StartsFreshKeepsTheFrontOfAGroupWhoseTuckedMemberHasAPin()
    {
        var merge = Guid.NewGuid();
        var first = new WindowSession { Spaces = [new Workspace()] };
        var front = new WindowSession { MergeId = merge, Spaces = [new Workspace { Profile = "Profile-work" }] };
        var pin = new Tab { Pinned = true, Url = "http://127.0.0.1/pin" };
        var tucked = new WindowSession
        {
            MergeId = merge, Tucked = true, Spaces = [new Workspace { Profile = "Default", Tabs = [pin] }]
        };
        var prefs = new Preferences { StartsFresh = true, ProfilesInOneWindow = true };
        var fresh = WindowSession.AtLaunch([first, front, tucked], prefs).ToList();
        Assert.Equal(3, fresh.Count);
        Assert.False(fresh[1].Tucked);
        Assert.True(fresh[2].Tucked);
        Assert.Contains(fresh[2].Spaces[0].Tabs, tab => tab.Id == pin.Id);

        prefs.ProfilesInOneWindow = false;
        Assert.Equal(2, WindowSession.AtLaunch([first, front, tucked], prefs).Count());
    }

    private static Workspace Space(string profile) => new() { Profile = profile, Tabs = [new Tab { Pinned = true }] };
}
