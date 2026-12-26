using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ExtensionPagesTests
{
    private const string Id = "abcdefghijklmnopabcdefghijklmnop";

    [Fact]
    public void ExtensionPagesMustBelongToTheirOwnWebViewOrigin()
    {
        Assert.Equal($"chrome-extension://{Id}/ui/a.html?q=b#page", ExtensionEntry.Page(Id, "/ui/a.html?q=b#page")?.AbsoluteUri);
        Assert.Null(ExtensionEntry.Page("bad-id", "popup.html"));
        foreach (var path in new[] { null, "", "/", "//other.site/p", "https://example.test/", @"C:\windows", "../page",
            "popup/../../other", "popup/%2e%2e/other", "file:///x", "javascript:alert(1)", "data:text/html,test",
            "chrome-extension://another/popup", "%2f%2fother", "x%00" })
            Assert.Null(ExtensionEntry.Page(Id, path));
    }

    [Fact]
    public void BothManifestVersionsAreRecognized()
    {
        var old = ExtensionEntry.Read("old", """
            { "browser_action": { "default_popup": "popup.html" }, "options_page": "settings.html",
              "sidebar_action": { "default_panel": "sidebar.html" } }
            """);
        Assert.Equal("popup.html", old.Popup);
        Assert.Equal("settings.html", old.Options);
        Assert.Equal("sidebar.html", old.Panel);
        var entry = ExtensionEntry.Read("new", """
            {"action":{"default_popup":"p.html"},"side_panel":{"default_path":"s.html"},"options_ui":{"page":"o.html"}}
            """);
        Assert.Equal("p.html", entry.Popup);
        Assert.Equal("s.html", entry.Panel);
        Assert.Equal("o.html", entry.Options);
    }

    [Fact]
    public void RememberedSizeAlwaysFitsTheReleaseBounds()
    {
        Assert.Equal(new PopupSize(25, 25), PopupSize.Bounded(0, -5));
        Assert.Equal(new PopupSize(800, 600), PopupSize.Bounded(1e6, 1e6));
        Assert.Null(PopupSize.Bounded(double.NaN, 300));
        Assert.Null(PopupSize.Bounded(300, double.PositiveInfinity));
        Assert.Equal(new PopupSize(360, 480), PopupSize.Bounded(359.1, 480));
    }
}
