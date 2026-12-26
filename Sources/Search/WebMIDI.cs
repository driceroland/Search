using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName(global::Search.Core.WebMIDI.Key)]
    public bool WebMIDI { get; set; }
}

public static class WebMIDI
{
    public const string Key = "sites.midi";
    public const string Title = "Let sites ask to read a MIDI keyboard";

    public static bool Offered(bool enabled, bool isPrivate) => enabled && !isPrivate;

    public static string? Origin(Uri? address)
    {
        if (address is not { IsAbsoluteUri: true } || address.Host.Length == 0) return null;
        var host = address.IdnHost.ToLowerInvariant();
        if (address.HostNameType == UriHostNameType.IPv6) host = "[" + host.Trim('[', ']') + "]";
        if (address.Scheme != "https" && !(address.Scheme == "http" && host is "localhost" or "127.0.0.1" or "[::1]"))
            return null;
        return address.Scheme + "://" + host + (address.IsDefaultPort ? "" : ":" + address.Port);
    }

    public static int InputLength(byte status) => status switch
    {
        >= 0xC0 and <= 0xDF or 0xF1 or 0xF3 => 2,
        >= 0x80 and <= 0xEF or 0xF2 => 3,
        0xF6 or >= 0xF8 => 1,
        _ => 0
    };
}
