// Generated from Sources/Search/Notifications.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class SiteNotifications : NSObject
{
    public static readonly string senderKey = "search.tab";

    public List<Dictionary<string, string>> recorded = new List<Dictionary<string, string>> {  };

    private Dictionary<string, WKWebsiteDataStore> stores = new Dictionary<string, WKWebsiteDataStore> {  };

    private bool authorized = false;

    public static string key(string origin)
    {
        return $"capture.{(origin)}|notifications";
    }

    public static void forget(string origin)
    {
        Store.settings.removeObject(forKey: key(origin));
        shared.objectWillChange.send();
    }

    public void attach(WKWebsiteDataStore store)
    {
        var setter = new NSSelectorFromString("set_delegate:");
        if (!(store.responds(to: setter)))
        {
            return;
        }
        store.perform(setter, with: this);
        if ((!Store.testing) && (UNUserNotificationCenter.current().@delegate == null))
        {
            UNUserNotificationCenter.current().@delegate = this;
        }
    }

    private bool on
    {
        get
        {
            return Shared.prefs.siteNotifications;
        }
    }
}

private record struct WebKitC(Func<Ref, Ref?> pageContext, Func<Ref, Ref?> manager, Action<Ref, UnsafeRawPointer> setProvider, Func<Ref, Ref?> title, Func<Ref, Ref?> body, Func<Ref, Ref?> tag, Func<Ref, ulong> id, Func<Ref, Ref?> origin, Func<Ref, Ref?> originString, Func<CFAllocator?, Ref, Unmanaged<CFString>?> cfString, Action<Ref, ulong> didShow, Action<Ref, ulong> didClick, Action<Ref, Ref> didClose, Func<ulong, Ref?> uint64, Func<Ref, ulong> uint64Value, Func<UnsafeMutablePointer<Ref?>, long, Ref?> array, Func<Ref, long> arraySize, Func<Ref, long, Ref?> arrayItem, Func<Ref?> dictionary, Func<Ref, Ref, Ref, bool> setItem, Func<bool, Ref?> boolean, Func<CFString, Ref?> @string, Action<Ref> release, Func<Ref, bool>? persistent)
{
    public Func<Ref, Ref?> pageContext { get; init; } = pageContext;
    public Func<Ref, Ref?> manager { get; init; } = manager;
    public Action<Ref, UnsafeRawPointer> setProvider { get; init; } = setProvider;
    public Func<Ref, Ref?> title { get; init; } = title;
    public Func<Ref, Ref?> body { get; init; } = body;
    public Func<Ref, Ref?> tag { get; init; } = tag;
    public Func<Ref, ulong> id { get; init; } = id;
    public Func<Ref, Ref?> origin { get; init; } = origin;
    public Func<Ref, Ref?> originString { get; init; } = originString;
    public Func<CFAllocator?, Ref, Unmanaged<CFString>?> cfString { get; init; } = cfString;
    public Action<Ref, ulong> didShow { get; init; } = didShow;
    public Action<Ref, ulong> didClick { get; init; } = didClick;
    public Action<Ref, Ref> didClose { get; init; } = didClose;
    public Func<ulong, Ref?> uint64 { get; init; } = uint64;
    public Func<Ref, ulong> uint64Value { get; init; } = uint64Value;
    public Func<UnsafeMutablePointer<Ref?>, long, Ref?> array { get; init; } = array;
    public Func<Ref, long> arraySize { get; init; } = arraySize;
    public Func<Ref, long, Ref?> arrayItem { get; init; } = arrayItem;
    public Func<Ref?> dictionary { get; init; } = dictionary;
    public Func<Ref, Ref, Ref, bool> setItem { get; init; } = setItem;
    public Func<bool, Ref?> boolean { get; init; } = boolean;
    public Func<CFString, Ref?> @string { get; init; } = @string;
    public Action<Ref> release { get; init; } = release;
    public Func<Ref, bool>? persistent { get; init; } = persistent;
}

internal static class PageNotifications
{
    private static List<Ref> managers = new List<Ref> {  };

    private static Dictionary<ulong, Ref> shown = new Dictionary<ulong, Ref> {  };
}
