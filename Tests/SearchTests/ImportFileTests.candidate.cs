// Generated from Tests/SearchTests/ImportFileTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

internal static class ImportFileTestsFile
{
    private static Uri makeTemporaryDirectory()
    {
        var directory = FileManager.@default.temporaryDirectory.appendingPathComponent($"search-import-test-{(Guid.NewGuid().uuidString)}", isDirectory: true);
        FileManager.@default.createDirectory(at: directory, withIntermediateDirectories: true);
        return directory;
    }
    private static (Chromium.Source, Uri) makeChromiumSource(string name)
    {
        string folder = $"SearchTests/{(Guid.NewGuid().uuidString)}";
        var root = Chromium.@base.appendingPathComponent(folder, isDirectory: true);
        FileManager.@default.createDirectory(at: root, withIntermediateDirectories: true);
        return (new Chromium.Source(name: name, folder: folder, service: "Test Safe Storage", account: "Test", app: "Test.app"), root);
    }
    private static Uri makeProfile(string name, Uri under)
    {
        var profile = under.appendingPathComponent(name, isDirectory: true);
        FileManager.@default.createDirectory(at: profile, withIntermediateDirectories: true);
        return profile;
    }
    private static void runDitto(List<string> arguments)
    {
        var process = new Process();
        process.executableURL = new URL(fileURLWithPath: "/usr/bin/ditto");
        process.arguments = arguments;
        process.standardOutput = FileHandle.nullDevice;
        process.standardError = FileHandle.nullDevice;
        process.run();
        process.waitUntilExit();
        ((Action)(() => { var __swiftActual1 = process.terminationStatus; var __swiftExpected1 = 0; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }
}
