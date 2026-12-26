using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class TabCloseParityTests
{
    [Fact]
    public void ReleaseDefaultsAndLegacyPinModesAreReadAndSaved()
    {
        var defaults = new Preferences();
        Assert.True(defaults.NewTabAfterLast);
        Assert.True(defaults.UndoReopensTab);
        Assert.False(defaults.KeepWindowOpen);
        Assert.False(defaults.CloseToPreviousTab);
        var saved = JsonSerializer.Deserialize<Preferences>("""
            {"tabs.newAfterLast":false,"tabs.undoReopens":false,"tabs.keepWindow":true,"tabs.closeGoesBack":true,
             "tabs.keysPins":"squares","tabs.keysLeaveOutPins":true}
            """)!;
        Assert.False(saved.NewTabAfterLast);
        Assert.False(saved.UndoReopensTab);
        Assert.True(saved.KeepWindowOpen);
        Assert.True(saved.CloseToPreviousTab);
        Assert.Equal(TabKeyPins.Squares, saved.TabKeyPins);
        Assert.Equal(TabKeyPins.None, JsonSerializer.Deserialize<Preferences>(
            """{"tabs.keysPins":"invalid","tabs.keysLeaveOutPins":true}""")!.TabKeyPins);
        Assert.Equal(TabKeyPins.All, JsonSerializer.Deserialize<Preferences>(
            """{"TabKeyPins":0,"tabs.keysLeaveOutPins":true}""")!.TabKeyPins);
        var serialized = JsonSerializer.Serialize(saved);
        Assert.DoesNotContain("tabs.keysLeaveOutPins", serialized);
        var roundTrip = JsonSerializer.Deserialize<Preferences>(serialized)!;
        Assert.Equal(TabKeyPins.Squares, roundTrip.TabKeyPins);
        Assert.False(roundTrip.NewTabAfterLast);
        Assert.False(roundTrip.UndoReopensTab);
        Assert.True(roundTrip.KeepWindowOpen);
        Assert.True(roundTrip.CloseToPreviousTab);
    }

    [Theory]
    [InlineData(true, false, false)]
    [InlineData(false, false, true)]
    [InlineData(false, true, false)]
    public void LastPageChoosesAPinOnlyWhenAllowed(bool replace, bool pinless, bool returnsToPin)
    {
        var pin = Page("pin");
        pin.SetPin(true);
        var loose = Page("loose");
        var browser = Make(new() { NewTabAfterLast = replace }, loose, pin, loose);
        browser.Session.Pinless = pinless;
        browser.CloseOne(loose);
        Assert.Contains(pin, browser.Space.Tabs);
        Assert.DoesNotContain(loose, browser.Space.Tabs);
        if (returnsToPin) Assert.Same(pin, browser.Active);
        else
        {
            Assert.Equal(Address.Blank, browser.Active!.Url);
            Assert.Equal(1, browser.Space.Tabs.IndexOf(browser.Active));
            browser.CloseOne(browser.Active);
            Assert.Null(browser.Active);
        }
    }

    [Theory]
    [InlineData(false, false, false)]
    [InlineData(false, true, true)]
    [InlineData(true, false, true)]
    public void ClosingLastPageLeavesBlankAndKeepWindowControlsTheBlank(bool keep, bool spaces, bool stays)
    {
        var page = Page("last");
        var browser = Make(new() { KeepWindowOpen = keep, UsesSpaces = spaces }, page, page);
        if (spaces) browser.Session.Spaces.Add(new());
        browser.CloseOne(page);
        var blank = Assert.Single(browser.Space.Tabs);
        Assert.Equal(Address.Blank, blank.Url);
        blank.Draft = "unused draft";
        browser.CloseOne(blank);
        Assert.Same(stays ? blank : null, browser.Active);
        if (stays) Assert.Empty(blank.Draft);
    }

    [Theory]
    [InlineData(false, true)]
    [InlineData(true, false)]
    public void OpenPinIsTheReturnTargetForABlankOrForAnOptedInPage(bool back, bool blank)
    {
        var pin = Page("pin");
        pin.SetPin(true);
        pin.Waiting = false;
        var front = blank ? new Tab() : Page("front");
        var browser = Make(new() { CloseToPreviousTab = back }, pin, pin, front);
        browser.Select(front);
        browser.CloseOne(front);
        Assert.Same(pin, browser.Active);
        Assert.Same(pin, Assert.Single(browser.Space.Tabs));
    }

    [Fact]
    public void LastLooseTabLeavesBlankBesideGroupEvenWithPinReplacementOff()
    {
        var group = new TabGroup();
        var kept = Page("grouped");
        var loose = Page("loose");
        var browser = Make(new() { NewTabAfterLast = false }, loose, kept, loose);
        browser.Space.Groups.Add(group);
        kept.GroupId = group.Id;
        kept.PutDown = true;
        browser.CloseOne(loose);
        var blank = browser.Active!;
        Assert.Equal(Address.Blank, blank.Url);
        browser.CloseOne(blank);
        Assert.Same(blank, browser.Active);
        Assert.True(kept.PutDown);
    }

    [Theory]
    [InlineData(false, false, "neighbour")]
    [InlineData(true, false, "before")]
    [InlineData(false, true, "before")]
    public void CloseUsesViewedHistoryOrOpenerBeforeFallingBackToTheActualNeighbour(
        bool back, bool link, string destination)
    {
        var before = Page("before");
        var neighbour = Page("neighbour");
        var prefs = new Preferences { NewTabPosition = NewTabPlacement.End, FrontLinksBeside = false, CloseToPreviousTab = back };
        var browser = Make(prefs, before, before, neighbour);
        var front = link ? browser.OpenLink(before, new("https://example.test/front"), false, true) :
            browser.Open("https://example.test/front");
        browser.CloseOne(front);
        Assert.Equal("https://example.test/" + destination, browser.Active!.Url);
    }

    [Fact]
    public void SplitPartnerWinsAndAnInternalTabReturnsToItsPreviousPage()
    {
        var prior = Page("prior");
        var left = Page("left");
        var right = Page("right");
        var browser = Make(new() { CloseToPreviousTab = true, NewTabPosition = NewTabPlacement.End },
            prior, prior, left, right);
        Assert.True(browser.Split(left, right));
        browser.CloseOne(right);
        Assert.Same(left, browser.Active);
        browser.Select(prior);
        var settings = browser.Open(Address.Settings);
        browser.CloseOne(settings);
        Assert.Same(prior, browser.Active);
        var openSettings = browser.Open(Address.Settings, select: false);
        Assert.Same(openSettings, browser.Reopen());
        Assert.Same(openSettings, Assert.Single(browser.Space.Tabs, tab => tab.Url == Address.Settings));
    }

    [Fact]
    public void ReopeningAPaneRestoresItsPositionAndSplitGeometry()
    {
        var left = Page("left");
        var upper = Page("upper");
        var lower = Page("lower");
        var browser = Make(new(), left, left, upper, lower);
        Assert.True(browser.DropOnPane(upper, left, SplitEdge.Right));
        Assert.True(browser.DropOnPane(lower, upper, SplitEdge.Bottom));
        var before = browser.Space.ShapeFor(browser.Space.Panes);
        Assert.False(before.IsRow);
        Assert.True(browser.ResizeSplit(before with { Along = [.4, .6], Across = [1, .7, .3] }));
        before = browser.Space.ShapeFor(browser.Space.Panes);
        browser.CloseOne(lower);
        Assert.Same(upper, browser.Active);
        Assert.Same(lower, browser.Reopen());
        var restored = browser.Space.ShapeFor(browser.Space.Panes);
        Assert.Equal(before.Tabs, restored.Tabs);
        Assert.Equal(before.Lanes, restored.Lanes);
        Assert.Equal(before.Axis, restored.Axis);
        Assert.Equal(before.Along.Length, restored.Along.Length);
        Assert.Equal(before.Across.Length, restored.Across.Length);
        foreach (var (expected, actual) in before.Along.Zip(restored.Along).Concat(before.Across.Zip(restored.Across)))
            Assert.Equal(expected, actual, precision: 8);
    }

    [Fact]
    public void UndoIsOneOperationAndIndependentFromExplicitReopen()
    {
        var settings = new Preferences();
        var one = Page("one");
        var two = Page("two");
        var three = Page("three");
        var spare = Page("spare");
        var browser = Make(settings, one, one, two, three, spare);
        browser.CloseOne(two);
        browser.CloseOne(three);
        var last = browser.LastCloseToUndo;
        Assert.NotNull(last);
        Assert.Same(three, browser.Reopen(last));
        Assert.Null(browser.LastCloseToUndo);
        browser.CloseOne(three);
        browser.Select(one);
        Assert.Null(browser.LastCloseToUndo);
        settings.UndoReopensTab = false;
        browser.CloseOne(one);
        Assert.Null(browser.LastCloseToUndo);
        Assert.Same(one, browser.Reopen());
        Assert.Same(three, browser.Reopen());
        Assert.Same(two, browser.Reopen());
    }

    [Fact]
    public void PickedGroupMoveTakesPrecedenceOverReopeningTheLastClose()
    {
        var first = Page("first");
        var anchor = Page("anchor");
        var second = Page("second");
        var closed = Page("closed");
        var browser = Make(new(), anchor, first, anchor, second, closed);
        browser.CloseOne(closed);
        Assert.NotNull(browser.LastCloseToUndo);
        browser.Selection.UnionWith([first.Id, second.Id]);

        Assert.True(browser.GroupTabs(second, "Work"));
        var group = Assert.Single(browser.Space.Groups);
        Assert.Equal(new[] { anchor, first, second }, browser.Space.Tabs);
        Assert.Equal(group.Id, first.GroupId);
        Assert.Equal(group.Id, second.GroupId);
        Assert.Empty(browser.Selection);
        Assert.Null(browser.LastCloseToUndo);
        Assert.True(browser.UndoTabMove());

        Assert.Empty(browser.Space.Groups);
        Assert.Equal(new[] { first, anchor, second }, browser.Space.Tabs);
        Assert.Null(first.GroupId);
        Assert.Null(second.GroupId);
        Assert.Same(anchor, browser.Active);
        Assert.False(browser.UndoTabMove());
        Assert.Null(browser.LastCloseToUndo);
        Assert.Same(closed, browser.Reopen());
    }

    [Fact]
    public void FolderDropRestoresPickedRowsAndASecondCloseWinsOverTheMove()
    {
        var front = Page("front");
        var first = Page("first");
        var resident = Page("resident");
        var second = Page("second");
        var prefs = new Preferences { PinFolders = true, ListPins = true };
        var browser = Make(prefs, front, first, resident, second, front);
        var work = browser.NewPinFolder("Work")!;
        var docs = browser.NewPinFolder("Docs")!;
        first.SetPin(true, row: true, work.Id);
        second.SetPin(true, row: true, work.Id);
        resident.SetPin(true, row: true, docs.Id);
        browser.Selection.UnionWith([first.Id, second.Id]);

        Assert.True(browser.DropTab(second, DropZone.Listed, 0, docs.Id));
        Assert.Equal(new[] { first, second, resident, front }, browser.Space.Tabs);
        Assert.Equal(docs.Id, first.GroupId);
        Assert.Equal(docs.Id, second.GroupId);
        prefs.UndoReopensTab = false;
        Assert.False(browser.UndoTabMove());
        prefs.UndoReopensTab = true;
        Assert.True(browser.UndoTabMove());
        Assert.Equal(new[] { first, resident, second, front }, browser.Space.Tabs);
        Assert.Equal(work.Id, first.GroupId);
        Assert.Equal(work.Id, second.GroupId);

        Assert.True(browser.GroupTabs(first, "Fresh", pinned: true));
        browser.CloseOne(front);
        Assert.False(browser.UndoTabMove());
        Assert.NotNull(browser.LastCloseToUndo);
        Assert.Same(front, browser.Reopen(browser.LastCloseToUndo));
        Assert.Contains(browser.Space.Groups, item => item.Name == "Fresh" && item.Id == first.GroupId);
    }

    [Fact]
    public void TabMoveLeavesEarlierSplitAndInterveningActionsOutOfUndo()
    {
        var first = Page("first");
        var second = Page("second");
        var third = Page("third");
        var browser = Make(new(), first, first, second, third);
        Assert.True(browser.PairTabs(first, second));
        Assert.True(browser.CanUndoSplitEdit);
        Assert.True(browser.GroupTabs(third, "Work"));
        Assert.False(browser.CanUndoSplitEdit);
        Assert.True(browser.UndoTabMove());
        Assert.Equal(new[] { first.Id, second.Id }, browser.Space.Panes);

        Assert.True(browser.GroupTabs(third, "Work"));
        browser.ForgetCloseUndo();
        Assert.False(browser.UndoTabMove());
        Assert.NotNull(third.GroupId);
    }

    [Fact]
    public void ASharedSquareCanBeReachedBeforeItHasAPage()
    {
        var loose = Page("loose");
        var pin = Page("pin");
        pin.SetPin(true, row: true);
        var missing = new Tab { SharedPinUrl = "https://example.test/shared" };
        var settings = new Preferences { ListPins = true };
        var browser = Make(settings, loose, pin, loose);
        Assert.Same(missing, browser.StepTab(1, [missing]));
        Assert.Same(pin, browser.StepTab(-1, [missing]));
        settings.TabKeyPins = TabKeyPins.Squares;
        Assert.Same(missing, browser.StepTab(-1, [missing]));
        settings.TabKeyPins = TabKeyPins.None;
        Assert.Null(browser.StepTab(1, [missing]));
        browser.Select(pin);
        Assert.Same(loose, browser.StepTab(-1, [missing]));
    }

    private static Tab Page(string name) => new() { Url = "https://example.test/" + name };

    private static Browser Make(Preferences prefs, Tab active, params Tab[] tabs)
    {
        var row = new Workspace { Tabs = tabs.ToList(), ActiveId = active.Id };
        var browser = new Browser(new WindowSession { Spaces = [row], SpaceId = row.Id }, prefs);
        browser.Restore(resetPins: false);
        return browser;
    }
}
