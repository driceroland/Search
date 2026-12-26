// Generated from Sources/Search/Sleep.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal enum SleepPace
{
    later,
    normal,
    sooner,
}

internal static class SleepPaceRawValues
{
    public static string RawValue(SleepPace value) => value switch
    {
        SleepPace.later => "later",
        SleepPace.normal => "normal",
        SleepPace.sooner => "sooner",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

partial class Browser
{
    public static TimeInterval sleepAfter
    {
        get
        {
            var set = Store.settings.@double(forKey: "sleep.after");
            if ((set > 0))
            {
                return set;
            }
            var wait = SleepPace.chosen.wait;
            return (Motion.savingPower ? Math.Min(wait, SleepPace.sooner.wait) : wait);
        }
    }

    public static readonly string typedReason = "holding something typed";

    public static void askSleepTyped(Action then, Action? cancelled = null)
    {
        Ask.sure("Put Tab to Sleep?", detail: "This page may have text that isn’t saved yet. Put it to sleep anyway?", confirm: "Put to Sleep", then: then, cancelled: cancelled);
    }

    public bool savesByItself(Tab tab)
    {
        return ((prefs.sleepsSelfSaving && (!tab.shy)) && Browser.savesByItself(tab.address));
    }
}

internal static class KeptSession
{
    private static readonly string read = "(() => {\n  try {\n    const s = sessionStorage;\n    if (!s.length) return null;\n    const items = [];\n    for (let i = 0; i < s.length; i++) { const k = s.key(i); items.push([k, s.getItem(k)]); }\n    return JSON.stringify([location.origin, items]);\n  } catch (e) { return null; }\n})()";
}

internal static class KeptPlace
{
    private static readonly string read = "(() => {\n  try {\n    const view = innerWidth * innerHeight;\n    let best = null, area = 0;\n    const walk = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_ELEMENT);\n    for (let el = walk.currentNode, n = 0; el && n < 60000; el = walk.nextNode(), n++) {\n      if (el === document.body || el === document.documentElement) continue;\n      // A reversed list scrolls up from zero, and a right-to-left box scrolls left.\n      if (!el.scrollTop && !el.scrollLeft) continue;\n      const a = el.clientWidth * el.clientHeight;\n      if (a > area) { best = el; area = a; }\n    }\n    // Not a menu or a list off to the side: a quarter of the page at least.\n    if (!best || area < view / 4) return null;\n    const step = (el) => {\n      let i = 1;\n      for (let s = el.previousElementSibling; s; s = s.previousElementSibling) if (s.tagName === el.tagName) i++;\n      return el.tagName.toLowerCase() + ':nth-of-type(' + i + ')';\n    };\n    const parts = [];\n    let el = best;\n    for (; el && el !== document.documentElement; el = el.parentElement) {\n      if (el.id && document.querySelectorAll('#' + CSS.escape(el.id)).length === 1) {\n        parts.unshift('#' + CSS.escape(el.id));\n        break;\n      }\n      parts.unshift(step(el));\n    }\n    if (!el || el === document.documentElement) parts.unshift('html');\n    const classes = [...best.classList].map((c) => '.' + CSS.escape(c)).join('');\n    const like = classes ? best.tagName.toLowerCase() + classes : '';\n    return JSON.stringify([location.href, parts.join(' > '), like, best.scrollTop, best.scrollLeft]);\n  } catch (e) { return null; }\n})()";
}
