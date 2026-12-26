using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HTTPSFirstLocalTests
{
    [Theory]
    [InlineData("http://umbrel.local")]
    [InlineData("http://Umbrel.LOCAL/x")]
    [InlineData("http://umbrel.lan")]
    [InlineData("http://nas.home:5000")]
    [InlineData("http://router.home.arpa")]
    [InlineData("http://pi.localdomain")]
    [InlineData("http://umbrel")]
    [InlineData("http://192.168.1.5")]
    [InlineData("http://8.8.8.8")]
    [InlineData("http://[::1]:3000")]
    [InlineData("http://localhost:3000")]
    [InlineData("http://app.localhost")]
    [InlineData("http://x.test.")]
    public void LocalNamesAreLeftAsAsked(string address)
    {
        var url = new Uri(address);
        Assert.True(HTTPSFirst.Local(url));
        Assert.Null(HTTPSFirst.Upgrade(url, enabled: true));
    }

    [Theory]
    [InlineData("http://example.com", "https://example.com/")]
    [InlineData("http://lan.example.com:8080/a%20b?x=1#c", "https://lan.example.com:8080/a%20b?x=1#c")]
    [InlineData("http://homework.com", "https://homework.com/")]
    [InlineData("http://local.dev", "https://local.dev/")]
    public void PublicWebsitesAreUpgradedWhenEnabled(string address, string secure)
    {
        var url = new Uri(address);
        Assert.False(HTTPSFirst.Local(url));
        Assert.Equal(secure, HTTPSFirst.Upgrade(url, enabled: true)?.AbsoluteUri);
        Assert.Null(HTTPSFirst.Upgrade(url, enabled: false));
    }

    [Theory]
    [InlineData("Umbrel.local", "http://umbrel.local/")]
    [InlineData("umbrel.lan", "http://umbrel.lan/")]
    [InlineData("nas.home:5000", "http://nas.home:5000/")]
    [InlineData("router.home.arpa", "http://router.home.arpa/")]
    [InlineData("homework.com", "https://homework.com/")]
    [InlineData("lan.example.com", "https://lan.example.com/")]
    public void TypedLANNamesGetHTTP(string input, string expected)
    {
        Assert.True(Address.TryNavigate(input, out var address));
        Assert.Equal(expected, address.AbsoluteUri);
    }
}
