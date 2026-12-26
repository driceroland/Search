// Generated from Tests/SearchTests/UnpackedIDTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class UnpackedIDTests
{
    private Uri root;

    private Uri folder(string name, Dictionary<string, Any> manifest)
    {
        var url = root.appendingPathComponent(name, isDirectory: true);
        FileManager.@default.createDirectory(at: url, withIntermediateDirectories: true);
        JSONSerialization.data(withJSONObject: manifest).write(to: url.appendingPathComponent("manifest.json"));
        return url;
    }

    private readonly string key = "AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyAhIiMkJSYnKCkqKywtLi8wMTIzNDU2Nzg5Ojs8PT4/QEFCQ0RFRkdISUpLTE1OT1BRUlNUVVZXWFlaW1xdXl9gYWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXp7fH1+f4CBgoOEhYaHiImKi4yNjo+QkZKTlJWWl5iZmpucnZ6foKGi";

    private readonly string keyID = "gmamnbkpnmopddmcggdjbipgakiejpfc";

    [global::Xunit.Fact]
    public void testTheIdComesFromThePath()
    {
        string path = "/Applications/StopTheMadness Pro.app/Contents/MacOS/StopTheMadness Chrome.app/Contents/Resources/chromium";
        ((Action)(() => { var __swiftActual1 = Crx.unpackedID(@for: new URL(fileURLWithPath: path, isDirectory: true)); var __swiftExpected1 = "paflpghjhdjaeapkeiophohkhagfcjih"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
    }
}
