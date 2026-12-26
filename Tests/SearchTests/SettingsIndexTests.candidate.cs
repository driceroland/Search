// Generated from Tests/SearchTests/SettingsIndexTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SettingsIndexTests
{
    [global::Xunit.Fact]
    public void testMarkdownPreviewsDefaultOnAndRespectSavedChoices()
    {
        fresh((__swiftArg2_0) => { var prefs = new Preferences(); global::Xunit.Assert.True(prefs.localMarkdown); global::Xunit.Assert.Null(Store.settings.@object(forKey: "markdown.local")); global::Xunit.Assert.True(SettingsIndex.find("markdown").contains((__swiftArg3_0) => (__swiftArg3_0.id == "markdown.local"))); prefs.localMarkdown = false; global::Xunit.Assert.False(new Preferences().localMarkdown); prefs.localMarkdown = true; global::Xunit.Assert.True(new Preferences().localMarkdown); });
    }

    [global::Xunit.Fact]
    public void testMessageCodesDefaultOffAndRememberAnExplicitChoice()
    {
        fresh((__swiftArg4_0) => { var prefs = new Preferences(); global::Xunit.Assert.False(prefs.offersMessageCodes); global::Xunit.Assert.Null(Store.settings.@object(forKey: "passwords.messages")); foreach (var term in new[] { "SMS", "iMessage", "OTP" }) {     global::Xunit.Assert.True((SettingsIndex.find(term).contains((__swiftArg5_0) => (__swiftArg5_0.id == "passwords.messages"))), term); } prefs.offersMessageCodes = true; global::Xunit.Assert.True(new Preferences().offersMessageCodes); prefs.offersMessageCodes = false; global::Xunit.Assert.False(new Preferences().offersMessageCodes); });
    }

    [global::Xunit.Fact]
    public void testClosingGroupedTabsIsFindableAndOptIn()
    {
        string key = "tabs.closeGroupedTabs";
        var row = (SettingsIndex.item(key) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual6 = row.group; var __swiftExpected6 = "closing"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        global::Xunit.Assert.True(row.advanced);
        ((Action)(() => { var __swiftActual7 = row.within; var __swiftExpected7 = "tabs.closeShortcut"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        foreach (var words in new[] { "cmd w", "tab groups", "put away", "gray tab" })
        {
            global::Xunit.Assert.True((SettingsIndex.find(words).contains((__swiftArg8_0) => (__swiftArg8_0.id == key))), words);
        }
        fresh(() => { var prefs = new Preferences(); global::Xunit.Assert.False(prefs.closesGroupedTabs); global::Xunit.Assert.Null(Store.settings.@object(forKey: key)); prefs.closesGroupedTabs = true; global::Xunit.Assert.True(new Preferences().closesGroupedTabs); prefs.closesGroupedTabs = false; global::Xunit.Assert.False(new Preferences().closesGroupedTabs); });
    }

    [global::Xunit.Fact]
    public void testFolderColorIsFindableWithEitherSpelling()
    {
        foreach (var query in new[] { "folder color", "folder colour" })
        {
            global::Xunit.Assert.True((SettingsIndex.find(query).contains((__swiftArg10_0) => (__swiftArg10_0.id == "pins.folders"))), query);
        }
    }

    [global::Xunit.Fact]
    public void testFullURLSettingIsFindableByAddressAndProtocol()
    {
        var row = SettingsIndex.item("address.shown");
        ((Action)(() => { var __swiftActual15 = row?.title; var __swiftExpected15 = "Always show the address bar"; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
        ((Action)(() => { var __swiftActual16 = row?.group; var __swiftExpected16 = "window"; global::Xunit.Assert.Equal(__swiftExpected16, __swiftActual16); }))();
        foreach (var word in new[] { "full URL", "address bar", "HTTPS", "protocol" })
        {
            global::Xunit.Assert.True((SettingsIndex.find(word).contains((__swiftArg17_0) => (__swiftArg17_0.id == "address.shown"))), word);
        }
    }

    [global::Xunit.Fact]
    public void testMissionControlForPeeksIsFindableAndOptIn()
    {
        string key = "links.peek.mission";
        var row = (SettingsIndex.item(key) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual18 = row.group; var __swiftExpected18 = "mouse"; global::Xunit.Assert.Equal(__swiftExpected18, __swiftActual18); }))();
        global::Xunit.Assert.True(row.advanced);
        ((Action)(() => { var __swiftActual19 = row.within; var __swiftExpected19 = "peek.split"; global::Xunit.Assert.Equal(__swiftExpected19, __swiftActual19); }))();
        foreach (var words in new[] { "mission control", "every peek", "grid", "overview" })
        {
            global::Xunit.Assert.True((SettingsIndex.find(words).contains((__swiftArg20_0) => (__swiftArg20_0.id == key))), words);
        }
        fresh(() => { var prefs = new Preferences(); global::Xunit.Assert.False(prefs.peekMissionControl); global::Xunit.Assert.Null(Store.settings.@object(forKey: key)); prefs.peekMissionControl = true; global::Xunit.Assert.True(new Preferences().peekMissionControl); prefs.peekMissionControl = false; global::Xunit.Assert.False(new Preferences().peekMissionControl); });
    }

    [global::Xunit.Fact]
    public void testCenterFindMatchesSetting()
    {
        var row = SettingsIndex.item("find.center");
        ((Action)(() => { var __swiftActual22 = row?.group; var __swiftExpected22 = "pages"; global::Xunit.Assert.Equal(__swiftExpected22, __swiftActual22); }))();
        ((Action)(() => { var __swiftActual23 = row?.advanced; var __swiftExpected23 = true; global::Xunit.Assert.Equal(__swiftExpected23, __swiftActual23); }))();
        ((Action)(() => { var __swiftActual24 = row?.keys; var __swiftExpected24 = new[] { "find.center" }; global::Xunit.Assert.Equal(__swiftExpected24, __swiftActual24); }))();
        global::Xunit.Assert.True(SettingsIndex.find("cmd f").contains((__swiftArg25_0) => (__swiftArg25_0.id == "find.center")));
        fresh(() => { var prefs = new Preferences(); global::Xunit.Assert.False(prefs.findCenters); prefs.findCenters = true; global::Xunit.Assert.True(new Preferences().findCenters); prefs.findCenters = false; global::Xunit.Assert.False(new Preferences().findCenters); });
    }

    [global::Xunit.Fact]
    public void testLoadingLineOffUnlessTurnedOn()
    {
        fresh(() => { global::Xunit.Assert.False(new Preferences().showsLoadingLine); global::Xunit.Assert.True((Store.settings.@object(forKey: "fold.loadingLine")) is null, "nothing written for the default"); Store.settings.set(false, forKey: "fold.loadingLine"); global::Xunit.Assert.False(new Preferences().showsLoadingLine); Store.settings.set(true, forKey: "fold.loadingLine"); global::Xunit.Assert.True((new Preferences().showsLoadingLine), "turned on by hand, it stays on"); });
    }

    [global::Xunit.Fact]
    public void testFullScreenCardSearchNamesBothRequirements()
    {
        var row = (SettingsIndex.find("full screen").first((__swiftArg36_0) => (__swiftArg36_0.id == "layout.cardsFullScreen")) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        fresh(() => { var prefs = new Preferences(); prefs.sidebar = true; prefs.cards = false; global::Xunit.Assert.False(SettingsIndex.applies(row, prefs)); ((Action)(() => { var __swiftActual38 = SettingsIndex.needs(row, prefs); var __swiftExpected38 = "Only with the tabs down a side and The page as a card on"; global::Xunit.Assert.Equal(__swiftExpected38, __swiftActual38); }))(); prefs.cards = true; global::Xunit.Assert.True(SettingsIndex.applies(row, prefs)); prefs.sidebar = false; global::Xunit.Assert.False(SettingsIndex.applies(row, prefs)); });
    }

    [global::Xunit.Fact]
    public void testInWindowFullScreenIsFindableAndOffByDefault()
    {
        var key = InWindowFullScreen.key;
        var saved = Store.settings.@object(forKey: key);
        try
        {
            Store.settings.removeObject(forKey: key);
            var prefs = new Preferences();
            global::Xunit.Assert.False(prefs.fullScreenInWindow);
            var row = SettingsIndex.find("in-window fullscreen").first((__swiftArg39_0) => (__swiftArg39_0.id == key));
            ((Action)(() => { var __swiftActual40 = row?.within; var __swiftExpected40 = "fullscreen.extras"; global::Xunit.Assert.Equal(__swiftExpected40, __swiftActual40); }))();
            ((Action)(() => { var __swiftActual41 = row?.advanced; var __swiftExpected41 = true; global::Xunit.Assert.Equal(__swiftExpected41, __swiftActual41); }))();
            global::Xunit.Assert.True(SettingsIndex.apply(key, true, to: prefs));
            global::Xunit.Assert.True(new Preferences().fullScreenInWindow);
            global::Xunit.Assert.True(SettingsIndex.apply(key, false, to: prefs));
            global::Xunit.Assert.False(new Preferences().fullScreenInWindow);
        }
        finally
        {
            Store.settings.set(saved, forKey: key);
            InWindowFullScreen.updatePages();
        }
    }

    [global::Xunit.Fact]
    public void testApplePasswordsDetailNamesTheFillInSignInsSetting()
    {
        var apple = (SettingsIndex.item("passwords.apple") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        var fill = (SettingsIndex.item("passwords.fill") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        global::Xunit.Assert.True((apple.detail.contains(fill.title)), "the row should name the setting that controls suggestions");
    }

    [global::Xunit.Fact]
    public void testTabMemoryOffUnlessTurnedOn()
    {
        fresh((__swiftArg46_0) => { global::Xunit.Assert.False(new Preferences().showsTabMemory); global::Xunit.Assert.True((Store.settings.@object(forKey: "tabs.memory")) is null, "nothing written for the default"); Store.settings.set(false, forKey: "tabs.memory"); global::Xunit.Assert.False(new Preferences().showsTabMemory); Store.settings.set(true, forKey: "tabs.memory"); global::Xunit.Assert.True((new Preferences().showsTabMemory), "turned on by hand, it stays on"); foreach (var word in new[] { "tab memory", "memory on hover", "ram" }) {     global::Xunit.Assert.True((SettingsIndex.find(word).contains((__swiftArg47_0) => (__swiftArg47_0.id == "tabs.memory"))), word); } });
    }

    [global::Xunit.Fact]
    public void testPullRequestStatusIsOptInAndFindable()
    {
        fresh((__swiftArg48_0) => { string key = "tabs.pullRequestStatus"; var prefs = new Preferences(); global::Xunit.Assert.False(prefs.showsPullRequestStatus); global::Xunit.Assert.Null(Store.settings.@object(forKey: key)); global::Xunit.Assert.True(SettingsIndex.find("GitHub PR").contains((__swiftArg49_0) => (__swiftArg49_0.id == key))); global::Xunit.Assert.True(SettingsIndex.apply(key, true, to: prefs)); global::Xunit.Assert.True(new Preferences().showsPullRequestStatus); });
    }

    [global::Xunit.Fact]
    public void testPinColoursOffUnlessTurnedOn()
    {
        fresh((__swiftArg50_0) => { global::Xunit.Assert.False(new Preferences().pinColours); global::Xunit.Assert.True((Store.settings.@object(forKey: "pins.colours")) is null, "nothing written for the default"); Store.settings.set(true, forKey: "pins.colours"); global::Xunit.Assert.True((new Preferences().pinColours), "turned on by hand, it stays on"); foreach (var word in new[] { "arc", "border", "ring", "dim" }) {     global::Xunit.Assert.True((SettingsIndex.find(word).contains((__swiftArg51_0) => (__swiftArg51_0.id == "pins.colours"))), word); } });
    }

    [global::Xunit.Fact]
    public void testDownloadSpeedIsOptInAndFindable()
    {
        var saved = Store.settings.@object(forKey: "downloads.speed");
        try
        {
            Store.settings.removeObject(forKey: "downloads.speed");
            var prefs = new Preferences();
            global::Xunit.Assert.False(prefs.showsDownloadSpeed);
            global::Xunit.Assert.True(SettingsIndex.find("download speed").contains((__swiftArg82_0) => (__swiftArg82_0.id == "downloads.speed")));
            global::Xunit.Assert.True(SettingsIndex.apply("downloads.speed", true, to: prefs));
            global::Xunit.Assert.True(prefs.showsDownloadSpeed);
            global::Xunit.Assert.True(new Preferences().showsDownloadSpeed);
        }
        finally
        {
            Store.settings.set(saved, forKey: "downloads.speed");
        }
    }

    [global::Xunit.Fact]
    public void testSpacesAreFoundByReorderOrArrange()
    {
        foreach (var words in new[] { "reorder", "order", "arrange" })
        {
            global::Xunit.Assert.True((SettingsIndex.find(words).contains((__swiftArg86_0) => (__swiftArg86_0.id == "spaces"))), words);
        }
    }

    [global::Xunit.Fact]
    public void testProfilesAreFoundByDeleteRenameOrManage()
    {
        foreach (var words in new[] { "delete profile", "remove profile", "rename profile", "manage profiles" })
        {
            global::Xunit.Assert.True((SettingsIndex.find(words).contains((__swiftArg87_0) => (__swiftArg87_0.id == "profiles"))), words);
        }
    }
}
