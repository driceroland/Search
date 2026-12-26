using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class WebMIDIInputTests
{
    [Fact]
    public void ThePrivacyPreferenceDefaultsOffAndRoundTripsUnderTheReleaseKey()
    {
        Assert.False(JsonSerializer.Deserialize<Preferences>("{}")!.WebMIDI);
        var saved = JsonSerializer.Deserialize<Preferences>("""{ "sites.midi": true }""")!;
        Assert.True(saved.WebMIDI);
        Assert.True(WebMIDI.Offered(saved.WebMIDI, isPrivate: false));
        Assert.False(WebMIDI.Offered(saved.WebMIDI, isPrivate: true));
        Assert.False(WebMIDI.Offered(false, isPrivate: false));
        using var roundTrip = JsonDocument.Parse(JsonSerializer.Serialize(saved));
        Assert.True(roundTrip.RootElement.GetProperty(WebMIDI.Key).GetBoolean());
    }

    [Theory]
    [InlineData("https://User:secret@Example.COM:443/path", "https://example.com")]
    [InlineData("https://example.com:8443/path?q=value", "https://example.com:8443")]
    [InlineData("https://bücher.example/", "https://xn--bcher-kva.example")]
    [InlineData("http://localhost:8210/a", "http://localhost:8210")]
    [InlineData("http://127.0.0.1/a", "http://127.0.0.1")]
    [InlineData("http://[::1]:8240/a", "http://[::1]:8240")]
    [InlineData("http://127.0.0.2/a", null)]
    [InlineData("http://localhost.example/a", null)]
    [InlineData("http://example.com/a", null)]
    [InlineData("file:///W:/page.html", null)]
    [InlineData("blob:https://example.com/id", null)]
    [InlineData("about:blank", null)]
    public void OnlySecureWebOriginsCanAsk(string url, string? expected) =>
        Assert.Equal(expected, WebMIDI.Origin(new Uri(url)));

    [Theory]
    [InlineData(0x7F, 0)]
    [InlineData(0x80, 3)]
    [InlineData(0xC0, 2)]
    [InlineData(0xDF, 2)]
    [InlineData(0xEF, 3)]
    [InlineData(0xF0, 0)]
    [InlineData(0xF1, 2)]
    [InlineData(0xF2, 3)]
    [InlineData(0xF3, 2)]
    [InlineData(0xF6, 1)]
    [InlineData(0xF7, 0)]
    [InlineData(0xFE, 1)]
    public void InputAcceptsShortMessagesAndRejectsSysEx(byte status, int length) =>
        Assert.Equal(length, WebMIDI.InputLength(status));
}
