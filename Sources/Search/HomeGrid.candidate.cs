// Generated from Sources/Search/HomeGrid.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct HomeGrid : View
{
    public readonly Browser browser;

    private FieldState typing;

    private Preferences prefs;

    public HomeGrid(Browser browser)
    {
        this.browser = browser;
        typing = browser.typing;
        prefs = browser.prefs;
    }

    public static bool showsSites(Browser browser, bool preview = false)
    {
        return (preview || (((browser.active?.isBlank == true) && browser.typing.typed.isEmpty)));
    }

    public static double height(Browser browser)
    {
        if (browser.prefs.homeTiles)
        {
            return HomeTiles.height(browser);
        }
        if (!(browser.prefs.homeGrid && showsSites(browser)))
        {
            return 0;
        }
        var count = browser.bookmarks.homeSites.count;
        if (!((count > 0)))
        {
            return 0;
        }
        var rows = checked((double)((((count + 3)) / 4)));
        return ((rows * 50) + (((rows - 1)) * 8));
    }
}
