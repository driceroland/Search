// Generated from Sources/Search/ShieldSettings.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct ShieldSettings : View
{
    public ShieldSettings() { }

    private string site = "";

    private string listURL = "";

    private string draft = "";

    private string? newSite
    {
        get
        {
            return Shield.normalizedHost(site).flatMap((__swiftArg1_0) => (shield.paused.contains(__swiftArg1_0) ? null : __swiftArg1_0));
        }
    }

    private Uri? newList
    {
        get
        {
            return CustomFilters.subscriptionURL(listURL).flatMap((__swiftArg2_0) => (custom.lists.contains(__swiftArg2_0.absoluteString) ? null : __swiftArg2_0));
        }
    }
}
