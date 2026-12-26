// Generated from Sources/Search/Screenshots.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class Screenshots : ObservableObject
{
    public Uri? refused;

    public Uri? folder;

    private DispatchSourceFileSystemObject? source;

    private bool pending = false;

    public Action<Keep> add = (__swiftArg1_0) => Loot.of((Browsers.front?.profileID ?? Profile.personalID)).add(__swiftArg1_0);

    private long generation = 0;

    public static readonly HashSet<string> kinds = new[] { "png", "jpg", "jpeg", "heic", "tiff", "tif", "gif", "pdf", "bmp" };
}

internal struct ScreenshotsSwitch : View
{
    public ScreenshotsSwitch() { }

    public Preferences prefs;
}
