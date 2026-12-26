// Generated from Sources/Search/SettingsTransfer.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SettingsTransfer(long version = 1, string? look = null, bool? sidebar = null, string? sidebarPosition = null, bool? sidebarHides = null, bool? roomyTabs = null, bool? showsGroupColourBelowTabs = null, bool? compactTabStrip = null, bool? navigationOnLeft = null, bool? showsBookmarksBar = null, string? newTabPosition = null, bool? newTabAfterCurrent = null, bool? groupsCommandLinks = null, bool? sleepsTabs = null, bool? blocksAdsAndTrackers = null, bool? removesClickIDs = null, bool? sendsPrivacySignal = null, bool? usesCustomFilters = null, string? customFilters = null, List<string>? filterSubscriptions = null)
{
    public static readonly string fileFormat = "search-settings";

    private record struct Header(string format) : Decodable
    {
        public string format { get; init; } = format;
    }

    public static Self capture(Preferences prefs, CustomFilters filters)
    {
        return new Self(look: prefs.look.rawValue, sidebar: prefs.sidebar, sidebarPosition: prefs.sidePosition.rawValue, sidebarHides: prefs.sideHides, roomyTabs: prefs.roomyTabs, showsGroupColourBelowTabs: prefs.showsGroupColourBelowTabs, compactTabStrip: prefs.compactStrip, navigationOnLeft: prefs.navigationLeft, showsBookmarksBar: prefs.bookmarksBar, newTabPosition: prefs.newTabPlace.rawValue, newTabAfterCurrent: prefs.newTabAfterCurrent, groupsCommandLinks: prefs.groupsCommandLinks, sleepsTabs: prefs.sleepsTabs, blocksAdsAndTrackers: prefs.shielded, removesClickIDs: prefs.removesClickIDs, sendsPrivacySignal: prefs.sendsPrivacySignal, usesCustomFilters: filters.enabled, customFilters: filters.myFilters, filterSubscriptions: filters.lists);
    }

    public List<string> turnsOff(Preferences prefs, CustomFilters filters)
    {
        List<string> off = new List<string> {  };
        if (prefs.shielded && (blocksAdsAndTrackers == false))
        {
            off.append("Block ads and trackers");
        }
        if (prefs.removesClickIDs && (removesClickIDs == false))
        {
            off.append("Remove click trackers from links");
        }
        if (prefs.sendsPrivacySignal && (sendsPrivacySignal == false))
        {
            off.append("Tell sites not to sell or share your data");
        }
        if (filters.enabled && (usesCustomFilters == false))
        {
            off.append("your custom filters");
        }
        return off;
    }
}
