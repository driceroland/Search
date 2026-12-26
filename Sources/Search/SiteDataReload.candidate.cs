// Generated from Sources/Search/SiteDataReload.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class SiteDataReload
{
    public static bool includes(string host, string @in)
    {
        return (domain(host) == @in);
    }

    private static string domain(string host)
    {
        var ascii = Hosts.ascii(host);
        return (Hosts.isAddress(ascii) ? ascii.trimmingCharacters(@in: new CharacterSet(charactersIn: "[]")) : Vault.registrable(ascii));
    }

    public static async Task clear(string site, WKWebsiteDataStore @in)
    {
        var types = WKWebsiteDataStore.allWebsiteDataTypes();
        await SessionCookies.clearingSite(site, @in: @in, (__swiftArg1_0) => { var records = await @in.dataRecords(ofTypes: types).filter((__swiftArg2_0) => includes(__swiftArg2_0.displayName, @in: site)); if ((!records.isEmpty)) {     await @in.removeData(ofTypes: types, @for: records); } });
    }
}
