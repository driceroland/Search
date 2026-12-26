// Generated from Sources/Search/LinkChooserPanel.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class LinkChooserPanel : ObservableObject
{
    public List<LinkChooser.Row> rows = new List<LinkChooser.Row> {  };

    public long marked = 0;

    public bool always = false;

    public bool alwaysShown = false;

    public string title = "";

    public string address = "";

    public string? site;

    public bool gone = false;

    public double? room;

    private Batch? batch;

    private LauncherPanel? panel;

    private List<Any> watching = new List<Any> {  };

    private record struct Batch(pid_t? pid, bool hidden, bool forward, bool opened = false)
    {
        public pid_t? pid { get; init; } = pid;
        public bool hidden { get; init; } = hidden;
        public bool forward { get; init; } = forward;
    }

    public Uri? link
    {
        get
        {
            return queue.current?.url;
        }
    }

    public long queued
    {
        get
        {
            return queue.behind;
        }
    }

    public void ask(Uri url, string? sender, pid_t? pid = null)
    {
        var waiting = (link != null);
        queue.add(url, sender: sender, pid: pid);
        if (!(waiting))
        {
            return start();
        }
        if ((panel?.isVisible != true))
        {
            present();
        }
    }

    public void launched()
    {
        if ((link != null))
        {
            present();
        }
    }

    public void choose(long row)
    {
        if (!(rows.indices.contains(row)))
        {
            return;
        }
        open(rows[row]);
    }

    public void cancel()
    {
        if (!((link != null)))
        {
            return;
        }
        next(handingBack: true);
    }

    private void listSpaces()
    {
        rows = Self.allRows;
        marked = LinkChooser.preselected(site: site, rows: rows, memory: Shared.prefs.linkChoices, front: Browsers.frontBrowser.spaceID);
    }

    public static List<LinkChooser.Row> allRows
    {
        get
        {
            return LinkChooser.rows(profiles: Profiles.shared.list.map((__swiftArg2_0) => (__swiftArg2_0.id, __swiftArg2_0.name)), spaces: (__swiftArg3_0) => Spaces.read(profile: __swiftArg3_0));
        }
    }

    private void mark(long by)
    {
        if (!((!rows.isEmpty)))
        {
            return;
        }
        marked = Math.Min(Math.Max((marked + by), 0), (rows.count - 1));
    }

    private void next(bool handingBack = false)
    {
        queue.finishCurrent();
        if ((queue.current == null))
        {
            finish(handingBack: handingBack);
        }
        else
        {
            start();
        }
    }

    private void present()
    {
        if (!((!Launcher.benchDriven) && Links.launched))
        {
            return;
        }
        room = LauncherPanel.room;
        var panel = (this.panel ?? makePanel());
        this.panel = panel;
        if (NSApp.isHidden)
        {
            NSApp.unhideWithoutActivation();
        }
        panel.present();
        watch();
    }

    private LauncherPanel makePanel()
    {
        var view = new NSHostingView(rootView: new LinkChooserView(chooser: this));
        return new LauncherPanel(size: view.fittingSize, content: view);
    }

    private void clickedOutside()
    {
        if (!((panel?.isVisible == true) && (link != null)))
        {
            return;
        }
        next(handingBack: false);
    }

    private bool makesRule
    {
        get
        {
            return (always && alwaysShown);
        }
    }

    private void remember(Guid space)
    {
        if (!((site is { } __swiftOptional5)))
        {
            return;
        }
        var prefs = Shared.prefs;
        prefs.linkChoices = LinkChooser.remembered(prefs.linkChoices, site: __swiftOptional5, space: space);
        if (makesRule)
        {
            SpaceRoutes.set(__swiftOptional5, to: space);
        }
    }

    private void lost()
    {
        gone = true;
        listSpaces();
    }
}

private struct LinkChooserView : View
{
    public LinkChooserPanel chooser;
}

private record struct SpaceRow(LinkChooser.Row row, bool marked) : View
{
    public LinkChooser.Row row { get; init; } = row;
    public bool marked { get; init; } = marked;
    private bool hovering = false;
}
