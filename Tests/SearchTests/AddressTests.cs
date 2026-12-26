using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class AddressFieldTests
{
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
        Assert.Equal(shown, Address.Editable(page));
        foreach (var address in new[] { shown, host + ":8443" + suffix })
        {
            Assert.True(Address.TryNavigate(address, out var actual));
            Assert.Equal(full, actual.AbsoluteUri);
        }
        Assert.Equal(full, Address.Copied(shown, 0, shown.Length, page));
        Assert.Equal("http://例え.jp/", Address.Editable(new Uri("http://" + host + "/")));
        Assert.Equal("https://münchen.de/", Address.Displayed(new Uri("https://münchen.de/")));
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
