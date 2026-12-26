// Generated from Tests/SearchTests/ShortcutTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ShortcutTests
{
    [global::Xunit.Fact]
    public void testTooltipsFollowTheKeys()
    {
        var store = new ShortcutStore();
        ((Action)(() => { var __swiftActual2 = store.tip("Downloads", "history.downloads"); var __swiftExpected2 = "Downloads   ⇧⌘J"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = store.tip("Back", "tabs.back"); var __swiftExpected3 = "Back   ⌘["; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        store.assign(new KeyCombo("d", option: true), to: "history.downloads");
        ((Action)(() => { var __swiftActual4 = store.tip("Downloads", "history.downloads"); var __swiftExpected4 = "Downloads   ⌥⌘D"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        store.clear("history.downloads");
        ((Action)(() => { var __swiftActual5 = store.tip("Downloads", "history.downloads"); var __swiftExpected5 = "Downloads"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        global::Xunit.Assert.Null(store.display("history.downloads"));
        store.reset("history.downloads");
        ((Action)(() => { var __swiftActual6 = store.display("history.downloads"); var __swiftExpected6 = "⇧⌘J"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = store.tip("Bookmarks", null); var __swiftExpected7 = "Bookmarks"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }

    [global::Xunit.Fact]
    public void testExtensionKeyFallsBackToControlWhenSearchHasCommand()
    {
        var store = new ShortcutStore();
        var raindrop = new KeyCombo("s", shift: true);
        ((Action)(() => { var __swiftActual8 = store.key(@for: "view.sidebar"); var __swiftExpected8 = raindrop; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = store.extensionKey(asking: raindrop); var __swiftExpected9 = new KeyCombo("s", command: false, shift: true, control: true); global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        var free = new KeyCombo("j", command: false, shift: true, option: true);
        ((Action)(() => { var __swiftActual10 = store.extensionKey(asking: free); var __swiftExpected10 = free; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        ((Action)(() => { var __swiftActual11 = store.extensionKey(asking: new KeyCombo(".")); var __swiftExpected11 = new KeyCombo("."); global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        global::Xunit.Assert.Null(store.extensionKey(asking: new KeyCombo("space")));
        global::Xunit.Assert.Null(store.extensionKey(asking: new KeyCombo("space", command: false, control: true)));
        store.assign(new KeyCombo("s", shift: true, option: true), to: "view.sidebar");
        ((Action)(() => { var __swiftActual12 = store.extensionKey(asking: raindrop); var __swiftExpected12 = raindrop; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        store.reset("view.sidebar");
        global::Xunit.Assert.Null(store.extensionKey(asking: new KeyCombo("a")));
        global::Xunit.Assert.Null(store.extensionKey(asking: new KeyCombo("t")));
    }

    [global::Xunit.Fact]
    public void testSpaceKeysCanMoveClearResetAndReload()
    {
        var store = new ShortcutStore();
        var original = new KeyCombo("1", command: false, control: true);
        var replacement = new KeyCombo("1", option: true);
        ((Action)(() => { var __swiftActual13 = store.customCommand(on: original)?.id; var __swiftExpected13 = "spaces.1"; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        store.assign(replacement, to: "spaces.1");
        global::Xunit.Assert.Null(store.customCommand(on: original));
        global::Xunit.Assert.True(store.isFreed(original));
        ((Action)(() => { var __swiftActual14 = new ShortcutStore().customCommand(on: replacement)?.id; var __swiftExpected14 = "spaces.1"; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
        store.clear("spaces.1");
        global::Xunit.Assert.Null(store.key(@for: "spaces.1"));
        global::Xunit.Assert.Null(new ShortcutStore().key(@for: "spaces.1"));
        store.reset("spaces.1");
        ((Action)(() => { var __swiftActual15 = store.customCommand(on: original)?.id; var __swiftExpected15 = "spaces.1"; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
        global::Xunit.Assert.False(store.anyChanged);
    }

    [global::Xunit.Fact]
    public void testConflictsWithSpaceKeysUseExistingReassignmentAndReset()
    {
        var store = new ShortcutStore();
        var original = new KeyCombo("2", command: false, control: true);
        global::Xunit.Assert.False(KeyCombo.isReserved(original));
        global::Xunit.Assert.True(KeyCombo.isReserved(new KeyCombo("2")));
        global::Xunit.Assert.True(KeyCombo.isReserved(new KeyCombo("c")));
        ((Action)(() => { var __swiftActual21 = store.owner(of: original, except: "tabs.next")?.id; var __swiftExpected21 = "spaces.2"; global::Xunit.Assert.Equal(__swiftExpected21, __swiftActual21); }))();
        store.assign(original, to: "tabs.next");
        global::Xunit.Assert.Null(store.key(@for: "spaces.2"));
        ((Action)(() => { var __swiftActual22 = store.customCommand(on: original)?.id; var __swiftExpected22 = "tabs.next"; global::Xunit.Assert.Equal(__swiftExpected22, __swiftActual22); }))();
        ((Action)(() => { var __swiftActual23 = new ShortcutStore().customCommand(on: original)?.id; var __swiftExpected23 = "tabs.next"; global::Xunit.Assert.Equal(__swiftExpected23, __swiftActual23); }))();
        store.reset("spaces.2");
        ((Action)(() => { var __swiftActual24 = store.customCommand(on: original)?.id; var __swiftExpected24 = "spaces.2"; global::Xunit.Assert.Equal(__swiftExpected24, __swiftActual24); }))();
        global::Xunit.Assert.Null(store.key(@for: "tabs.next"));
        ((Action)(() => { var __swiftActual25 = new ShortcutStore().customCommand(on: original)?.id; var __swiftExpected25 = "spaces.2"; global::Xunit.Assert.Equal(__swiftExpected25, __swiftActual25); }))();
        store.resetAll();
        ((Action)(() => { var __swiftActual26 = store.customCommand(on: original)?.id; var __swiftExpected26 = "spaces.2"; global::Xunit.Assert.Equal(__swiftExpected26, __swiftActual26); }))();
        global::Xunit.Assert.Null(Store.settings.data(forKey: "shortcuts"));
    }

    [global::Xunit.Fact]
    public void testCommandArrowsMoveTheCaret()
    {
        global::Xunit.Assert.True(new KeyCombo("left").movesCaret);
        global::Xunit.Assert.True(new KeyCombo("right", shift: true).movesCaret);
        global::Xunit.Assert.True(new KeyCombo("up").movesCaret);
        global::Xunit.Assert.True(new KeyCombo("down", shift: true).movesCaret);
        global::Xunit.Assert.True(new KeyCombo("left", command: false, option: true).movesCaret);
        global::Xunit.Assert.True(new KeyCombo("down", command: false, shift: true, option: true).movesCaret);
        global::Xunit.Assert.False(new KeyCombo("left", control: true).movesCaret);
        global::Xunit.Assert.False(new KeyCombo("left", option: true).movesCaret);
        global::Xunit.Assert.False(new KeyCombo("[").movesCaret);
        global::Xunit.Assert.False(new KeyCombo("t").movesCaret);
        global::Xunit.Assert.False(new KeyCombo("delete").movesCaret);
    }

    private sealed class PasteRecordingEditor : NSTextView
    {
        public long pastes = 0;

        public long plainPastes = 0;
    }
}

private sealed class LinkAction : WKNavigationAction
{
    private readonly Uri url;

    private readonly NSEvent.ModifierFlags flags;

    private readonly WKNavigationType kind;

    private readonly bool download;
}
