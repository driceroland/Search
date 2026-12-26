// Generated from Sources/Search/Little.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class LittleWindow : NSObject, NSWindowDelegate
{
    private static List<LittleWindow> open = new List<LittleWindow> {  };

    public readonly Tab tab;

    public bool lifted = false;

    public Guid? liftedSpace;

    public readonly Guid? chosenSpace;

    public readonly Guid loadedSpace;

    private readonly NSWindow window;

    private bool kept = false;

    private bool cascaded = false;

    public static void show(Uri url, Browser @for, bool front = true, Guid? space = null)
    {
        var tab = new Tab(configuration: Web.configuration(space: (space ?? @for.spaceID)));
        @for.prepare(tab);
        tab.go(to: url);
        show(tab, @for: @for, front: front, space: space);
    }

    public void close()
    {
        window.performClose(null);
    }

    public NSView? contentView
    {
        get
        {
            return window.contentView;
        }
    }

    public long windowNumber
    {
        get
        {
            return window.windowNumber;
        }
    }

    public string? said
    {
        get
        {
            return note.text;
        }
    }

    public static LittleWindow? holding(Tab.ID id)
    {
        return open.first((__swiftArg3_0) => (__swiftArg3_0.tab.id == id));
    }

    private Guid? space(Browser @in)
    {
        if (!(lifted && (liftedSpace is { } __swiftOptional5)))
        {
            return null;
        }
        return (@in.spaces.contains((__swiftArg6_0) => (__swiftArg6_0.id == __swiftOptional5)) ? __swiftOptional5 : @in.spaceID);
    }

    public static Tab.ID? fronted;

    public static Tab.ID? printed;

    public pid_t? cameOver;

    private TimeInterval cameOverAt = 0;

    public void came(pid_t? over, TimeInterval at = ProcessInfo.processInfo.systemUptime)
    {
        cameOver = over;
        cameOverAt = at;
    }

    public static void browserWindowBecameKey(TimeInterval now = ProcessInfo.processInfo.systemUptime)
    {
        foreach (var little in open)
        {
            little.cameOver = null;
        }
    }

    public static pid_t? handedBack;

    private static List<Any> watching = new List<Any> {  };

    private static Any? keys;

    private static List<NSEvent> passed = new List<NSEvent> {  };

    public Guid? home
    {
        get
        {
            return (chosenSpace ?? Browsers.frontBrowser.spaceID);
        }
    }

    private Browser? destination()
    {
        if (!((chosenSpace is { } __swiftOptional19)))
        {
            return Browsers.ensureWindow();
        }
        return Browsers.window(showing: __swiftOptional19);
    }

    private static NSScreen? screen
    {
        get
        {
            var mouse = NSEvent.mouseLocation;
            return (NSScreen.screens.first((__swiftArg21_0) => new NSMouseInRect(mouse, __swiftArg21_0.frame, false)) ?? NSScreen.main);
        }
    }

    public void windowDidMove(Notification notification)
    {
        if (!(window.isVisible))
        {
            return;
        }
        cascaded = false;
        rememberFrame();
    }

    public void windowDidEndLiveResize(Notification notification)
    {
        cascaded = false;
        rememberFrame();
    }
}

internal record struct LittleView(LittleNote? note, Action? keep, Action<Guid>? keepIn, LittleSpaces? spaces, Func<Guid?> home, Browser? cards) : View
{
    public Action? keep { get; init; } = keep;
    public Tab tab;

    private bool underLine
    {
        get
        {
            return ((keep != null) && LittleGlass.on);
        }
    }
}

private record struct LittleTitleStrip(LittleSpaces? spaces) : View
{
    public LittleSpaces? spaces { get; init; } = spaces;
    public View body
    {
        get
        {
            if ((spaces is { } __swiftOptional27))
            {
                new Watching(spaces: __swiftOptional27);
            }
            else
            {
                new DragStrip();
            }
        }
    }

    private struct Watching : View
    {
        public LittleSpaces spaces;

        public View body
        {
            get
            {
                if ((!spaces.open))
                {
                    new DragStrip();
                }
            }
        }
    }
}

internal static class LittleGlass
{
    public record struct Band(bool on) : ViewModifier
    {
        public bool on { get; init; } = on;
        private struct Blur : NSViewRepresentable
        {
            public Backdrop makeNSView(Context context)
            {
                return new Backdrop();
            }

            public void updateNSView(Backdrop view, Context context)
            {
            }
        }
    }
}

internal record struct OpenInPill(Action keep, Guid? home) : View
{
    public Action keep { get; init; } = keep;
    public Guid? home { get; init; } = home;
    public LittleSpaces spaces;

    private Part? hovering;

    private enum Part
    {
        open,
        more,
    }
}

internal sealed class LittleSpaces : ObservableObject
{
    public static bool shortcutAvailable
    {
        get
        {
            return (ShortcutStore.shared.customCommand(on: shortcut) == null);
        }
    }

    public bool open = false;

    public Guid? marked;

    public void toggle()
    {
        open.toggle();
        marked = null;
    }

    public void close()
    {
        open = false;
        marked = null;
    }

    public static readonly double longest = 200;
}

internal record struct LittleSpacesMenu(Guid? home, Action<Guid> pick) : View
{
    public Guid? home { get; init; } = home;
    public Action<Guid> pick { get; init; } = pick;
    public LittleSpaces spaces;

    private Guid? hovering;

    private static readonly double size = 13;

    private static readonly double row = 26;

    private static readonly double header = 22;

    private static readonly double inset = 5;
}

internal sealed class LittleNote : ObservableObject
{
    public string? text;

    private DispatchWorkItem? hush;
}

private struct LittleToast : View
{
    public LittleNote note;
}

internal struct PopupWindowView : View
{
    public Browser browser;
}
