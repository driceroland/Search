// Generated from Sources/Search/OtherBrowsers.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct OtherBrowsers
{
    public record struct App(string id, string name, Uri path)
    {
        public string id { get; init; } = id;
        public string name { get; init; } = name;
        public Uri path { get; init; } = path;
    }

    public readonly Uri url;

    public readonly List<App> apps;

    private void open(App app)
    {
        if ((getenv("SEARCH_PROBE") != null))
        {
            Browser.handedOff.append(("browser: " + app.id));
            return;
        }
        NSWorkspace.shared.open(new[] { url }, withApplicationAt: app.path, configuration: new NSWorkspace.OpenConfiguration());
    }

    public View menu
    {
        get
        {
            return new Menu("Open in Another Browser", () => new ForEach(apps, (app) => new Button(app.name, () => open(app))));
        }
    }

    public NSMenuItem linkItem
    {
        get
        {
            var item = new NSMenuItem(title: "Open Link in Another Browser", action: null, keyEquivalent: "");
            var menu = new NSMenu();
            foreach (var app in apps)
            {
                menu.addItem(new Pick(app.name, () => open(app)));
            }
            item.submenu = menu;
            return item;
        }
    }

    private sealed class Pick : NSMenuItem
    {
        private readonly Action run;

        private void pick()
        {
            run();
        }
    }
}
