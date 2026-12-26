using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HTTPSGuessTests
{
    private static readonly Uri guess = new("https://httpforever.com/a?b=1");

    [Fact]
    public void ARefusedConnectionFallsBackToHTTP()
    {
        Assert.Equal("http://httpforever.com/a?b=1",
            HTTPSGuess.Fallback(guess, guess, NavigationFailure.Refused)?.AbsoluteUri);
        var port = new Uri("https://httpforever.com:8080/a?b=1#c");
        Assert.Equal("http://httpforever.com:8080/a?b=1#c",
            HTTPSGuess.Fallback(port, port, NavigationFailure.Refused)?.AbsoluteUri);
    }

    [Theory]
    [InlineData(NavigationFailure.Certificate)]
    [InlineData(NavigationFailure.Timeout)]
    [InlineData(NavigationFailure.Other)]
    [InlineData(NavigationFailure.ConnectionLost)]
    [InlineData(NavigationFailure.HostNotFound)]
    public void OtherFailuresKeepTheirOwnPage(NavigationFailure failure) => Assert.Null(HTTPSGuess.Fallback(guess, guess, failure));

    [Theory]
    [InlineData("https://other.example/")]
    [InlineData("https://httpforever.com:8443/")]
    [InlineData("http://httpforever.com/")]
    [InlineData("https://user:pass@httpforever.com/")]
    [InlineData(null)]
    public void OnlyTheGuessedAuthorityCanFallBack(string? address)
    {
        var failing = address == null ? null : new Uri(address);
        Assert.Null(HTTPSGuess.Fallback(failing, guess, NavigationFailure.Refused));
        var plain = new Uri("http://httpforever.com/a?b=1");
        Assert.Null(HTTPSGuess.Fallback(plain, plain, NavigationFailure.Refused));
    }

    [Theory]
    [InlineData("httpforever.com/a?b=1", true)]
    [InlineData("//httpforever.com/a?b=1", false)]
    [InlineData("https://httpforever.com/a?b=1", false)]
    [InlineData("http://httpforever.com/a?b=1", false)]
    [InlineData("other.example", false)]
    [InlineData("a search query", false)]
    public void OnlyAnUnschemedTypedAddressHasGuessedHTTPS(string input, bool expected) =>
        Assert.Equal(expected, HTTPSGuess.WasGuessed(input, guess));
}
