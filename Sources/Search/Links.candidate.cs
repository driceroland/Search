// Generated from Sources/Search/Links.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class Links : NSObject, NSApplicationDelegate
{
    private static Action<Uri>? deliver;

    private static List<Uri> waiting = new List<Uri> {  };

    public static NSWindow? window
    {
        get
        {
            return (Browsers.front?.window ?? Browsers.primary?.window);
        }
    }

    private static bool summoned = false;

    public static bool launched = false;

    private static DateTimeOffset? shownAt;

    private static DateTimeOffset? activatedAt;

    private static List<Any> watching = new List<Any> {  };

    private bool terminationPending = false;

    private static bool askingToQuit = false;

    public static bool cameWhileHidden
    {
        get
        {
            return cameWhile(NSApp.isHidden, endedAgo: since(shownAt));
        }
    }

    public static bool broughtForward
    {
        get
        {
            return ((!launched) || cameWhile((!NSApp.isActive), endedAgo: since(activatedAt)));
        }
    }

    private static TimeInterval? since(DateTimeOffset? date)
    {
        return date.map((__swiftArg9_0) => DateTimeOffset.UtcNow.timeIntervalSince(__swiftArg9_0));
    }

    public void application(NSApplication application, List<Uri> open)
    {
        if (!((!Store.testing)))
        {
            return;
        }
        foreach (var url in open)
        {
            Links.take(url);
        }
    }

    public bool applicationShouldHandleReopen(NSApplication sender, bool hasVisibleWindows)
    {
        if (!((!Store.testing)))
        {
            return false;
        }
        if (Browsers.reopening(anyShown: hasVisibleWindows))
        {
            Browsers.reopen(anyShown: hasVisibleWindows);
        }
        return true;
    }

    public bool applicationShouldTerminateAfterLastWindowClosed(NSApplication sender)
    {
        return false;
    }

    private void newWindow()
    {
        MainActor.assumeIsolated(() => Browsers.newWindow());
    }

    private void newPrivateTab()
    {
        MainActor.assumeIsolated(() => { Browsers.frontBrowser.newShyTab(); NSApp.activate(ignoringOtherApps: true); });
    }

    public static Browser land(Uri url)
    {
        var front = Browsers.ensureWindow();
        var browser = (front.routed(url) ?? front);
        arrive(url, @in: browser);
        return browser;
    }

    public static void arrived(Uri url, string? sender = null)
    {
        take(url, sender: sender);
    }

    private static bool takes(Uri url)
    {
        var scheme = (url.scheme?.lowercased() ?? "");
        return ((scheme.hasPrefix("http") || (scheme == "mailto")) || url.isFileURL);
    }

    private static bool little(Uri url, string? sender, pid_t? pid)
    {
        var prefs = Shared.prefs;
        var markdown = LocalMarkdown.accepts(url, enabled: prefs.localMarkdown);
        if ((SpaceRoutes.space(@for: url) != null))
        {
            return false;
        }
        if (prefs.linksFindTabs && goToOpen(url, includingSmallWindows: ((!markdown) && prefs.littleLinks), markdown: markdown))
        {
            return true;
        }
        if (markdown)
        {
            return false;
        }
        if (asksSpace(@for: url))
        {
            keepWindowsAway();
            LinkChooserPanel.shared.ask(url, sender: sender, pid: pid);
            return true;
        }
        if (!(prefs.littleLinks))
        {
            return false;
        }
        openLittle(url);
        return true;
    }

    private static bool asksSpace(Uri @for)
    {
        var prefs = Shared.prefs;
        return (((prefs.asksSpaceForLinks && prefs.usesSpaces) && new[] { "http", "https" }.contains((@for.scheme?.lowercased() ?? ""))) && (LinkChooserPanel.allRows.count > 1));
    }

    public static void openLittle(Uri url, Browser? @for = null)
    {
        keepWindowsAway();
        if ((!Store.testing))
        {
            StayBehind.smallWindowComing();
        }
        var browser = (@for.flatMap((__swiftArg18_0) => ((!__swiftArg18_0.isPopup) ? __swiftArg18_0 : null)) ?? Browsers.frontBrowser);
        LittleWindow.show(url, @for: browser);
    }

    private static void keepWindowsAway()
    {
        if (!(((!launched) || cameWhileHidden)))
        {
            return;
        }
        Browsers.keepAway();
        Browsers.putAway();
    }

    public static void openWebsite()
    {
        AboutWindow.close();
        land(website);
        if ((!Store.testing))
        {
            comeForward();
        }
    }
}
