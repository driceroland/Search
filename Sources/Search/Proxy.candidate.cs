// Generated from Sources/Search/Proxy.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct ProxySettingsValue(Mode mode, string host = "", string port = "", string username = "")
{
    public enum Mode
    {
        system,
        http,
        socks5,
    }

    public static class ModeRawValues
    {
        public static string RawValue(Mode value) => value switch
        {
            Mode.system => "system",
            Mode.http => "http",
            Mode.socks5 => "socks5",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }
}

internal static class ProxySecret
{
    private static readonly string service = "com.officecommun.search.proxy";

    private static readonly string account = "global";
}

internal static class ProxyNetwork
{
    public static ProxyConfiguration? configuration
    {
        get
        {
            @lock.@lock();
            try
            {
                return current;
            }
            finally
            {
                @lock.unlock();
            }
        }
    }

    private static void keep(ProxyConfiguration? proxy)
    {
        @lock.@lock();
        current = proxy;
        generation += 1;
        @lock.unlock();
    }

    public static void stamp(URLSessionConfiguration configuration, Guid @for, bool @private = false)
    {
        stamp(configuration);
        configuration.proxyConfigurations = new[] { BrowserProxy.shared.effective(@for: @for, @private: @private) }.compactMap((__swiftArg2_0) => __swiftArg2_0);
    }

    public static void stamp(URLSessionConfiguration configuration, WKWebsiteDataStore like)
    {
        var place = BrowserProxy.shared.place(of: like);
        stamp(configuration, @for: (place?.profile ?? Profile.personalID), @private: (place?.inPrivate ?? false));
    }

    public static URLSession kept(string purpose, Guid @for, bool @private = false, Func<URLSession> make)
    {
        return kept($"{(purpose)} {(BrowserProxy.owner(of: @for).uuidString)}{((@private ? " private" : ""))}", make: make);
    }

    public static URLSession session
    {
        get
        {
            return kept("shared", () => { var configuration = URLSessionConfiguration.@default; stamp(configuration); return new URLSession(configuration: configuration); });
        }
    }
}

internal sealed class BrowserProxy : ObservableObject
{
    public ProxySettingsValue value;

    private string password;

    private readonly UserDefaults defaults;

    private readonly Action<string> keep;

    private readonly Action forget;

    private static readonly string key = "network.proxy";

    public sealed class Place
    {
        public readonly Guid profile;

        public readonly bool inPrivate;

        public Place(Guid profile, bool inPrivate)
        {
            this.profile = profile;
            this.inPrivate = inPrivate;
        }
    }

    private sealed class Held
    {
        public string id;

        public NSObject? value;

        public bool goesPrivate;

        public readonly ExtensionProxyRelay relay;

        public ushort? port;

        public Held(string id, NSObject? value, bool goesPrivate, ExtensionProxyRelay relay)
        {
            this.id = id;
            this.value = value;
            this.goesPrivate = goesPrivate;
            this.relay = relay;
        }
    }

    private Dictionary<Guid, Held> held = new Dictionary<Guid, Held> {  };

    public Dictionary<Guid, string> names = new Dictionary<Guid, string> {  };

    private readonly Func<Guid, Guid> ownerOf;

    public Place? place(WKWebsiteDataStore of)
    {
        return stores.@object(forKey: of);
    }

    private static void put(List<ProxyConfiguration> configurations, WKWebsiteDataStore on)
    {
        if (!(((!configurations.isEmpty) || (!on.proxyConfigurations.isEmpty))))
        {
            return;
        }
        on.proxyConfigurations = configurations;
    }

    private static readonly string declinedKey = "extensions.proxy.declined";

    public void forget(Guid profile)
    {
        held.removeValue(forKey: profile)?.relay.stop();
        names[profile] = null;
    }

    public void attach(WKWebsiteDataStore store, Guid profile, bool @private = false)
    {
        if (!((stores.@object(forKey: store) == null)))
        {
            return;
        }
        stores.setObject(new Place(profile, @private), forKey: store);
        Self.put(new[] { effective(@for: profile, @private: @private) }.compactMap((__swiftArg10_0) => __swiftArg10_0), on: store);
    }

    public string savedPassword
    {
        get
        {
            return password;
        }
    }
}

internal struct ProxySettings : View
{
    public ProxySettings() { }

    private string? message;

    private string note
    {
        get
        {
            return "What Search fetches goes through it: pages, favicons, search suggestions, copied pictures, extensions and the Web Store, the AI add-on and Search's own updates. A video call is the exception: WebRTC sends its own traffic over UDP, which a proxy tunnel doesn't carry, so a call can still show a site your address. This Mac and .local names stay direct, so a local server still opens; a router or NAS reached by its address goes through the proxy. A proxy that can't be reached fails rather than going direct.";
        }
    }
}
