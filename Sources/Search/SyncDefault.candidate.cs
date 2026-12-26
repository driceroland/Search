// Generated from Sources/Search/SyncDefault.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class SyncDefault
{
    public static readonly string key = "icloud.default";

    public static readonly string @new = "new";

    public static readonly string existing = "existing";

    public static void settle(UserDefaults store, bool ranBefore)
    {
        if (!((store.@string(forKey: key) == null)))
        {
            return;
        }
        var before = (ranBefore || traces.contains)((__swiftArg1_0) => (store.@object(forKey: __swiftArg1_0) != null));
        store.set((before ? existing : @new), forKey: key);
    }

    public static bool isNew(UserDefaults store)
    {
        return (store.@string(forKey: key) == @new);
    }

    public static (bool sync, bool handoff) starts(bool @new, bool welcomed, bool syncOn, bool handoffOn)
    {
        return ((@new && (!welcomed)) ? (true, true) : (syncOn, handoffOn));
    }

    public static (bool sync, bool handoff) startsNow()
    {
        return starts(@new: isNew(Store.settings), welcomed: Shared.prefs.welcomed, syncOn: ICloudSync.shared.on, handoffOn: Shared.prefs.handoff);
    }

    public static void welcomeLeft(bool sync, bool handoff, Preferences prefs, ICloudSync icloud)
    {
        if ((prefs.handoff != handoff))
        {
            prefs.handoff = handoff;
        }
        if (sync && (!icloud.on))
        {
            icloud.turnOnOrWait();
        }
        if ((!sync) && icloud.on)
        {
            icloud.turnOff();
        }
    }
}
