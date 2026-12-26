// Generated from Sources/Search/SiteLocation.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

private record struct GeolocationC(Func<Ref, Ref?> manager, Action<Ref, UnsafeRawPointer> setProvider, Func<double, double, double, double, bool, double, bool, double, bool, double, bool, double, Ref?> position, Action<Ref, Ref> changed, Action<Ref> failed, Action<Ref> release)
{
    public Func<Ref, Ref?> manager { get; init; } = manager;
    public Action<Ref, UnsafeRawPointer> setProvider { get; init; } = setProvider;
    public Func<double, double, double, double, bool, double, bool, double, bool, double, bool, double, Ref?> position { get; init; } = position;
    public Action<Ref, Ref> changed { get; init; } = changed;
    public Action<Ref> failed { get; init; } = failed;
    public Action<Ref> release { get; init; } = release;
}

internal sealed class SiteLocation
{
    public Func<Locating?> makeLocator = () => (Store.testing ? null : new CoreLocator());

    public Action? refused = () => Browsers.front?.announce("macOS isn't sharing your location with Search");

    private Locating? locator;

    private List<Ref> waiting = new List<Ref> {  };

    private bool precise = false;

    private bool told = false;

    private List<Ref> provided = new List<Ref> {  };

    public void stop(UnsafeRawPointer manager)
    {
        waiting.removeAll((__swiftArg5_0) => (__swiftArg5_0 == manager));
        if (waiting.isEmpty)
        {
            locator?.stop();
        }
    }

    public void setPrecise(bool on)
    {
        precise = on;
        locator?.precise = on;
    }

    private void refuse()
    {
        if ((!told))
        {
            told = true;
            refused();
        }
        fail();
    }
}
