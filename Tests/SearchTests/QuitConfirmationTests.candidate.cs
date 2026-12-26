// Generated from Tests/SearchTests/QuitConfirmationTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class QuitConfirmationTests
{
    private Any? previous;

    [global::Xunit.Fact]
    public void testOffByDefaultAndPreferencePersists()
    {
        Store.settings.removeObject(forKey: Preferences.confirmQuitKey);
        var prefs = new Preferences();
        global::Xunit.Assert.False(prefs.confirmsQuit);
        global::Xunit.Assert.True(Links.shouldQuit());
        prefs.confirmsQuit = true;
        global::Xunit.Assert.True(new Preferences().confirmsQuit);
        prefs.confirmsQuit = false;
        global::Xunit.Assert.True(Links.shouldQuit());
        global::Xunit.Assert.Null(NSApp.modalWindow);
    }

    [global::Xunit.Fact]
    public void testCancelDeclinesQuitAndCanAskAgain()
    {
        global::Xunit.Assert.False(answer("Cancel"));
        global::Xunit.Assert.True(answer("Quit"));
    }

    [global::Xunit.Fact]
    public void testCancelIsTheDefaultAndQuitHasNoKeyEquivalent()
    {
        global::Xunit.Assert.False(answer("Cancel", (__swiftArg1_0) => { ((Action)(() => { var __swiftActual2 = NSApp.modalWindow?.defaultButtonCell?.title; var __swiftExpected2 = "Cancel"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))(); var quit = this.buttons(NSApp.modalWindow?.contentView).first((__swiftArg3_0) => (__swiftArg3_0.title == "Quit")); ((Action)(() => { var __swiftActual4 = quit?.keyEquivalent; var __swiftExpected4 = ""; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))(); }));
    }

    [global::Xunit.Fact]
    public void testAsksWhileDownloadsAreRunningEvenWhenConfirmQuitIsOff()
    {
        Store.settings.set(false, forKey: Preferences.confirmQuitKey);
        global::Xunit.Assert.True(Links.shouldQuit(activeDownloads: 0));
        string singleText = "";
        global::Xunit.Assert.False(answer("Cancel", activeDownloads: 1, () => { singleText = this.labels(NSApp.modalWindow?.contentView).joined(separator: "\n"); ((Action)(() => { var __swiftActual8 = NSApp.modalWindow?.defaultButtonCell?.title; var __swiftExpected8 = "Cancel"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))(); }));
        global::Xunit.Assert.True((singleText.contains("A download is still in progress")), singleText);
        string pluralText = "";
        global::Xunit.Assert.True(answer("Quit", activeDownloads: 3, () => { pluralText = this.labels(NSApp.modalWindow?.contentView).joined(separator: "\n"); }));
        global::Xunit.Assert.True((pluralText.contains("3 downloads are still in progress")), pluralText);
    }

    [global::Xunit.Fact]
    public void testActiveDownloadMessageWinsWhenConfirmQuitIsAlsoOn()
    {
        Store.settings.set(true, forKey: Preferences.confirmQuitKey);
        string text = "";
        global::Xunit.Assert.False(answer("Cancel", activeDownloads: 2, () => { text = this.labels(NSApp.modalWindow?.contentView).joined(separator: "\n"); }));
        global::Xunit.Assert.True((text.contains("2 downloads are still in progress")), text);
    }
}
