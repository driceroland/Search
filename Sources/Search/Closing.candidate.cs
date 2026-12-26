// Generated from Sources/Search/Closing.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public string? stays(Tab because)
    {
        if (visibleTabIDs.contains(because.id))
        {
            return "on screen";
        }
        if (twinOnScreen(because))
        {
            return "on screen in another window";
        }
        if ((because.pin != null))
        {
            return "pinned";
        }
        if ((because.name != null))
        {
            return "named";
        }
        if ((because.groupID != null))
        {
            return "in a group";
        }
        if (because.shy)
        {
            return "private";
        }
        if (because.bench)
        {
            return "a bench tab";
        }
        if (because.isBlank)
        {
            return "blank";
        }
        return busy(because);
    }
}
