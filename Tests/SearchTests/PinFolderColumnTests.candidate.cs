// Generated from Tests/SearchTests/PinFolderColumnTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinFolderColumnTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<NSWindow> windows = new List<NSWindow> {  };

    private Action? restorePreferences;

    private NSApplication.ActivationPolicy? activationPolicy;

    private List<Search.Tab> made = new List<Search.Tab> {  };

    [global::Xunit.Fact]
    public void testAPinNeverLookedAtStaysSoInTheSession()
    {
        var entry = new Session.Entry(url: "https://one.example/", title: "one", pin: "O", name: null, home: null, unseen: true);
        var data = new JSONEncoder().encode(entry);
        ((Action)(() => { var __swiftActual2 = new JSONDecoder().decode(Session.Entry.self, from: data).unseen; var __swiftExpected2 = true; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        var plain = new JSONEncoder().encode(new Session.Entry(url: "https://two.example/", title: "two", pin: null, name: null, home: null));
        global::Xunit.Assert.False((new String(decoding: plain, @as: UTF8.self).contains("unseen")), "not written for any other tab");
        string old = "{\"url\":\"https://three.example/\",\"title\":\"three\",\"pin\":\"T\",\"touched\":0}";
        global::Xunit.Assert.Null(new JSONDecoder().decode(Session.Entry.self, from: new Data(old.utf8)).unseen);
        var tab = new Search.Tab();
        tab.touch(at: new Date(timeIntervalSinceReferenceDate: 0), looked: false);
        global::Xunit.Assert.False((tab.looked), "a time kept for a pin never looked at is no look");
        tab.touch(at: new Date(timeIntervalSinceReferenceDate: 60));
        global::Xunit.Assert.True(tab.looked);
    }
}
