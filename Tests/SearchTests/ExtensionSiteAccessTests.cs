using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ExtensionSiteAccessTests
{
    [Fact]
    public void SeparatesHostDeclarationsFromRequestedAndOptionalApis()
    {
        var access = Parse("""
            {
              "permissions": ["activeTab", "nativeMessaging", "tabs", "https://required.test/*", "tabs", false],
              "optional_permissions": ["downloads", "http://optional.test/*", "", 42],
              "host_permissions": ["https://required.test/*", "file:///*", "<all_urls>"],
              "optional_host_permissions": ["http://optional.test/*", "https://*.other.test/*"],
              "web_accessible_resources": [{"matches":["https://listing.test/*"], "resources":["image.png"]}],
              "externally_connectable": {"matches":["https://sender.test/*"]}
            }
            """);

        Assert.Equal(["https://required.test/*", "file:///*", "<all_urls>"], access.RequiredHosts);
        Assert.Equal(["http://optional.test/*", "https://*.other.test/*"], access.OptionalHosts);
        Assert.Equal(["activeTab", "nativeMessaging", "tabs"], access.RequiredApis);
        Assert.Equal(["downloads"], access.OptionalApis);
        Assert.Empty(access.ContentScripts);
    }

    [Fact]
    public void KeepsContentScriptRulesTogether()
    {
        var access = Parse("""
            {"content_scripts":[
              {"matches":["https://first.test/*", "https://first.test/*"],
               "exclude_matches":["https://first.test/internal/*"],
               "include_globs":["*/public/*"], "exclude_globs":["*preview*"], "js":["one.js"]},
              {"matches":["https://second.test/*"], "js":["two.js"]},
              {"matches":[null]}, true]}
            """);

        Assert.Collection(access.ContentScripts,
            script =>
            {
                Assert.Equal(["https://first.test/*"], script.Matches);
                Assert.Equal(["https://first.test/internal/*"], script.ExcludeMatches);
                Assert.Equal(["*/public/*"], script.IncludeGlobs);
                Assert.Equal(["*preview*"], script.ExcludeGlobs);
            },
            script =>
            {
                Assert.Equal(["https://second.test/*"], script.Matches);
                Assert.Empty(script.ExcludeMatches);
            });
    }

    [Fact]
    public void OlderEntriesRemainUnknownAndNewDeclarationsSurvivePersistence()
    {
        const string saved = """{"Name":"Fixture","Popup":null,"Panel":null,"Options":null,"Pinned":true,"Enabled":false}""";
        var older = JsonSerializer.Deserialize<ExtensionEntry>(saved)!;
        Assert.Null(older.SiteAccess);
        Assert.True(older.Pinned);
        Assert.False(older.Enabled);

        var empty = ExtensionEntry.Read("Fixture", "{}");
        Assert.Empty(Assert.IsType<ExtensionSiteAccess>(empty.SiteAccess).RequiredHosts);

        var loaded = ExtensionEntry.Read("Fixture", """
            {"action":{"default_popup":"popup.html"}, "optional_permissions":["nativeMessaging"],
             "host_permissions":["https://example.test/*"], "content_scripts":[{"matches":["http://127.0.0.1/*"]}]}
            """);
        var restored = JsonSerializer.Deserialize<ExtensionEntry>(JsonSerializer.Serialize(loaded))!;
        Assert.Equal("popup.html", restored.Popup);
        var manifest = Assert.IsType<ExtensionSiteAccess>(restored.SiteAccess);
        Assert.Equal(["nativeMessaging"], manifest.OptionalApis);
        Assert.Equal(["https://example.test/*"], manifest.RequiredHosts);
        Assert.Equal(["http://127.0.0.1/*"], Assert.Single(manifest.ContentScripts).Matches);
    }

    internal static ExtensionSiteAccess Parse(string manifest)
    {
        using var json = JsonDocument.Parse(manifest);
        return Assert.IsType<ExtensionSiteAccess>(ExtensionSiteAccess.Read(json.RootElement));
    }
}
