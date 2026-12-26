using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class TwinsTests
{
    [Fact]
    public void DefaultsAndSessionRoundTrip()
    {
        var prefs = Preferences.FreshInstall();
        Assert.False(prefs.MirrorsTabs);
        Assert.False(prefs.MovesLivePages);
        var changed = JsonSerializer.Deserialize<Preferences>("""{"tabs.mirror":true,"tabs.livePages":true}""")!;
        Assert.True(changed.MirrorsTabs);
        Assert.True(changed.MovesLivePages);

        var space = new Workspace { Tabs = [Page("active"), new Tab(), new Tab { Private = true, Url = Url("secret") }] };
        var original = Assert.Single(Twins.Read(space).Pages);
        Assert.Null(space.Tabs[1].TwinId);
        Assert.Null(space.Tabs[2].TwinId);
        var saved = JsonSerializer.Serialize(new WindowSession { Spaces = [space] }.Snapshot());
        Assert.DoesNotContain("secret", saved);
        var restored = JsonSerializer.Deserialize<WindowSession>(saved)!;
        Assert.Equal(original.Id, restored.Spaces[0].Tabs[0].TwinId);
    }

    [Fact]
    public void ThePlanKeepsLocalTabsNearTheirNeighboursAndDropsDuplicateTwins()
    {
        var a = Guid.NewGuid();
        var b = Guid.NewGuid();
        var c = Guid.NewGuid();
        var closed = Guid.NewGuid();
        var fresh = Guid.NewGuid();
        var plan = Twins.Plan([null, a, fresh, a, closed, b, null], [b, c, a], new HashSet<Guid> { a, b, c, closed });
        Assert.Equal(new Twins.Place[] { new(0, true), new(5, true), new(6, true), new(1, false),
            new(1, true), new(2, true) }, plan.Order);
        Assert.Equal(new[] { 3, 4 }, plan.Removed);
    }

    [Fact]
    public void JoiningWindowsUniteTheirRowsAndCarryChangesWithinTheSameSpaceAndProfile()
    {
        var one = new Workspace { Tabs = [Page("a"), new Tab { Url = Url("private"), Private = true }] };
        var two = new Workspace { Id = one.Id, Tabs = [Page("b"), new Tab(), new Tab { Url = Address.Settings }] };
        var elsewhere = new Workspace { Tabs = [Page("elsewhere")] };
        var otherProfile = new Workspace { Id = one.Id, Profile = "Other", Tabs = [Page("profile")] };
        one.Tabs.Add(new Tab { Url = Url("pin"), Pinned = true });
        var twins = new Twins();
        foreach (var space in new[] { one, two, elsewhere, otherProfile }) twins.Publish(Key(space), Twins.Read(space), null);
        foreach (var space in new[] { one, two, elsewhere, otherProfile }) Apply(twins, space);
        Assert.Equal(new[] { Url("a"), Url("b") }, Shared(one));
        Assert.Equal(Shared(one), Shared(two));
        Assert.Equal(Url("elsewhere"), Assert.Single(Shared(elsewhere)));
        Assert.Equal(Url("profile"), Assert.Single(Shared(otherProfile)));
        Assert.Contains(one.Tabs, tab => tab.Private);
        Assert.Contains(one.Tabs, tab => tab.IsPin);
        Assert.Contains(two.Tabs, tab => tab.Url == Address.Settings);
        Assert.NotEqual(one.Tabs.Find(tab => tab.Url == Url("b"))!.Id, two.Tabs.Find(tab => tab.Url == Url("b"))!.Id);

        var before = Twins.Read(one);
        var a = one.Tabs.Find(tab => tab.Url == Url("a"))!;
        var b = one.Tabs.Find(tab => tab.Url == Url("b"))!;
        a.Name = "Renamed";
        one.Tabs.Remove(b);
        one.Tabs.Insert(0, b);
        twins.Publish(Key(one), Twins.Read(one), before);
        Apply(twins, two);
        Assert.Equal(new[] { Url("b"), Url("a") }, Shared(two));
        Assert.Equal("Renamed", two.Tabs.Find(tab => tab.Url == Url("a"))!.Name);
    }

    [Fact]
    public void StaleVisibleUrlCannotUndoAnotherWindowNavigationAndLocalFoldStaysPut()
    {
        var tab = Page("initial");
        var group = new TabGroup { Name = "Original", Collapsed = true };
        tab.GroupId = group.Id;
        var one = new Workspace { Tabs = [tab], Groups = [group] };
        var two = new Workspace { Id = one.Id };
        var twins = new Twins();
        var original = Twins.Read(one);
        twins.Publish(Key(one), original, null);
        Apply(twins, two);
        var twoBeforeNavigation = Twins.Read(two);
        Assert.False(Assert.Single(two.Groups).Collapsed);
        tab.Url = Url("navigated");
        tab.Title = "New title";
        group.Name = "Renamed group";
        twins.Publish(Key(one), Twins.Read(one), original);

        var theirTab = Assert.Single(two.Tabs);
        theirTab.Title = "Independent title";
        theirTab.Name = "Local rename";
        two.Groups[0].Collapsed = true;
        twins.Publish(Key(two), Twins.Read(two), twoBeforeNavigation);
        Apply(twins, two);
        Assert.Equal(Url("navigated"), theirTab.Url);
        Assert.Equal("New title", theirTab.Title);
        Assert.Equal("Local rename", theirTab.Name);
        Assert.Equal("Renamed group", two.Groups[0].Name);
        Assert.True(two.Groups[0].Collapsed);
    }

    [Fact]
    public void ClosingATwinQuietlyRemovesBrokenSplitsAndLeavesTheRemainingTabSelected()
    {
        var one = new Workspace { Tabs = [Page("a"), Page("b"), Page("c")] };
        var two = new Workspace { Id = one.Id };
        var twins = new Twins();
        var before = Twins.Read(one);
        twins.Publish(Key(one), before, null);
        Apply(twins, two);
        var removed = two.Tabs[1];
        two.ActiveId = removed.Id;
        two.Splits = [[removed.Id, two.Tabs[0].Id]];
        two.SplitWidths[removed.Id] = .3;
        one.Tabs.RemoveAt(1);
        twins.Publish(Key(one), Twins.Read(one), before);
        var gone = new List<Tab>();
        Apply(twins, two, remove: gone.Add);
        Assert.Same(removed, Assert.Single(gone));
        Assert.Equal(Url("c"), two.Active!.Url);
        Assert.Empty(two.Splits);
        Assert.Empty(two.SplitWidths);
        Assert.Equal(new[] { Url("a"), Url("c") }, Shared(two));
    }

    [Fact]
    public void DecliningADirtyDocumentCloseLeavesItLocal()
    {
        var one = new Workspace { Tabs = [Page("note")] };
        var two = new Workspace { Id = one.Id };
        var twins = new Twins();
        var before = Twins.Read(one);
        twins.Publish(Key(one), before, null);
        Apply(twins, two);
        one.Tabs.Clear();
        twins.Publish(Key(one), Twins.Read(one), before);
        Apply(twins, two, canRemove: _ => false);
        Assert.Null(Assert.Single(two.Tabs).TwinId);
        Assert.Empty(Shared(two));
    }

    private static void Apply(Twins twins, Workspace space, Func<Tab, bool>? canRemove = null, Action<Tab>? remove = null) =>
        twins.Apply(Key(space), space, (tab, page) =>
        {
            var changed = tab.Url != page.Url || tab.Title != page.Title;
            tab.Url = page.Url;
            tab.Title = page.Title;
            return changed;
        }, canRemove ?? (_ => true), remove ?? (_ => { }));

    private static Twins.Key Key(Workspace space) => new(space.Id, space.Profile);
    private static string[] Shared(Workspace space) => Twins.Read(space).Pages.Select(page => page.Url).ToArray();
    private static Tab Page(string path) => new() { Url = Url(path) };
    private static string Url(string path) => "https://example.test/" + path;
}
