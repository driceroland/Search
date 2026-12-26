using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ExtensionSiteGrantTests
{
    [Fact]
    public void DistinguishesOptionalDeclarationsAndContentScriptsFromRequestedHosts()
    {
        var access = ExtensionSiteAccessTests.Parse("""
            {"host_permissions":["http://127.0.0.1/one/*"],
             "optional_host_permissions":["http://localhost/*"],
             "permissions":["activeTab"],
             "content_scripts":[{"matches":["http://127.0.0.1/one/*"],
                                 "exclude_matches":["http://127.0.0.1/one/excluded/*"]}]}
            """);

        Assert.Equal(ExtensionSiteRequests.RequiredHost | ExtensionSiteRequests.ContentScript,
            access.RequestsFor(new Uri("http://127.0.0.1/one/page")));
        Assert.Equal(ExtensionSiteRequests.RequiredHost, access.RequestsFor(new Uri("http://127.0.0.1/one/excluded/page")));
        Assert.Equal(ExtensionSiteRequests.RequiredHost, access.RequestsFor(new Uri("http://127.0.0.1/two/page")));
        Assert.Equal(ExtensionSiteRequests.OptionalHost, access.RequestsFor(new Uri("http://localhost/two/page")));
        Assert.Equal(ExtensionSiteRequests.None, access.RequestsFor(new Uri("https://127.0.0.1/one/page")));
    }

    [Fact]
    public void ApiPermissionsAndInternalPagesAreOutsideTheWebsitePreview()
    {
        var activeTab = new ExtensionSiteAccess { RequiredApis = ["activeTab"] };
        Assert.Equal(ExtensionSiteRequests.None, activeTab.RequestsFor(new Uri("http://localhost/")));

        var all = new ExtensionSiteAccess { RequiredHosts = ["<all_urls>"] };
        Assert.Equal(ExtensionSiteRequests.None, all.RequestsFor(null));
        Assert.Equal(ExtensionSiteRequests.None, all.RequestsFor(new Uri("relative", UriKind.Relative)));
        Assert.Equal(ExtensionSiteRequests.None, all.RequestsFor(new Uri("about:blank")));
        Assert.Equal(ExtensionSiteRequests.None, all.RequestsFor(new Uri("file:///w:/page.html")));
    }
}
