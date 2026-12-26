// Generated from Tests/SearchTests/BrowserDiscoveryTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class BrowserDiscoveryTests
{
    [global::Xunit.Fact]
    public void testChosenFolderIsIgnoredByTestRunsAndNeverPersisted()
    {
        var source = new Chromium.Source(name: $"Fixture-{(Guid.NewGuid().uuidString)}", folder: "Fixture", service: "", account: "", app: "");
        var selected = FileManager.@default.temporaryDirectory.appendingPathComponent("other-browser");
        Chromium.useForSession(selected, @for: source);
        global::Xunit.Assert.True(Store.testing);
        global::Xunit.Assert.Null(Chromium.chosenRoot(@for: source.name));
        ((Action)(() => { var __swiftActual1 = source.root; var __swiftExpected1 = Chromium.@base.appendingPathComponent(source.folder, isDirectory: true); global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.Null(Store.settings.@string(forKey: $"import.folder.{(source.name)}"));
    }
}
