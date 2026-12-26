// Generated from Sources/Search/Pinless.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public bool hidesPins
    {
        get
        {
            return (pinless && regularWindow);
        }
    }

    public bool hides(Tab tab)
    {
        return (hidesPins && (tab.pin != null));
    }

    public List<Tab> drawnTabs
    {
        get
        {
            return (hidesPins ? displayedTabs.filter((__swiftArg1_0) => (__swiftArg1_0.pin == null)) : displayedTabs);
        }
    }

    public bool offersPinless
    {
        get
        {
            return (prefs.tabsOutPinless || pinless);
        }
    }

    public string pinlessTitle
    {
        get
        {
            return Browser.pinlessTitle(pinless);
        }
    }

    public static string pinlessTitle(bool pinless)
    {
        return (pinless ? "Show Pins in This Window" : "Hide Pins in This Window");
    }

    public void togglePinless()
    {
        if (!(regularWindow))
        {
            return;
        }
        pinless.toggle();
    }

    public WindowRecord newWindowRecord()
    {
        var @record = new WindowRecord(space: spaceID);
        if (prefs.tabsOutPinless && regularWindow)
        {
            @record.pinless = true;
        }
        return @record;
    }
}
