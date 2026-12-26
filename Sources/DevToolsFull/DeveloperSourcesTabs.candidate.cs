// Generated from Sources/DevToolsFull/DeveloperSourcesTabs.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperSourceTabs : ObservableObject
{
    private static Dictionary<ObjectIdentifier, DeveloperSourceTabs> stores = new Dictionary<ObjectIdentifier, DeveloperSourceTabs> {  };

    public List<SourceResource> tabs = new List<SourceResource> {  };

    public bool searchShown = false;

    public long searchFocus = 0;

    private Dictionary<string, SourceDocument> documents = new Dictionary<string, SourceDocument> {  };

    public DeveloperSourceTabs(DeveloperToolsSession session)
    {
        this.session = session;
    }

    public void closeOthers(SourceResource resource)
    {
        foreach (var tab in tabs)
        {
            close(tab);
        }
        select(resource);
    }

    public void closeAll()
    {
        foreach (var tab in tabs)
        {
            close(tab);
        }
    }

    public void reload(string url)
    {
        documents[url] = null;
        unsaved.remove(url);
        objectWillChange.send();
    }

    public void showSearch()
    {
        searchShown = true;
        searchFocus += 1;
    }
}

private record struct DeveloperSourceTab(SourceResource resource, bool selected, bool unsaved, Action select, Action close, Action closeOthers, Action closeToRight, Action closeAll) : View
{
    public SourceResource resource { get; init; } = resource;
    public bool selected { get; init; } = selected;
    public bool unsaved { get; init; } = unsaved;
    public Action select { get; init; } = select;
    public Action close { get; init; } = close;
    public Action closeOthers { get; init; } = closeOthers;
    public Action closeToRight { get; init; } = closeToRight;
    public Action closeAll { get; init; } = closeAll;
    private bool hovering = false;
}

private record struct DeveloperMiddleClick(Action action) : NSViewRepresentable
{
    public Action action { get; init; } = action;
    public Catcher makeNSView(Context context)
    {
        var view = new Catcher();
        view.action = action;
        return view;
    }

    public void updateNSView(Catcher view, Context context)
    {
        view.action = action;
    }

    public sealed class Catcher : NSView
    {
        public Action? action;

        private static List<Weak> catchers = new List<Weak> {  };

        private static Any? monitor;
    }
}

internal record struct DeveloperSourcesKeyAnchor(DeveloperSourceTabs tabs) : NSViewRepresentable
{
    public DeveloperSourceTabs tabs { get; init; } = tabs;
    public Anchor makeNSView(Context context)
    {
        var view = new Anchor();
        view.tabs = tabs;
        return view;
    }

    public void updateNSView(Anchor view, Context context)
    {
        view.tabs = tabs;
    }

    public sealed class Anchor : NSView
    {
        private static List<Weak> anchors = new List<Weak> {  };
    }
}
