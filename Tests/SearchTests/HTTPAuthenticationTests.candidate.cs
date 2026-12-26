// Generated from Tests/SearchTests/HTTPAuthenticationTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HTTPAuthenticationTests
{
    private URLProtectionSpace protection(string host = "auth.example", long port = 443, string scheme = "https", string? realm = "Members", string method = NSURLAuthenticationMethodHTTPBasic)
    {
        return new URLProtectionSpace(host: host, port: port, protocol: scheme, realm: realm, authenticationMethod: method);
    }

    private HTTPAuthSpace space(URLProtectionSpace? protection = null)
    {
        return (new HTTPAuthSpace((protection ?? this.protection())) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
    }

    private WKWebView page(Browser @in, WKWebsiteDataStore store = new WKWebsiteDataStore(forIdentifier: Guid.NewGuid()))
    {
        var config = new WKWebViewConfiguration();
        config.websiteDataStore = store;
        var tab = new Tab(configuration: config);
        @in.insert(tab, at: @in.tabs.count);
        @in.activeID = tab.id;
        var web = tab.web;
        web.navigationDelegate = @in;
        return web;
    }

    private bool saveHTTP(HTTPAuthCredential credential, HTTPAuthSpace @for)
    {
        return Vault.save(host: @for.host, user: credential.user, password: credential.password, used: DateTimeOffset.UtcNow, http: @for);
    }

    [global::Xunit.Fact]
    public void testRememberPersistsAndFillsWithFormSavingDisabled()
    {
        var key = space();
        var credential = new HTTPAuthCredential(user: "ada", password: new String(repeating: "long-password-", count: 320));
        var prefs = Shared.prefs;
        var was = prefs.savesPasswords;
        try
        {
            prefs.savesPasswords = false;
            global::Xunit.Assert.True(HTTPAuthentication.submit(credential, @for: key, remember: true));
            ((Action)(() => { var __swiftActual3 = Vault.httpCredential(@for: key); var __swiftExpected3 = credential; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
            ((Action)(() => { var __swiftActual5 = Vault.all().first(where: (__swiftArg4_0) => (__swiftArg4_0.http == key))?.user; var __swiftExpected5 = "ada"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
            global::Xunit.Assert.False(Vault.kept(@for: key.host).contains((__swiftArg6_0) => (__swiftArg6_0.user == credential.user)));
        }
        finally
        {
            prefs.savesPasswords = was;
            Vault.forgetHTTP(key);
        }
    }

    [global::Xunit.Fact]
    public void testRememberedHTTPPasswordCanBeUpdated()
    {
        var key = space();
        var credential = new HTTPAuthCredential(user: "ada", password: "old");
        try
        {
            global::Xunit.Assert.True(saveHTTP(credential, @for: key));
            ((Action)(() => { var __swiftActual9 = Vault.httpCredential(@for: key); var __swiftExpected9 = credential; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
            var replacement = new HTTPAuthCredential(user: "ada", password: "new");
            global::Xunit.Assert.True(HTTPAuthentication.submit(replacement, @for: key, remember: true));
            ((Action)(() => { var __swiftActual10 = Vault.httpCredential(@for: key); var __swiftExpected10 = replacement; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        }
        finally
        {
            Vault.forgetHTTP(key);
        }
    }

    [global::Xunit.Fact]
    public void testMostRecentlyRememberedHTTPAccountIsSelected()
    {
        var key = space();
        try
        {
            global::Xunit.Assert.True(Vault.save(host: key.host, user: "ada", password: "first-fixture", used: new Date(timeIntervalSince1970: 100), http: key));
            global::Xunit.Assert.True(Vault.save(host: key.host, user: "grace", password: "latest-fixture", used: new Date(timeIntervalSince1970: 200), http: key));
            ((Action)(() => { var __swiftActual11 = Vault.httpCredential(@for: key)?.user; var __swiftExpected11 = "grace"; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
            global::Xunit.Assert.True(Vault.forget((Vault.kept(forHTTP: key).first ?? throw new global::Xunit.Sdk.XunitException("Expected a value."))));
            ((Action)(() => { var __swiftActual12 = Vault.httpCredential(@for: key)?.user; var __swiftExpected12 = "ada"; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        }
        finally
        {
            Vault.forgetHTTP(key);
        }
    }

    [global::Xunit.Fact]
    public void testUncheckingRememberAfterChangingTheNameForgetsTheRememberedSignIn()
    {
        var key = space();
        try
        {
            global::Xunit.Assert.True(HTTPAuthentication.submit(new HTTPAuthCredential(user: "ada", password: "fixture-password"), @for: key, remember: true));
            var typed = new HTTPAuthCredential(user: "grace", password: "other-fixture");
            global::Xunit.Assert.True(HTTPAuthentication.submit(typed, @for: key, remember: false, remembered: "ada"));
            global::Xunit.Assert.True(Vault.kept(forHTTP: key).isEmpty);
        }
        finally
        {
            Vault.forgetHTTP(key);
        }
    }

    private async Task wait(Func<bool> condition)
    {
        var deadline = DateTimeOffset.UtcNow.addingTimeInterval(15);
        while ((!condition)() && (DateTimeOffset.UtcNow < deadline))
        {
            await Task.sleep(nanoseconds: 20_000_000);
        }
        global::Xunit.Assert.True((condition()), "WebKit did not reach the expected authentication state");
    }
}
