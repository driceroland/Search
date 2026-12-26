// Generated from Sources/Search/RecordingIndicator.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct RecordingLine(string id, string name, string what, bool dismissible = false)
{
    public string id { get; init; } = id;
    public string name { get; init; } = name;
    public string what { get; init; } = what;
}

internal sealed class RecordingIndicator : ObservableObject
{
    public List<RecordingLine> lines = new List<RecordingLine> {  };

    public Dictionary<string, string> dismissed = new Dictionary<string, string> {  };

    public Action<string>? onStop;

    private PillPanel? panel;

    private List<(WKWebView web, NSView? home)> hosted = new List<(WKWebView web, NSView? home)> {  };

    public void update(List<RecordingLine> lines, List<WKWebView> pages = new List<WKWebView> {  })
    {
        if ((this.lines != lines))
        {
            this.lines = lines;
        }
        var kept = dismissed.filter((id, what) => lines.contains((__swiftArg1_0) => ((__swiftArg1_0.id == id) && (__swiftArg1_0.what == what))));
        if ((kept != dismissed))
        {
            dismissed = kept;
        }
        var capturing = new Set(pages.map(ObjectIdentifier.init));
        foreach (var browser in Browsers.all)
        {
            foreach (var tab in browser.tabs)
            {
                var now = (tab.built.map((__swiftArg2_0) => capturing.contains(new ObjectIdentifier(__swiftArg2_0))) ?? false);
                if ((tab.recording != now))
                {
                    tab.recording = now;
                }
            }
        }
        settle();
    }

    public List<RecordingLine> shown
    {
        get
        {
            return lines.filter((__swiftArg3_0) => (dismissed[__swiftArg3_0.id] != __swiftArg3_0.what));
        }
    }

    public void stop(string id)
    {
        onStop(id);
    }

    private void settle()
    {
        hosted.removeAll((__swiftArg8_0) => (((__swiftArg8_0.web.superview == null) && (__swiftArg8_0.web.window == null)) && (!isLent)(__swiftArg8_0.web)));
        var wanted = ((!shown.isEmpty) || (!hosted.isEmpty));
        if (!(wanted))
        {
            panel?.orderOut(null);
            return;
        }
        var panel = ownPanel();
        panel.fit();
        if (!((!Store.testing)))
        {
            return;
        }
        if ((!panel.isVisible))
        {
            panel.orderFrontRegardless();
        }
    }

    private bool isLent(WKWebView web)
    {
        return (panel?.holds(web) == true);
    }

    private PillPanel ownPanel()
    {
        if ((panel is { } __swiftOptional9))
        {
            return __swiftOptional9;
        }
        var made = new PillPanel(indicator: this);
        panel = made;
        return made;
    }
}

private sealed class PillPanel : NSPanel
{
    private readonly NSHostingView<PillView> content;

    public void lend(WKWebView web)
    {
        web.frame = lending.bounds;
        lending.addSubview(web);
    }
}

internal struct PillView : View
{
    public RecordingIndicator indicator;
}
