// Generated from Sources/Search/Scripting.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class ScriptTab : NSObject
{
    private readonly Tab tab;

    private readonly long index;

    public ScriptTab(Tab tab, long index, NSWindow @in)
    {
        this.tab = tab;
        this.index = index;
        this.window = @in;
    }
}

internal sealed class ScriptProfile : NSObject
{
    public readonly Guid profileID;

    public ScriptProfile(Guid id)
    {
        profileID = id;
    }

    public string uniqueID
    {
        get
        {
            return profileID.uuidString;
        }
    }

    public string name
    {
        get
        {
            return Profiles.shared.profile(profileID).name;
        }
    }
}
