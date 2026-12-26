// Generated from Sources/Search/UpdateNotice.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class UpdateNotice
{
    public static readonly string key = "update.notice";

    public static readonly string hiddenKey = "update.notice.hidden";

    public enum Kind
    {
        ready,
        waiting,
    }

    public static (Kind kind, long build)? shown(Updater updater, Preferences prefs)
    {
        return shown(updater.stage, on: prefs.showsUpdateReady, hidden: prefs.updateHiddenBuild);
    }
}

internal struct UpdateNoticeRow : View
{
    public UpdateNoticeRow() { }

    public Preferences prefs;

    private bool hovering = false;

    private View title(UpdateNotice.Kind kind)
    {
        return title(UpdateNotice.title(kind));
    }
}

internal struct UpdateNoticeTile : View
{
    public UpdateNoticeTile() { }

    public Preferences prefs;

    private bool hovering = false;
}

internal struct UpdateNoticePill : View
{
    public UpdateNoticePill() { }

    public Preferences prefs;

    private bool hovering = false;
}

private record struct UpdateNoticeCross(Action act) : View
{
    public Action act { get; init; } = act;
    private bool hovering = false;
}
