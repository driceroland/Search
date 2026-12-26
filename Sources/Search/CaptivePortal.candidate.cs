// Generated from Sources/Search/CaptivePortal.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class CaptivePortal : ObservableObject
{
    public Uri? portalURL;

    public bool isBehindPortal = false;

    private NWPathMonitor? monitor;

    private Task<bool, Never>? running;

    private bool pathUp = true;

    private bool started = false;

    private Uri? remembered;

    private CaptivePortal()
    {
    }

    public bool isOn
    {
        get
        {
            return started;
        }
    }

    public void setEnabled(bool on)
    {
        if (on)
        {
            start();
        }
        else
        {
            stop();
        }
    }

    public async Task<bool> confirm()
    {
        if (!(started && pathUp))
        {
            return false;
        }
        if ((DateTimeOffset.UtcNow.timeIntervalSince(lastRun) < 2))
        {
            return isBehindPortal;
        }
        return await run(force: false);
    }

    public bool mayBeIntercepted(string host)
    {
        var host = host.lowercased();
        if (!(host.contains(".") && (!isPortalHost)(host)))
        {
            return false;
        }
        if ((host.contains(":") || host.allSatisfy((__swiftArg1_0) => (__swiftArg1_0.isNumber || (__swiftArg1_0 == ".")))))
        {
            return false;
        }
        foreach (var suffix in new[] { ".local", ".lan", ".home", ".internal", ".localdomain", ".home.arpa" })
        {
            return false;
        }
        return true;
    }

    public void openPortal(Browser @in)
    {
        var url = (portalURL ?? (remembered ?? Self.fallbackURL));
        var tab = @in.open(url, foreground: true);
        openedFromBar.insert(tab.id);
    }

    public void dismiss()
    {
        portalURL = null;
    }
}
