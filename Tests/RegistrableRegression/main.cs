using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class RegistrableRegression
{
    [Theory]
    [InlineData("account.apple.com", "idmsa.apple.com", true)]
    [InlineData("appleid.apple.com", "idmsa.apple.com", true)]
    [InlineData("example.com", "example.com", true)]
    [InlineData("raindrop.io", "idmsa.apple.com", false)]
    [InlineData("evil.github.io", "victim.github.io", false)]
    [InlineData("a.co.uk", "b.co.uk", false)]
    [InlineData("10.0.0.1", "10.0.0.2", false)]
    [InlineData("apple.com.evil.com", "idmsa.apple.com", false)]
    [InlineData("one.test.ck", "two.test.ck", false)]
    [InlineData("one.www.ck", "two.www.ck", true)]
    [InlineData("1:2::3", "1:2::4", false)]
    public void ComparesTheRegisteredSites(string first, string second, bool expected) =>
        Assert.Equal(expected, Registrable.SameSite(first, second, Registrable.PublicSuffix));

    [Fact]
    public void MissingSuffixServiceAllowsExactHostOnly()
    {
        Assert.False(Registrable.SameSite("a.example.com", "b.example.com", null));
        Assert.True(Registrable.SameSite("EXAMPLE.COM", "example.com", null));
    }
}
