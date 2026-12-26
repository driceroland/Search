// Generated from Sources/Search/Player.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Player
{
    public static readonly string still = "(function () {\n  var held = [];\n  document.querySelectorAll('audio, video').forEach(function (el) {\n    if (el.paused) return;\n    held.push(el);\n    el.pause();\n  });\n  window.__officeStilled = held;\n  return held.length;\n})()";

    public static readonly string again = "(function () {\n  var held = window.__officeStilled || [];\n  window.__officeStilled = null;\n  held.forEach(function (el) {\n    if (!el.paused || !el.isConnected) return;\n    var played = el.play();\n    if (played && played.catch) played.catch(function () {});\n  });\n  return held.length;\n})()";
}

internal struct PlayerHolds
{
    public PlayerHolds() { }

    private Dictionary<Tab.ID, long> counts = new Dictionary<Tab.ID, long> {  };

    public void begin(Tab.ID id)
    {
        counts(id, @default: 0) += 1;
    }

    public bool held(Tab.ID id)
    {
        return (counts[id] != null);
    }
}

partial class Browser
{
    public Tab? player
    {
        get
        {
            return players.first;
        }
    }

    public void heard(Tab tab, bool noisy, bool stilled)
    {
        if (noisy)
        {
            if (!((sounding.last != tab.id)))
            {
                return;
            }
            sounding.removeAll((__swiftArg2_0) => (__swiftArg2_0 == tab.id));
            sounding.append(tab.id);
        }
        else
        {
            if ((!stilled))
            {
                sounding.removeAll((__swiftArg3_0) => (__swiftArg3_0 == tab.id));
            }
        }
    }
}

internal struct PlayerRow : View
{
    public PlayerRow() { }

    public Browser browser;

    public Preferences prefs;

    public Tab tab;

    private bool hovering = false;
}

private record struct PlayerButton(string symbol, string help, Action act) : View
{
    public string symbol { get; init; } = symbol;
    public string help { get; init; } = help;
    public Action act { get; init; } = act;
    private bool hovering = false;
}
