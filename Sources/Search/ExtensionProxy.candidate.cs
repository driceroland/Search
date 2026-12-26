// Generated from Sources/Search/ExtensionProxy.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct ProxyCredentials(string username, string password)
{
    public string username { get; init; } = username;
    public string password { get; init; } = password;
    public string header
    {
        get
        {
            return ("Proxy-Authorization: Basic " + Data)($"{(username)}:{(password)}".utf8).base64EncodedString();
        }
    }
}

internal record struct ProxyChallenge(string url, string method, string proxyHost, ushort proxyPort, string realm, string scheme, bool inPrivate = false)
{
    public string url { get; init; } = url;
    public string method { get; init; } = method;
    public string proxyHost { get; init; } = proxyHost;
    public ushort proxyPort { get; init; } = proxyPort;
    public string realm { get; init; } = realm;
    public string scheme { get; init; } = scheme;
}
