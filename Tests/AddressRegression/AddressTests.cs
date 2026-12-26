using Search.Core;
using Xunit;

namespace Search.Tests;

// Windows counterparts to Tests/AddressRegression.
public sealed class AddressTests
{
    [Theory]
    [InlineData("localhost:3000", "http://localhost:3000/")]
    [InlineData("printer.local", "http://printer.local/")]
    [InlineData("umbrel.lan", "http://umbrel.lan/")]
    [InlineData("nas.home:5000", "http://nas.home:5000/")]
    [InlineData("router.home.arpa", "http://router.home.arpa/")]
    [InlineData("pi.localdomain", "http://pi.localdomain/")]
    [InlineData("wiki.internal/x", "http://wiki.internal/x")]
    [InlineData("127.0.0.1:8080", "http://127.0.0.1:8080/")]
    [InlineData("0.0.0.0:8080", "http://0.0.0.0:8080/")]
    [InlineData("10.255.255.254:9000", "http://10.255.255.254:9000/")]
    [InlineData("192.168.1.1", "http://192.168.1.1/")]
    [InlineData("172.16.0.1", "http://172.16.0.1/")]
    [InlineData("172.31.255.254", "http://172.31.255.254/")]
    [InlineData("172.15.0.1", "https://172.15.0.1/")]
    [InlineData("172.32.0.1", "https://172.32.0.1/")]
    [InlineData("example.com", "https://example.com/")]
    [InlineData("lan.example.com", "https://lan.example.com/")]
    [InlineData("homework.com", "https://homework.com/")]
    [InlineData("10.org/about", "https://10.org/about")]
    [InlineData("10.0.0.1.example.com", "https://10.0.0.1.example.com/")]
    [InlineData("https://printer.local", "https://printer.local/")]
    [InlineData("http://[::1]:8080", "http://[::1]:8080/")]
    public void BareHostsChooseTheExpectedScheme(string input, string expected)
    {
        Assert.True(Address.TryNavigate(input, out var address));
        Assert.Equal(expected, address.AbsoluteUri);
    }

    [Theory]
    [InlineData("hello world")]
    [InlineData("todo")]
    [InlineData("javascript:alert(1)")]
    [InlineData("data:text/html,test")]
    [InlineData("user:password@example.com")]
    [InlineData("https://user:password@example.com")]
    [InlineData("xn--e1aybc.xn--/")]
    [InlineData("xn--a.xn--p1ai/")]
    public void UnsafeOrNonAddressInputDoesNotNavigateAsTyped(string input) =>
        Assert.False(Address.TryNavigate(input, out _));

    [Theory]
    [InlineData("https://gοοgle.com", "xn--ggle-0nda.com")]
    [InlineData("http://example.test:8080/hidden", "http://example.test:8080")]
    public void CompactAddressShowsAnUnambiguousHost(string input, string expected) =>
        Assert.Equal(expected, Address.Display(input));

    [Fact]
    public void CompactAddressShowsAValidatedInternationalNameWhenAvailable() =>
        Assert.Equal(InternationalDomain.CanCheckDisplay ? "münchen.de" : "xn--mnchen-3ya.de",
            Address.Display("https://münchen.de"));

    [Fact]
    public void FullAddressOmitsCredentialsAndDirectionalControls() =>
        Assert.Equal("https://example.test:8443/path?q=a%2Fb#part",
            Address.Display("https://user:secret@example.test:8443/path?q=a%2Fb#part", full: true));

    [Fact]
    public void SubmittingAnAddressWithCredentialsStripsThemWithoutSendingASearch()
    {
        Assert.Equal("https://example.test/secret",
            Address.Resolve("https://user:password@example.test/secret", SearchEngine.BuiltIn[0]).AbsoluteUri);
    }

    [Theory]
    [InlineData("user@example.test")]
    [InlineData("C:\\Users\\me\\secret.txt")]
    [InlineData("r6Wfl0hiD8yakSf456vVDqGncFA")]
    [InlineData("424242")]
    [InlineData("https://example.test")]
    public void SuggestionsDoNotSendLocalOrSensitiveLookingInput(string input) =>
        Assert.False(Address.CanSuggest(input));

    [Fact]
    public void TheEngineEscapesSearchQueries()
    {
        Assert.Equal("https://duckduckgo.com/?q=a%20%26%20b%2Fc",
            Address.Resolve("a & b/c", SearchEngine.BuiltIn[1], forceSearch: true).AbsoluteUri);
        Assert.True(Address.CanSuggest("search browser"));
        Assert.Null(SearchEngine.Expand("file:///C:/test?q=%s", "test"));
    }
}
