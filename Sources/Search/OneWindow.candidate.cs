// Generated from Sources/Search/OneWindow.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class OneWindow
{
    public static bool on
    {
        get
        {
            return (Shared.prefs.profilesInOneWindow && Profiles.shared.several);
        }
    }

    public static Browser? head(Browser of)
    {
        if (!((of.mergeID != null)))
        {
            return null;
        }
        return ((new[] { of } + siblings)(of: of)).first((__swiftArg2_0) => (!__swiftArg2_0.tucked));
    }

    private static Dictionary<ObjectIdentifier, NSRect> ownFrames = new Dictionary<ObjectIdentifier, NSRect> {  };

    public static NSRect ownFrame(NSWindow of)
    {
        return (ownFrames[new ObjectIdentifier(of)] ?? of.frame);
    }

    public static void dropOwnFrame(NSWindow window)
    {
        ownFrames[new ObjectIdentifier(window)] = null;
    }

    public static void onActiveSpace(NSWindow window, NSWindow? after, Action show)
    {
        var kept = window.collectionBehavior;
        if (!((after?.isOnActiveSpace ?? true)))
        {
            return show();
        }
        var joining = joiningActiveSpace(kept);
        window.collectionBehavior = joining;
        show();
        DispatchQueue.main.async(() => { if ((window.collectionBehavior == joining)) {     window.collectionBehavior = kept; } });
    }
}

private sealed class FullScreenTurn
{
    private static List<FullScreenTurn> waiting = new List<FullScreenTurn> {  };

    private NSObjectProtocol? token;

    private Action? then;
}

partial class Browser
{
    public bool merges
    {
        get
        {
            return (OneWindow.on && regularWindow);
        }
    }

    public List<Space> everySpace
    {
        get
        {
            if (!(merges))
            {
                return spaces;
            }
            return Profiles.shared.list.flatMap((__swiftArg11_0) => ((__swiftArg11_0.id == profileID) ? spaces : Spaces.read(profile: __swiftArg11_0.id)));
        }
    }

    public bool drawsPage(long after)
    {
        return ((after < spaces.count) && (((((after + 1) < spaces.count) || makingSpace) || (((profileBeyond(1) == null) && (!spacesWrap))))));
    }
}

internal static class FrameHold
{
    private static Dictionary<ObjectIdentifier, (NSRect frame, TimeInterval until, NSObjectProtocol watch)> held = new Dictionary<ObjectIdentifier, (NSRect frame, TimeInterval until, NSObjectProtocol watch)> {  };

    public static readonly TimeInterval span = 0.8;

    public static bool isHeld(ObjectIdentifier key)
    {
        return (held[key] != null);
    }
}
