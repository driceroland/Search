using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class AddressFieldTests
{
    [Fact]
    public void LiteralPathsAreResolvedOnlyAtSubmissionAndOnlyForExistingRegularFiles()
    {
        var folder = Directory.CreateTempSubdirectory("search-address-");
        try
        {
            foreach (var name in new[] { "report.pdf", "résumé #1 100%.html" })
            {
                var path = Path.Combine(folder.FullName, name);
                File.WriteAllText(path, "fixture");
                var file = Address.LocalFile(" " + path + "\n");
                Assert.NotNull(file);
                Assert.True(file.IsFile);
                Assert.Equal(path, file.LocalPath);
                Assert.Empty(file.Fragment);
                Assert.Empty(file.Query);
                Assert.False(Address.TryNavigate(path, out _));
                Assert.True(Address.TryNavigate(file.AbsoluteUri, out var again));
                Assert.Equal(file.AbsoluteUri, again.AbsoluteUri);
                Assert.Equal(file, Address.LocalFile("~/" + name, folder.FullName));
                Assert.Equal(file, Address.Destination(path, SearchEngine.BuiltIn[0], []));
                Assert.Equal(file, Address.Destination(file.AbsoluteUri, SearchEngine.BuiltIn[0], []));
                Assert.Null(Address.LocalFile(path + ":stream"));
                File.Delete(path);
                Assert.Null(Address.LocalFile(path));
                Assert.Equal(SearchEngine.BuiltIn[0].Search(path), Address.Destination(path, SearchEngine.BuiltIn[0], []));
            }
            Assert.Null(Address.LocalFile(folder.FullName));
            Assert.Null(Address.LocalFile(@"\\.\pipe\unavailable"));
            Assert.Null(Address.LocalFile(@"\\server\share\report.pdf"));
            Assert.Null(Address.LocalFile(@"\\?\GLOBALROOT\Device\Null"));
            var filePath = Path.Combine(folder.FullName, "file.txt");
            File.WriteAllText(filePath, "local");
            var linkPath = Path.Combine(folder.FullName, "link.txt");
            try { File.CreateSymbolicLink(linkPath, filePath); }
            catch (Exception error) when (OperatingSystem.IsWindows() &&
                (error is UnauthorizedAccessException || error is IOException && (error.HResult & 0xffff) == 1314))
            {
                // Developer Mode or the create-symbolic-link privilege is needed for a real link.
                Assert.False(Address.RegularFile(File.GetAttributes(filePath) | FileAttributes.ReparsePoint));
                return;
            }
            Assert.Null(Address.LocalFile(linkPath));
            File.Delete(filePath);
            Assert.Null(Address.LocalFile(linkPath));
        }
        finally { folder.Delete(recursive: true); }
    }

    [Theory]
    [InlineData("LOCALHOST:3000/Status?item=ABC#Top", "http://localhost:3000/Status?item=ABC#Top")]
    [InlineData("Dev.LocalHost:3000/Dashboard", "http://dev.localhost:3000/Dashboard")]
    [InlineData("Printer.LOCAL:8080/Status", "http://printer.local:8080/Status")]
    [InlineData("https://LOCALHOST:3000", "https://localhost:3000/")]
    [InlineData("Example.COM/Status", "https://example.com/Status")]
    public void LocalNamesIgnoreCaseWithoutChangingThePath(string typed, string expected)
    {
        Assert.True(Address.TryNavigate(typed, out var url));
        Assert.Equal(expected, url.AbsoluteUri);
    }

    [Fact]
    public void ACommittedCustomSchemeRequiresAnInstalledHandlerAndNeverLoadsInWebView()
    {
        Assert.Equal("vnc://192.168.1.20/", Address.OtherApp("vnc://192.168.1.20", _ => true)?.AbsoluteUri);
        Assert.Equal("ssh://me@box.local/", Address.OtherApp(" ssh://me@box.local ", _ => true)?.AbsoluteUri);
        Assert.Null(Address.OtherApp("vnc://host", _ => false));
        foreach (var text in new[] { "https://example.com", "http://a.b", "file:///tmp", "search://settings",
            "javascript://x%0Aalert(1)", "about://blank", "vnc host", "what is vnc://", "1abc://x", "blob://page" })
            Assert.Null(Address.OtherApp(text, _ => true));
        Assert.False(Address.TryNavigate("vnc://192.168.1.20", out _));
        foreach (var text in new[] { "", "two words", "./report.pdf", "person@example.com", "javascript:alert(1)" })
        {
            Assert.False(Address.TryNavigate(text, out _));
            Assert.Null(Address.LocalFile(text));
        }
    }

    [Theory]
    [InlineData("https://example.com/article?q=one#part", "example.com/article?q=one#part")]
    [InlineData("https://example.com/", "example.com")]
    [InlineData("https://www.example.com/", "www.example.com")]
    public void WholeUneditedAddressExpandsOnCopy(string full, string shown)
    {
        var page = new Uri(full);
        Assert.Equal(shown, Address.Editable(page));
        Assert.Equal(full, Address.Copied(shown, 0, shown.Length, page));
        Assert.Null(Address.Copied(shown, 0, 5, page));
        Assert.Null(Address.Copied("search words", 0, 12, page));
    }

    [Fact]
    public void InternationalAddressRoundTripsWithoutChangingEscapesOrQuery()
    {
        if (!OperatingSystem.IsWindows()) return;
        Assert.True(InternationalDomain.CanCheckDisplay);
        var host = InternationalDomain.ToAscii("例え.jp");
        Assert.Equal("xn--r8jz45g.jp", host);
        var suffix = "/%D1%82%D0%B5%D1%81%D1%82?q=" + host + "#part";
        var full = "https://" + host + ":8443" + suffix;
        var page = new Uri(full);
        var shown = "例え.jp:8443" + suffix;
        Assert.Equal("https://" + shown, Address.Displayed(page));
        Assert.Equal("例え.jp", Address.Displayed(page, siteOnly: true));
        Assert.Equal("https://" + shown, Address.Display(full, full: true));
        Assert.Equal("例え.jp:8443", Address.Display(full));
        Assert.Equal(shown, Address.Editable(page));
        foreach (var address in new[] { shown, host + ":8443" + suffix })
        {
            Assert.True(Address.TryNavigate(address, out var actual));
            Assert.Equal(full, actual.AbsoluteUri);
        }
        Assert.Equal(full, Address.Copied(shown, 0, shown.Length, page));
        Assert.Equal(full, Address.Copied("https://" + shown, 0, shown.Length + 8, page, fullField: true));
        Assert.Equal(full, Address.Pasted("  " + shown + "\r\n")?.AbsoluteUri);
        Assert.Null(Address.Pasted("例え.jp:8443/path?one=1\r\nhttps://else.invalid/"));
        Assert.Null(Address.Pasted("https://例\u202eえ.jp/"));
        Assert.Equal("http://例え.jp/", Address.Editable(new Uri("http://" + host + "/")));
        Assert.Equal("https://münchen.de/", Address.Displayed(new Uri("https://münchen.de/")));
    }

    [Fact]
    public void LocalInternationalPastesAndCredentialStrippedCopiesUseAsciiHosts()
    {
        const string suffix = ":8765/%D1%82?q=a%2FB#section";
        const string expected = "http://xn--mnchen-3ya.local" + suffix;
        Assert.Equal(expected, Address.Pasted("münchen.local" + suffix)?.AbsoluteUri);
        var credentials = new Uri("http://name:secret@münchen.local" + suffix);
        Assert.Equal(expected, Address.ForCopy(credentials));
        Assert.Equal(expected, Address.Resolve(credentials.OriginalString, SearchEngine.BuiltIn[0]).AbsoluteUri);
        Assert.Null(Address.Pasted(credentials.OriginalString));
    }

    [Fact]
    public void InternationalLinkCleanupKeepsTheOriginalPathAndRemainingQuerySpelling()
    {
        const string start = "https://例え.jp:8443/a%2Fb?";
        const string end = "&utm_source=campaign&keep=a%2Bb&keep=%2F#section";
        var address = Address.Pasted(start + "%66bclid=click&?part=1" + end)!;
        Assert.Equal("https://xn--r8jz45g.jp:8443/a%2Fb??part=1" + end,
            Address.ForCopy(Shield.RemoveClickIdentifiers(address)));
        Assert.Equal("https://xn--r8jz45g.jp:8443/a%2Fb??part=1&keep=a%2Bb&keep=%2F#section",
            Address.ForCopy(Shield.CleanLink(address)));
        var signed = Address.Pasted(start + "gclid=click&%73ignature=abc#section")!;
        Assert.Same(signed, Shield.CleanLink(signed));
        Assert.Equal("https://xn--r8jz45g.jp:8443/a%2Fb?#section",
            Address.ForCopy(Shield.RemoveClickIdentifiers(Address.Pasted(start + "gclid=click&#section")!)));
    }

    [Theory]
    [InlineData("ɢoogle.com")]
    [InlineData("ᏚᎢᎵᎬᎢᎬᏒ.com")]
    [InlineData("αpple.com")]
    [InlineData("аррӏе.com")]
    [InlineData("pаypal.com")]
    [InlineData("١٠٥.com")]
    [InlineData("goog١e.com")]
    [InlineData("ınstagram.com")]
    [InlineData("ẹxample.com")]
    [InlineData("ｇoogle.com")]
    [InlineData("пример.дети")]
    public void LookalikeHostsKeepTheirAsciiSpelling(string name)
    {
        if (!OperatingSystem.IsWindows()) return;
        var host = InternationalDomain.ToAscii(name);
        if (host == null || !host.Contains("xn--")) return;
        var page = new Uri("https://" + host + "/");
        Assert.Equal(page.AbsoluteUri, Address.Displayed(page));
        Assert.Equal(host, Address.Displayed(page, siteOnly: true));
    }

    [Theory]
    [InlineData("مثال.com")]
    [InlineData("例え.jp")]
    [InlineData("münchen.de")]
    [InlineData("한국.kr")]
    public void SafeNamesAreReadableWhenChecksAreAvailable(string name)
    {
        var page = new Uri("https://" + name + "/");
        Assert.Equal(InternationalDomain.CanCheckDisplay ? name : page.IdnHost, Address.Displayed(page, siteOnly: true));
    }

    [Fact]
    public void NeverCopiesCredentialsAndOnlyRemovesWwwInSiteOnlyMode()
    {
        var page = new Uri("https://username:secret@www.example.com:8443/path?q=%2F#b");
        var shown = Address.Editable(page);
        Assert.Equal("www.example.com:8443/path?q=%2F#b", shown);
        Assert.Equal("example.com", Address.Displayed(page, siteOnly: true));
        Assert.Equal("https://" + shown, Address.Copied(shown, 0, shown.Length, page));
    }
}
