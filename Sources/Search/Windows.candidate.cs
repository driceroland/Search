// Generated from Sources/Search/Windows.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct WindowRecord
{
    public string? frame;

    public Guid space = Space.firstID;

    public Dictionary<string, Session.Shape> rows = new Dictionary<string, Session.Shape> {  };

    public Guid? merge;

    public bool? tucked;

    public bool? folded;

    public bool? pinless;

    public Guid? sharedPinOwner;

    public WindowRecord(Guid space = Space.firstID)
    {
        this.space = space;
    }

    public NSRect? rect
    {
        get
        {
            return frame.map(NSRectFromString).flatMap((__swiftArg1_0) => (((__swiftArg1_0.width > 100) && (__swiftArg1_0.height > 100)) ? __swiftArg1_0 : null));
        }
    }
}

internal sealed class Front : ObservableObject
{
    public Browser? browser;

    private AnyCancellable? relay;
}

internal sealed class BrowserView : NSHostingView<ContentView>
{
    public Browser browser
    {
        get
        {
            return rootView.browser;
        }
    }

    private long layingOut = 0;

    private bool constraintsDue = false;

    private long markedThisTurn = 0;

    public static readonly long marksPerTurn = 8;

    public void duringLayout(Action body)
    {
        layingOut += 1;
        try
        {
            body();
        }
        finally
        {
            layingOut -= 1;
        }
    }
}

internal class WindowSlot : NSView
{
    public Browser browser;

    private Action? move;

    private Action? reveal;

    public bool revealing
    {
        get
        {
            return (reveal != null);
        }
    }

    private bool madeOnce = false;

    public void endMove()
    {
        move();
    }

    public void revealComing()
    {
        var reveal = reveal;
        this.reveal = null;
        reveal();
    }

    private void take(Browser browser)
    {
        this.browser = browser;
    }
}

internal sealed class SceneSlot : WindowSlot
{
    public void refresh()
    {
        var fresh = new Browser(@record: new WindowRecord(space: (Browsers.front?.spaceID ?? Space.firstID)));
        fresh.inScene = true;
        hold(fresh);
    }
}

internal static class Browsers
{
    public static List<Browser> all = new List<Browser> {  };

    private static Dictionary<ObjectIdentifier, NSWindow> frames = new Dictionary<ObjectIdentifier, NSWindow> {  };

    public static List<(WindowRecord @record, DateTimeOffset at)> closed = new List<(WindowRecord @record, DateTimeOffset at)> {  };

    public static Browser? primary
    {
        get
        {
            return all.first((__swiftArg5_0) => __swiftArg5_0.regularWindow);
        }
    }

    public static Browser? front
    {
        get
        {
            return (Front.shared.browser ?? all.last);
        }
    }

    public static Browser acting
    {
        get
        {
            return (front ?? SceneSlot.shared.browser);
        }
    }

    public static Browser? nextFront(List<Browser> @in)
    {
        return (@in.last((__swiftArg11_0) => (__swiftArg11_0.isOpen && __swiftArg11_0.regularWindow)) ?? @in.last)((__swiftArg12_0) => __swiftArg12_0.regularWindow);
    }

    public static void newWindow()
    {
        var prefs = Shared.prefs;
        if (prefs.newTabsArePrivate && prefs.privateTabsInSeparateWindow)
        {
            var profile = (front?.profileID ?? Spaces.profile(of: Spaces.current));
            privateWindow(profile: profile, (__swiftArg15_0) => __swiftArg15_0.newShyTab());
            return;
        }
        var window = regularWindowForNew();
        if (prefs.newTabsArePrivate)
        {
            window?.beginPrivate();
        }
    }

    public static Browser? holding(Tab tab)
    {
        return all.first((browser) => browser.tabs.contains((__swiftArg17_0) => (__swiftArg17_0.id == tab.id)));
    }

    public static bool everShown = false;

    public enum LaunchRecovery
    {
        none,
        summon,
        front,
    }

    public static List<NSWindow> browserWindows(List<NSWindow> @in)
    {
        return @in.filter((__swiftArg22_0) => isBrowserWindow(__swiftArg22_0));
    }

    public static NSRect popupFrame(double? width, double? height, NSRect on)
    {
        var width = Math.Min(Math.Max((width.flatMap((__swiftArg26_0) => (__swiftArg26_0.isFinite ? __swiftArg26_0 : null)) ?? 480), 200), on.width);
        var height = Math.Min(Math.Max((height.flatMap((__swiftArg27_0) => (__swiftArg27_0.isFinite ? __swiftArg27_0 : null)) ?? 600), 150), on.height);
        return new NSRect(x: (on.midX - (width / 2)), y: (on.midY - (height / 2)), width: width, height: height);
    }

    public static bool keptAway = false;

    private static List<NSWindow> away = new List<NSWindow> {  };

    private static Any? unhiding;

    public static void putAway()
    {
        if (!(keptAway))
        {
            return;
        }
        foreach (var window in NSApp.windows)
        {
            window.orderOut(null);
            if ((!isAway)(window))
            {
                away.append(window);
            }
        }
    }

    public static void closePopups(string of, List<Browser> @in)
    {
        foreach (var browser in @in)
        {
            browser.window?.close();
        }
    }

    public static bool quitting = false;

    public static void forgetClosed(HashSet<Guid> spaces, DateTimeOffset? since)
    {
        closed.removeAll((window) => (spaces.contains(window.@record.space) && ((since.map((__swiftArg32_0) => (window.at >= __swiftArg32_0)) ?? true))));
    }

    public static DateTimeOffset? lastClosedAt
    {
        get
        {
            return closed.last?.at;
        }
    }

    private static Uri @file
    {
        get
        {
            return Store.@file("windows.json");
        }
    }

    public static List<Browser> saved
    {
        get
        {
            return all.filter((__swiftArg34_0) => __swiftArg34_0.regularWindow);
        }
    }

    private static bool saving = false;

    public static void restoreOnce()
    {
        if (!((!restored)))
        {
            return;
        }
        restored = true;
        restore();
    }

    private static bool restored = false;

    public static void flush()
    {
        foreach (var browser in all)
        {
            browser.flushSession();
        }
        save(now: true);
        Profiles.flushHistories();
        Spaces.flushHistories();
        Favicons.shared.flush();
    }

    private static long fitTuckedTicket = 0;
}

partial class Browser
{
    public string windowName
    {
        get
        {
            var page = (active.map((__swiftArg39_0) => (__swiftArg39_0.isBlank ? "New Tab" : __swiftArg39_0.label)) ?? "Window");
            var name = ((privateWindow ? $"{(page)} — Private" : prefs.usesSpaces) ? $"{(page)} — {(space.name)}" : page);
            if (Profiles.shared.several)
            {
                name += $" ({(Profiles.shared.profile(profileID).name)})";
            }
            return name;
        }
    }
}
