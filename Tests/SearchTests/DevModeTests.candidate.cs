// Generated from Tests/SearchTests/DevModeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DevModeTests
{
    [global::Xunit.Fact]
    public void testLocalHosts()
    {
        foreach (var host in new[] { "localhost", "LOCALHOST", "127.0.0.1", "127.1.2.3", "::1", "[::1]", "app.localhost", "shop.test", "0.0.0.0", "localhost." })
        {
            global::Xunit.Assert.True((DevMode.isLocal(host)), host);
        }
        foreach (var host in new[] { "example.com", "localhost.com", "mytest", "test.example.com", "127.0.0.1.example.com", "128.0.0.1", "127.0.0", "127.0.0.256", "10.0.0.1", "testing", "contest" })
        {
            global::Xunit.Assert.False((DevMode.isLocal(host)), host);
        }
    }

    [global::Xunit.Fact]
    public void testShortcutAndSettings()
    {
        var command = Command.named("view.developerMode");
        global::Xunit.Assert.NotNull(command);
        ((Action)(() => { var __swiftActual1 = ShortcutStore.shared.display("view.developerMode"); var __swiftExpected1 = "⌥⇧⌘I"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.NotNull(SettingsIndex.items.first((__swiftArg2_0) => (__swiftArg2_0.id == "developer.local")));
    }
}
