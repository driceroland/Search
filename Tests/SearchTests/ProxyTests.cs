using System.Text.Json;
using System.Text.Json.Serialization;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ProxyTests
{
    [Theory]
    [InlineData("localhost:8080")]
    [InlineData("[::1]:1080")]
    [InlineData("::1:bad:")]
    [InlineData("[localhost]")]
    [InlineData("[fe80::1%12]")]
    [InlineData("https://localhost")]
    [InlineData("localhost/path")]
    [InlineData("localhost\\path")]
    [InlineData("user@localhost")]
    [InlineData("localhost#part")]
    [InlineData("localhost?query")]
    [InlineData("localhost,dirECT://")]
    [InlineData("localhost;other")]
    [InlineData("localhost\" --no-proxy-server")]
    [InlineData("local host")]
    [InlineData("127.1")]
    [InlineData("0x7f000001")]
    [InlineData("")]
    public void RefusesInvalidOrAmbiguousHosts(string host)
    {
        var value = new ProxySettingsValue(ProxyMode.Http, host, "7890");
        Assert.NotNull(value.Validation);
        Assert.Null(value.Endpoint);
    }

    [Theory]
    [InlineData("")]
    [InlineData("0")]
    [InlineData("65536")]
    [InlineData("abc")]
    [InlineData("-1")]
    [InlineData("+80")]
    [InlineData(" 80")]
    [InlineData("80\0")]
    public void RefusesInvalidPorts(string port)
    {
        var value = new ProxySettingsValue(ProxyMode.Socks5, "127.0.0.1", port);
        Assert.True(value.IsEnabled);
        Assert.NotNull(value.Validation);
        Assert.Null(value.Endpoint);
    }

    [Theory]
    [InlineData(ProxyMode.Http, " localhost ", "1", "http", "localhost", 1)]
    [InlineData(ProxyMode.Http, "127.0.0.1", "80", "http", "127.0.0.1", 80)]
    [InlineData(ProxyMode.Http, "Proxy.Example.", "65535", "http", "proxy.example.", 65535)]
    [InlineData(ProxyMode.Http, "bücher.example", "443", "http", "xn--bcher-kva.example", 443)]
    [InlineData(ProxyMode.Socks5, "::1", "1080", "socks5", "[::1]", 1080)]
    [InlineData(ProxyMode.Socks5, "[::1]", "1080", "socks5", "[::1]", 1080)]
    [InlineData(ProxyMode.Socks5, "[fe80::1]", "1080", "socks5", "[fe80::1]", 1080)]
    public void ProducesOneCanonicalEndpoint(ProxyMode mode, string host, string port, string scheme,
        string expectedHost, int expectedPort)
    {
        var value = new ProxySettingsValue(mode, host, port);
        Assert.Null(value.Validation);
        var endpoint = Assert.IsType<Uri>(value.Endpoint);
        Assert.Equal(scheme, endpoint.Scheme);
        Assert.Equal(expectedHost, endpoint.Host);
        Assert.Equal(expectedPort, endpoint.Port);
        Assert.Empty(endpoint.UserInfo);
    }

    [Fact]
    public void OffIgnoresDraftFieldsAndUnknownModesAreInvalid()
    {
        var off = new ProxySettingsValue(ProxyMode.Off, "user@localhost", "invalid");
        Assert.False(off.IsEnabled);
        Assert.Null(off.Validation);
        Assert.Null(off.Endpoint);

        var unknown = new ProxySettingsValue((ProxyMode)99, "localhost", "1080");
        Assert.True(unknown.IsEnabled);
        Assert.NotNull(unknown.Validation);
        Assert.Null(unknown.Endpoint);
    }

    [Fact]
    public void PreferenceDefaultsOffAndRoundTripsInMemory()
    {
        var options = new JsonSerializerOptions { Converters = { new JsonStringEnumConverter() } };
        Assert.False(JsonSerializer.Deserialize<Preferences>("{}", options)!.Proxy.IsEnabled);

        var proxy = new ProxySettingsValue(ProxyMode.Socks5, "127.0.0.1", "1080");
        var json = JsonSerializer.Serialize(new Preferences { Proxy = proxy }, options);
        using var document = JsonDocument.Parse(json);
        var setting = document.RootElement.GetProperty("network.proxy");
        Assert.Equal(new[] { "Host", "Mode", "Port" }, setting.EnumerateObject().Select(field => field.Name).Order().ToArray());
        Assert.Equal(proxy, JsonSerializer.Deserialize<Preferences>(json, options)!.Proxy);
    }
}
