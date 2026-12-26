// Generated from Tests/SearchTests/ExtensionSandboxTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionSandboxTests
{
    private Uri root;

    private ExtensionSandbox sandbox;

    private (HTTPURLResponse, Data)? served(string address, Uri? @for)
    {
        return new URL(@string: address).flatMap((__swiftArg1_0) => sandbox.serve(__swiftArg1_0, @for: @for));
    }

    [global::Xunit.Fact]
    public void testNothingElseIsServed()
    {
        global::Xunit.Assert.True((served("chrome-extension-sandbox://abc/page.html", @for: page)) is null, "a page the manifest doesn't list");
        global::Xunit.Assert.True((served("chrome-extension-sandbox://abc/sb.html", @for: new URL(@string: "chrome-extension://other/page.html"))) is null, "another extension's page");
        global::Xunit.Assert.True((served("chrome-extension-sandbox://abc/sb.html", @for: new URL(@string: "https://example.com/"))) is null, "a website");
        global::Xunit.Assert.Null(served("chrome-extension-sandbox://abc/sb.html", @for: null));
        global::Xunit.Assert.True((served("chrome-extension-sandbox://other/sb.html", @for: new URL(@string: "chrome-extension://other/page.html"))) is null, "another extension's files");
        global::Xunit.Assert.Null(served("chrome-extension://abc/sb.html", @for: page));
        foreach (var way in new[] { "/../outside.txt", "/%2e%2e/outside.txt", "/lib/../../outside.txt", "/link.txt", "/missing.js" })
        {
            global::Xunit.Assert.True((served(("chrome-extension-sandbox://abc" + way), @for: page)) is null, way);
        }
    }
}
