// Generated from Sources/Search/Recall.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class When
{
    public static string said(DateTimeOffset date)
    {
        return ago.localizedString(@for: date, relativeTo: DateTimeOffset.UtcNow);
    }

    private static readonly DateFormatter plain = () => { var formatter = new DateFormatter(); formatter.dateFormat = "d MMMM"; return formatter; }();

    public static string clock(DateTimeOffset date)
    {
        return hour.@string(from: date);
    }

    public static string day(DateTimeOffset date)
    {
        var calendar = Calendar.current;
        if (calendar.isDateInToday(date))
        {
            return "Today";
        }
        if (calendar.isDateInYesterday(date))
        {
            return "Yesterday";
        }
        return plain.@string(from: date);
    }
}

internal struct HistoryPanel : View
{
    public HistoryPanel() { }

    public Browser browser;

    private bool hunting;

    private List<History.Trace> traces = new List<History.Trace> {  };

    private List<Listed> lines = new List<Listed> {  };

    private Guid? clearsIn;

    private History.Span clearsSpan = History.Span.all;

    private bool picking = false;

    private string? pickAnchor;

    private void stopPicking()
    {
        withAnimation(Motion.quick, () => { picking = false; picked.removeAll(); pickAnchor = null; });
    }

    private void forgetPicked()
    {
        var keys = picked;
        if (!((!keys.isEmpty)))
        {
            return;
        }
        browser.history.forget(keys: keys);
        stopPicking();
        refresh();
    }

    public record struct Listed(string id, Kind kind)
    {
        public string id { get; init; } = id;
        public Kind kind { get; init; } = kind;
    }

    public record struct Slice(bool first, bool last, double inset = 0) : InsettableShape
    {
        public bool first { get; init; } = first;
        public bool last { get; init; } = last;
    }

    private record struct Row(History.Trace trace, bool picking, bool picked, Action go, Action<bool> newTab, Action forget, Action activatePick, Action rememberAnchor) : View
    {
        public History.Trace trace { get; init; } = trace;
        public bool picking { get; init; } = picking;
        public bool picked { get; init; } = picked;
        public Action go { get; init; } = go;
        public Action<bool> newTab { get; init; } = newTab;
        public Action forget { get; init; } = forget;
        public Action activatePick { get; init; } = activatePick;
        public Action rememberAnchor { get; init; } = rememberAnchor;
        private bool hovering = false;
    }
}

internal struct DownloadsPanel : View
{
    public Browser browser;

    public Loot loot;

    public Fetches fetches;

    public readonly bool compact;

    public readonly Action? close;

    public DownloadsPanel(Browser browser, Loot loot, bool compact = false, Action? close = null)
    {
        this.browser = browser;
        this.loot = loot;
        this.fetches = browser.fetches;
        this.compact = compact;
        this.close = close;
    }

    public View body
    {
        get
        {
            if (compact)
            {
                small;
            }
            else
            {
                plate;
            }
        }
    }

    private List<FetchEntry> current
    {
        get
        {
            return fetches.entries.filter((__swiftArg11_0) => (__swiftArg11_0.profile == browser.profileID));
        }
    }

    private record struct FetchRow(Action pause, Action resume, Action retry, Action cancel) : View
    {
        public Action pause { get; init; } = pause;
        public Action resume { get; init; } = resume;
        public Action retry { get; init; } = retry;
        public Action cancel { get; init; } = cancel;
        public FetchEntry entry;

        public Preferences prefs;

        private bool hasControls
        {
            get
            {
                return ((!iconsBeside) || retryShown);
            }
        }
    }

    private record struct KeptRow(Keep keep, Action open, Action reveal, Action forget) : View
    {
        public Keep keep { get; init; } = keep;
        public Action open { get; init; } = open;
        public Action reveal { get; init; } = reveal;
        public Action forget { get; init; } = forget;
        public Preferences prefs;

        private bool hovering = false;
    }

    private record struct DragOut(Keep keep) : ViewModifier
    {
        public Keep keep { get; init; } = keep;
    }

    private record struct CopyAddress(string address) : View
    {
        public string address { get; init; } = address;
    }
}
