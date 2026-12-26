// Generated from Sources/Search/Bench.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class Bench
{
    public static NSViewController? dropdownHeld;

    public static bool iconsHeld = false;

    public static (double ms, long rows) dropdownMade = (0, 0);

    private NSObjectProtocol? awake;

    private int listener = (-1);

    private DispatchSourceRead? accepting;

    private Dictionary<int, Client> clients = new Dictionary<int, Client> {  };

    public static Uri socket
    {
        get
        {
            return Store.@file("bench.sock");
        }
    }

    public bool running = false;

    public string? token;

    public static Dictionary<string, long> bodies = new Dictionary<string, long> {  };

    public static long foldCovers = 0;

    public static (ICloudSync sync, ICloudFolderEngine engine)? pair;

    public static void count(string name)
    {
        if (counting)
        {
            bodies(name, @default: 0) += 1;
        }
    }

    public static Dictionary<ObjectIdentifier, List<Bookmark.ID>> barHidden = new Dictionary<ObjectIdentifier, List<Bookmark.ID>> {  };

    public static Dictionary<Bookmark.ID, CGRect> barFrames = new Dictionary<Bookmark.ID, CGRect> {  };

    public static void barLaid(Bookmark.ID id, CGRect frame)
    {
        if (counting)
        {
            barFrames[id] = frame;
        }
    }

    public static Dictionary<Tab.ID, Action<bool>> hoverRows = new Dictionary<Tab.ID, Action<bool>> {  };

    public static List<PageView> heldPages = new List<PageView> {  };

    private static Dictionary<Tab.ID, long> hoverRowsShown = new Dictionary<Tab.ID, long> {  };

    public static void rowAppeared(Tab.ID id, Action<bool> hover)
    {
        if (!(counting))
        {
            return;
        }
        hoverRows[id] = hover;
        hoverRowsShown(id, @default: 0) += 1;
    }

    public static Dictionary<Tab.ID, Action<bool>> hoverPills = new Dictionary<Tab.ID, Action<bool>> {  };

    public static void pillAppeared(Tab.ID id, Action<bool> hover)
    {
        if (!(counting))
        {
            return;
        }
        hoverPills[id] = hover;
    }

    public static void pillDisappeared(Tab.ID id)
    {
        if (!(counting))
        {
            return;
        }
        hoverPills[id] = null;
    }

    public static void rowDisappeared(Tab.ID id)
    {
        if (!(counting))
        {
            return;
        }
        hoverRowsShown(id, @default: 1) -= 1;
        if ((hoverRowsShown[id] == 0))
        {
            hoverRows[id] = null;
            hoverRowsShown[id] = null;
        }
    }

    public static ushort keyCode(Character @for)
    {
        Dictionary<Character, ushort> codes = new Dictionary<Character, ushort> { ["a"] = 0, ["s"] = 1, ["d"] = 2, ["f"] = 3, ["h"] = 4, ["g"] = 5, ["z"] = 6, ["x"] = 7, ["c"] = 8, ["v"] = 9, ["b"] = 11, ["q"] = 12, ["w"] = 13, ["e"] = 14, ["r"] = 15, ["y"] = 16, ["t"] = 17, ["o"] = 31, ["u"] = 32, ["i"] = 34, ["p"] = 35, ["l"] = 37, ["j"] = 38, ["k"] = 40, ["n"] = 45, ["m"] = 46 };
        return (codes[new Character(@for.lowercased())] ?? 49);
    }

    public static class Consent
    {
        public static bool given
        {
            get
            {
                return mark.given;
            }
        }

        public static void grant()
        {
            mark.grant();
        }

        public static void revoke()
        {
            mark.revoke();
        }
    }

    private sealed class Client
    {
        public readonly int fd;

        private readonly DispatchSourceRead source;

        private readonly Action<Dictionary<string, Any>, Action> handle;

        private readonly Action<int> gone;

        private bool answered = false;

        public void drop()
        {
            if ((!source.isCancelled))
            {
                source.cancel();
            }
            close(fd);
            gone(fd);
        }
    }

    public static Dictionary<ObjectIdentifier, WeakView> lentFrom = new Dictionary<ObjectIdentifier, WeakView> {  };

    public sealed class WeakView
    {
        public WeakView(NSView? view)
        {
            this.view = view;
        }
    }

    private NSWindow? room
    {
        get
        {
            return PageRoom.shared.window;
        }
    }

    public static bool pagesShown = false;

    public static List<string> caught = new List<string> {  };

    private static List<NSObjectProtocol> watching = new List<NSObjectProtocol> {  };

    public static bool onScreen(NSWindow window)
    {
        return NSScreen.screens.contains((__swiftArg8_0) => __swiftArg8_0.frame.intersects(window.frame));
    }

    public static void keepOff(NSWindow window)
    {
        if (!(Store.testing && pagesShown))
        {
            return;
        }
        NSApp.hide(null);
        pagesShown = false;
    }

    public static void unwatchScreens()
    {
        watching.forEach(NotificationCenter.@default.removeObserver);
        watching.removeAll();
    }

    private NSWindow? hall;

    private void house(Tab tab)
    {
        PageRoom.shared.house(tab);
    }

    public static AIPage.Read? aiRead;

    private NSWindow makeRoom()
    {
        return PageRoom.shared.made();
    }

    private void shoot(Tab tab, Uri to, double? width, Action answer)
    {
        shoot(tab.web, to: to, width: width, answer);
    }
}

private sealed class LayoutRecord
{
    public List<Dictionary<string, Any>> seen = new List<Dictionary<string, Any>> {  };

    private Dictionary<string, List<long>>? last;

    private Timer? timer;

    private CFRunLoopObserver? observer;

    public LayoutRecord(Browser browser)
    {
        this.browser = browser;
    }
}

internal sealed class StandInLink : AppleLink
{
    public Action? onMessage;

    public Action? onEnd;

    public long starts = 0;

    public void start()
    {
        starts += 1;
    }

    public void send(Dictionary<string, Any> message)
    {
    }

    public void stop()
    {
    }
}
