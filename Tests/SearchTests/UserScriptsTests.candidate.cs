// Generated from Tests/SearchTests/UserScriptsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class UserScriptsTests
{
    private Uri tempDir;

    [global::Xunit.Fact]
    public void testTrailingSlashIsPartOfTheMatch()
    {
        var docsPage = (new URL(@string: "https://example.com/docs/") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual5 = UserScriptPattern.normalized(docsPage); var __swiftExpected5 = "https://example.com/docs/"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        var docs = (UserScriptPattern.match("https://example.com/docs/*") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        global::Xunit.Assert.True(docs.matches((UserScriptPattern.normalized(docsPage) ?? "")));
        var origin = (new URL(@string: "https://example.com") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual6 = UserScriptPattern.normalized(origin); var __swiftExpected6 = "https://example.com/"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        string source = "// ==UserScript==\n// @match   https://example.com/*\n// @exclude https://example.com/admin/*\n// ==/UserScript==\nconsole.log('ok');";
        var script = new UserScript(id: "admin.js", @file: tempDir.appendingPathComponent("admin.js"), header: UserScript.parseHeader(from: source), source: source);
        global::Xunit.Assert.False((script.matches(new URL(@string: "https://example.com/admin/"))), "excluded trailing-slash page");
        global::Xunit.Assert.True(script.matches(new URL(@string: "https://example.com/")));
    }

    [global::Xunit.Fact]
    public void testPreferenceOffByDefaultAndFindableInSettings()
    {
        string key = "sites.scripts";
        var saved = Store.settings.@object(forKey: key);
        var savedOn = UserScripts.shared.on;
        try
        {
            Store.settings.removeObject(forKey: key);
            var prefs = new Preferences();
            global::Xunit.Assert.False(prefs.userScripts);
            global::Xunit.Assert.False(UserScripts.shared.on);
            global::Xunit.Assert.True((Store.settings.@object(forKey: key)) is null, "nothing written until turned on");
            var row = SettingsIndex.item(key);
            ((Action)(() => { var __swiftActual7 = row?.keys; var __swiftExpected7 = new[] { key }; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
            ((Action)(() => { var __swiftActual8 = row?.within; var __swiftExpected8 = "pages.extras"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
            ((Action)(() => { var __swiftActual9 = row?.advanced; var __swiftExpected9 = true; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
            ((Action)(() => { var __swiftActual10 = row?.group; var __swiftExpected10 = "pages"; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
            foreach (var word in new[] { "userscript", "greasemonkey", "tampermonkey", "page scripts" })
            {
                global::Xunit.Assert.True((SettingsIndex.find(word).contains((__swiftArg11_0) => (__swiftArg11_0.id == key))), word);
            }
            global::Xunit.Assert.True(SettingsIndex.apply(key, true, to: prefs));
            global::Xunit.Assert.True(prefs.userScripts);
            global::Xunit.Assert.True(UserScripts.shared.on);
            global::Xunit.Assert.True(new Preferences().userScripts);
        }
        finally
        {
            Store.settings.set(saved, forKey: key);
            UserScripts.shared.on = savedOn;
        }
    }
}
