// Generated from Tests/SearchTests/ExtensionProxyTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionProxyTests
{
    [global::Xunit.Fact]
    public void testOneInstalledLaterMayTakeTheProxyOver()
    {
        var order = new[] { "tailchrome", "nordvpn" };
        global::Xunit.Assert.False(ExtensionShims.heldAbove("nordvpn", by: "tailchrome", order: order));
        global::Xunit.Assert.True(ExtensionShims.heldAbove("tailchrome", by: "nordvpn", order: order));
        global::Xunit.Assert.False(ExtensionShims.heldAbove("a", by: "a", order: new[] { "a" }));
        global::Xunit.Assert.False(ExtensionShims.heldAbove("a", by: null, order: new[] { "a" }));
    }

    private async Task<ushort> start(ExtensionProxyRelay relay)
    {
        ushort? port = await withCheckedContinuation((done) => relay.start((__swiftArg7_0) => done.resume(returning: __swiftArg7_0)));
        return (port ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
    }

    private string signIn(ExtensionProxyRelay relay, bool @private = false)
    {
        return (new ProxyCredentials(username: ExtensionProxyRelay.username, password: (@private ? relay.privateSecret : relay.secret)).header + "\r\n");
    }

    [global::Xunit.Fact]
    public void testAbsoluteForm()
    {
        var made = (ExtensionProxyRelay.absolute(new Data("HEAD / HTTP/1.1\r\nHost: tailchrome-proxy-auth.invalid\r\nConnection: keep-alive\r\n\r\n".utf8), host: "tailchrome-proxy-auth.invalid", port: 80) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual10 = new String(decoding: made, @as: UTF8.self); var __swiftExpected10 = ("HEAD http://tailchrome-proxy-auth.invalid/ HTTP/1.1\r\nHost: tailchrome-proxy-auth.invalid\r\n" + "Connection: close\r\n\r\n"); global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        var socket = (ExtensionProxyRelay.absolute(new Data("GET /ws HTTP/1.1\r\nHost: h:8080\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n".utf8), host: "h", port: 8080) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        global::Xunit.Assert.True(new String(decoding: socket, @as: UTF8.self).hasPrefix("GET http://h:8080/ws HTTP/1.1\r\n"));
        global::Xunit.Assert.True((new String(decoding: socket, @as: UTF8.self).contains("Connection: Upgrade")), "an upgrade keeps its connection");
        global::Xunit.Assert.NotNull(ExtensionProxyRelay.absolute(new Data("GET http://H/a HTTP/1.1\r\n\r\n".utf8), host: "h", port: 80));
        global::Xunit.Assert.Null(ExtensionProxyRelay.absolute(new Data("GET http://other/ HTTP/1.1\r\n\r\n".utf8), host: "h", port: 80));
        global::Xunit.Assert.Null(ExtensionProxyRelay.absolute(new Data("GET http://h:81/ HTTP/1.1\r\n\r\n".utf8), host: "h", port: 80));
        global::Xunit.Assert.Null(ExtensionProxyRelay.absolute(new Data("GET / HTTP/2\r\n\r\n".utf8), host: "h", port: 80));
        global::Xunit.Assert.Null(ExtensionProxyRelay.absolute(new Data("GET * HTTP/1.1\r\n\r\n".utf8), host: "h", port: 80));
    }

    [global::Xunit.Fact]
    public void testTheSignInGoesOnAPlainRequest()
    {
        var made = (ExtensionProxyRelay.absolute(new Data("HEAD / HTTP/1.1\r\nHost: h\r\n\r\n".utf8), host: "h", port: 80, credentials: new ProxyCredentials(username: "u", password: "p")) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual11 = new String(decoding: made, @as: UTF8.self); var __swiftExpected11 = "HEAD http://h/ HTTP/1.1\r\nHost: h\r\nConnection: close\r\nProxy-Authorization: Basic dTpw\r\n\r\n"; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        global::Xunit.Assert.True(ExtensionProxyRelay.whole(new Data("POST / HTTP/1.1\r\nContent-Length: 3\r\n\r\n".utf8), new Data("abc".utf8)));
        global::Xunit.Assert.False(ExtensionProxyRelay.whole(new Data("POST / HTTP/1.1\r\nContent-Length: 9\r\n\r\n".utf8), new Data("abc".utf8)));
        global::Xunit.Assert.False(ExtensionProxyRelay.whole(new Data("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n".utf8), new Data()));
    }

    [global::Xunit.Fact]
    public void testAProxyIsFollowedOnlyOnceItWasAllowed()
    {
        var before = new Installed(id: "a", name: "A", version: "1", enabled: true, fromStore: true, permissions: new[] { "proxy", "site:<all_urls>" });
        var after = new Installed(id: "b", name: "B", version: "1", enabled: true, fromStore: true, permissions: new[] { "proxy", "search:proxy" });
        global::Xunit.Assert.False(BrowserProxy.allowed(before));
        global::Xunit.Assert.True(BrowserProxy.allowed(after));
    }

    [global::Xunit.Fact]
    public void testANoIsKeptUntilTheExtensionIsRemoved()
    {
        var defaults = (new UserDefaults(suiteName: $"proxy-declined-{(Guid.NewGuid().uuidString)}") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        global::Xunit.Assert.False(BrowserProxy.declined("a", @in: defaults));
        BrowserProxy.decline("a", @in: defaults);
        BrowserProxy.decline("a", @in: defaults);
        global::Xunit.Assert.True(BrowserProxy.declined("a", @in: defaults));
        global::Xunit.Assert.False(BrowserProxy.declined("b", @in: defaults));
        BrowserProxy.forgetDeclined("a", @in: defaults);
        global::Xunit.Assert.False(BrowserProxy.declined("a", @in: defaults));
        global::Xunit.Assert.Null(defaults.stringArray(forKey: "extensions.proxy.declined"));
    }

    [global::Xunit.Fact]
    public void testTheSecretIsComparedWhole()
    {
        global::Xunit.Assert.True(ExtensionProxyRelay.same("abc", "abc"));
        global::Xunit.Assert.False(ExtensionProxyRelay.same("abc", "abd"));
        global::Xunit.Assert.False(ExtensionProxyRelay.same("abc", "abcd"));
    }
}
