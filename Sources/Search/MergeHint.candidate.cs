// Generated from Sources/Search/MergeHint.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SidebarRowTarget(Browser browser, Tab tab, bool splitView, Action close) : NSViewRepresentable
{
    public Browser browser { get; init; } = browser;
    public Tab tab { get; init; } = tab;
    public bool splitView { get; init; } = splitView;
    public Action close { get; init; } = close;
    public Row makeNSView(Context context)
    {
        return new Row();
    }

    public void updateNSView(Row view, Context context)
    {
        view.act = close;
        if (splitView)
        {
            if ((view.browser == null))
            {
                TabDrag.shared.register(view);
            }
            view.browser = browser;
            view.tab = tab;
        }
        else
        {
            if ((view.browser != null))
            {
                TabDrag.shared.unregister(view);
                view.browser = null;
                view.tab = null;
            }
        }
    }

    public static void dismantleNSView(Row view, void coordinator)
    {
        TabDrag.shared.unregister(view);
    }
}

internal record struct MergeHint(Tab tab) : View
{
    public Tab tab { get; init; } = tab;
    public Browser browser;

    private record struct Half(double sideTitle, bool carried) : View
    {
        public double sideTitle { get; init; } = sideTitle;
        public bool carried { get; init; } = carried;
        public Tab tab;
    }
}
