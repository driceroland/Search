// Generated from Sources/Search/ExtensionOptionalGrants.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ExtensionOptionalGrants
{
    public static string key(string id)
    {
        return $"extensions.optional.{(id)}";
    }

    public record struct Kept(List<string> permissions, List<string> origins);

    public static void forget(string id, UserDefaults @in = Store.settings)
    {
        @in.removeObject(forKey: key(id));
    }
}
