// Generated from Tests/SearchTests/DevTools/DevToolsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DevToolsTests
{
    private LocalPageServer server;

    private Browser browser;

    private NSWindow window;

    private PageTab? tab;

    private Uri scratch;

    [global::Xunit.Fact]
    public async Task test1NothingInstalledChangesNothing()
    {
        global::Xunit.Assert.True(packages.installed.isEmpty);
        global::Xunit.Assert.True((packages.primary) is null, "no Developer menu");
        global::Xunit.Assert.True((DevToolsPackages.idle), "nothing loaded");
        var tab = await open("/good");
        global::Xunit.Assert.True(DevToolsPackages.scripts(@for: tab).isEmpty);
        global::Xunit.Assert.False(DevToolsPackages.busy(tab));
        var scripts = tab.web.configuration.userContentController.userScripts.count;
        packages.open("lighthouse", @in: browser);
        tab.web.reload();
        await waitUntil(() => (!tab.web.isLoading));
        ((Action)(() => { var __swiftActual2 = tab.web.configuration.userContentController.userScripts.count; var __swiftExpected2 = scripts; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        global::Xunit.Assert.True(DevToolsPackages.idle);
        global::Xunit.Assert.False(FileManager.@default.fileExists(atPath: DevToolsPackages.folder.path));
    }

    [global::Xunit.Fact]
    public void test1bMemoryDefaultsStayInMemory()
    {
        var store = new DevToolsMemoryDefaults();
        string key = $"devtools.memory.{(Guid.NewGuid().uuidString)}";
        store.set(true, forKey: key);
        store.set(new[] { "a" }, forKey: (key + ".list"));
        store.set(2.5, forKey: (key + ".n"));
        global::Xunit.Assert.True(store.@bool(forKey: key));
        ((Action)(() => { var __swiftActual3 = store.stringArray(forKey: (key + ".list")); var __swiftExpected3 = new[] { "a" }; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = store.@double(forKey: (key + ".n")); var __swiftExpected4 = 2.5; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        global::Xunit.Assert.True((UserDefaults.standard.@object(forKey: key)) is null, "nothing in the app's own settings");
        global::Xunit.Assert.True((Store.settings.@object(forKey: key)) is null, "nothing in the world's settings");
        store.removeObject(forKey: key);
        global::Xunit.Assert.False(store.@bool(forKey: key));
    }
}

private record struct StageProbe(PageTab tab, Browser browser) : View
{
    public PageTab tab { get; init; } = tab;
    public Browser browser { get; init; } = browser;
    public View body
    {
        get
        {
            return new WebStage(page: tab.web).modifier(new DevToolsStage(browser: browser));
        }
    }
}
