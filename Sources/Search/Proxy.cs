using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Text.Json.Serialization;

namespace Search.Core;

public enum ProxyMode
{
    Off,
    Http,
    Socks5,
}

public sealed partial record ProxySettingsValue(ProxyMode Mode = ProxyMode.Off, string Host = "", string Port = "")
{
    [JsonIgnore]
    public bool IsEnabled => Mode != ProxyMode.Off;

    [JsonIgnore]
    public string? Validation => Parse().Validation;

    [JsonIgnore]
    public Uri? Endpoint => Parse().Endpoint;

    private (Uri? Endpoint, string? Validation) Parse()
    {
        if (!IsEnabled) return (null, null);
        if (Mode is not (ProxyMode.Http or ProxyMode.Socks5))
            return (null, "Choose HTTP or SOCKS5.");
        if (ProxyHost(Host) is not { } host)
            return (null, "Enter a host name or IP address on its own, without a scheme, port or path.");
        if (Port is null || !Port.All(char.IsAsciiDigit) ||
            !ushort.TryParse(Port, NumberStyles.None, CultureInfo.InvariantCulture, out var port) || port == 0)
            return (null, "Enter a port from 1 to 65535.");

        return (new UriBuilder(Mode == ProxyMode.Http ? "http" : "socks5", host, port).Uri, null);
    }

    private static string? ProxyHost(string? input)
    {
        var host = input?.Trim();
        if (string.IsNullOrEmpty(host) || host.Any(c => char.IsWhiteSpace(c) || char.IsControl(c))) return null;

        var bracketed = host.StartsWith('[') && host.EndsWith(']');
        if (bracketed) host = host[1..^1];
        if (bracketed || host.Contains(':'))
            return host.All(c => c is ':' or '.' || Uri.IsHexDigit(c)) && IPAddress.TryParse(host, out var ipv6) &&
                ipv6.AddressFamily == AddressFamily.InterNetworkV6 ? ipv6.ToString() : null;

        string ascii;
        try { ascii = new IdnMapping { UseStd3AsciiRules = true }.GetAscii(host).ToLowerInvariant(); }
        catch (ArgumentException) { return null; }
        var name = ascii.EndsWith('.') ? ascii[..^1] : ascii;
        if (name.Length > 253) return null;
        if (IPAddress.TryParse(name, out var ipv4))
            return ascii == ipv4.ToString() ? ascii : null;

        var labels = name.Split('.');
        if (labels.Any(label => label.Length is < 1 or > 63 || label.StartsWith('-') || label.EndsWith('-') ||
            label.Any(c => !char.IsAsciiLetterOrDigit(c) && c != '-'))) return null;

        // Chromium parses names ending in a decimal or hexadecimal number as
        // IPv4. Accept only the canonical dotted form above for these inputs.
        var last = labels[^1];
        if (last.All(char.IsAsciiDigit) || last.StartsWith("0x", StringComparison.Ordinal) && last[2..].All(Uri.IsHexDigit))
            return null;

        return ascii;
    }
}

public sealed partial class Preferences
{
    [JsonPropertyName("network.proxy")]
    public ProxySettingsValue Proxy { get; set; } = new();
}
