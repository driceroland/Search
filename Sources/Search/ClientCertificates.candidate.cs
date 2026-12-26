// Generated from Sources/Search/ClientCertificates.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct ClientIdentity(SecIdentity identity, SecCertificate certificate, string name, string issuer, DateTimeOffset? expires)
{
    public SecIdentity identity { get; init; } = identity;
    public SecCertificate certificate { get; init; } = certificate;
    public string name { get; init; } = name;
    public string issuer { get; init; } = issuer;
    public DateTimeOffset? expires { get; init; } = expires;
}

internal sealed class CertificateAsk
{
    public readonly Tab.ID tab;

    public readonly string site;

    private List<Action<URLSession.AuthChallengeDisposition, URLCredential?>> replies;

    public CertificateAsk(Tab.ID tab, string site, Action<URLSession.AuthChallengeDisposition, URLCredential?> reply)
    {
        this.tab = tab;
        this.site = site;
        this.replies = new[] { reply };
    }

    public bool open
    {
        get
        {
            return (!replies.isEmpty);
        }
    }

    public void join(Action<URLSession.AuthChallengeDisposition, URLCredential?> reply)
    {
        replies.append(reply);
    }
}

internal static class ClientCertificates
{
    public static Dictionary<string, SecIdentity> chosen = new Dictionary<string, SecIdentity> {  };

    public static Dictionary<Guid, Dictionary<string, SecIdentity>> chosenInPrivate = new Dictionary<Guid, Dictionary<string, SecIdentity>> {  };

    public static long? answerInTest;

    public static List<List<string>> askedInTest = new List<List<string>> {  };

    public static string site(URLProtectionSpace space)
    {
        return $"{(space.host.lowercased())}:{(space.port)}";
    }

    public static string remembered(string site, WKWebView @in)
    {
        var store = (@in.configuration.websiteDataStore.identifier?.uuidString ?? "default");
        return $"{(store)} {(site)}";
    }
}

partial class Browser
{
    public void forgetCertificates(Tab.ID @for)
    {
        certificateDeclined.remove(@for);
        ClientCertificates.chosenInPrivate.removeValue(forKey: @for);
    }

    public void dropCertificateAsks(Tab.ID @for)
    {
        var dropping = certificateAsks.filter((__swiftArg5_0) => (__swiftArg5_0.tab == @for));
        if (!((!dropping.isEmpty)))
        {
            return;
        }
        certificateAsks.removeAll((__swiftArg6_0) => (__swiftArg6_0.tab == @for));
        dropping.forEach((__swiftArg7_0) => __swiftArg7_0.drop());
    }
}
