// Generated from Sources/Search/ExtensionReturnNavigation.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class ExtensionReturnNavigation
{
    private WKNavigation? navigation;

    private Uri? serverOrigin;

    private Uri? candidate;

    private Uri? requested;

    public long revision = 0;

    public Uri? ruleSource(WKNavigationAction @for)
    {
        try
        {
            if (!((@for.targetFrame?.isMainFrame == true)))
            {
                return null;
            }
            return requested;
        }
        finally
        {
            requested = null;
        }
    }

    public void started(WKNavigation navigation, Uri? at)
    {
        this.navigation = navigation;
        serverOrigin = Self.httpsOrigin(at);
        candidate = null;
    }
}
