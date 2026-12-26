// Generated from Tests/SearchTests/SleepTypedTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SleepTypedTests
{
    private Browser browser;

    private bool? answer;

    [global::Xunit.Fact]
    public void testOnlyGoogleDocsSheetsAndSlidesSaveByThemselves()
    {
        foreach (var yes in new[] { "https://docs.google.com/document/d/abc/edit", "https://docs.google.com/spreadsheets/d/abc/edit#gid=0", "https://docs.google.com/presentation/d/abc/edit", "https://docs.google.com/a/example.com/document/d/abc/edit", "https://docs.google.com/document/u/1/d/abc/edit", "https://DOCS.google.com/document/d/abc" })
        {
            global::Xunit.Assert.True((Browser.savesByItself(new URL(@string: yes))), yes);
        }
        foreach (var no in new[] { "https://docs.google.com/forms/d/abc/viewform", "https://docs.google.com/", "http://docs.google.com/document/d/abc", "https://drive.google.com/document/d/abc", "https://docs.google.com.example/document/d/abc", "https://example.com/document/d/abc" })
        {
            global::Xunit.Assert.False((Browser.savesByItself(new URL(@string: no))), no);
        }
        global::Xunit.Assert.False(Browser.savesByItself(null));
    }

    [global::Xunit.Fact]
    public void testTheSwitchIsALineOfTheSleepRow()
    {
        var line = (SettingsIndex.items.first((__swiftArg1_0) => (__swiftArg1_0.id == "tabs.sleep.selfSaving")) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual2 = line.within; var __swiftExpected2 = "tabs.sleep"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    private async Task<string> sleep(Tab tab)
    {
        return await withCheckedContinuation((c) => browser.sleep(tab, (__swiftArg6_0) => c.resume(returning: __swiftArg6_0)));
    }

    private async Task<Tab> typed(string url)
    {
        var tab = page(url);
        await load(tab);
        await type(@in: tab);
        return tab;
    }
}
