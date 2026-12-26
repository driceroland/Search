namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal void RememberPopup(Tab tab, Uri? url)
    {
        if (!tab.Popups.Note(url) || closed || !browser.Space.Tabs.Contains(tab)) return;
        DrawChrome();
        if (Active == tab) Status("Pop-up blocked. Select the pop-up icon on the tab to review it.");
    }

    private Button PopupSign(Tab tab)
    {
        Button? sign = null;
        sign = Design.Button(Design.Icon("\uE8A7", "Muted", 11), "Blocked pop-ups", () =>
        {
            if (web.GetValueOrDefault(tab.Id) is not { } target) return;
            var panel = new StackPanel();
            panel.Children.Add(Design.Text("Blocked pop-ups", "Ink", 14));
            PopupChoices(panel, target);
            ShowCard(panel, sign, 320);
        });
        sign.Padding = new Thickness(1);
        sign.Width = 18;
        sign.MinHeight = 17;
        return sign;
    }

    private void PopupChoices(Panel panel, TabPage target)
    {
        var tab = target.Tab;
        var requests = tab.Popups;
        foreach (var item in requests.Requests.Reverse())
        {
            if (BlockedPopups.Openable(item) is not { } link)
            {
                panel.Children.Add(Design.Text("No web address to open", "Faint"));
                continue;
            }
            var label = BlockedPopups.Label(link);
            var open = Design.Button(Design.Text(label), "Open blocked pop-up " + label, () =>
            {
                DismissOverlay();
                if (target.IsDisposed || requests.Take(link) is not { } url) return;
                if (Active != tab) Select(tab);
                OpenTab(url.AbsoluteUri, tab.Private);
            });
            open.ToolTip = link.AbsoluteUri;
            panel.Children.Add(open);
        }
        var page = target.Source;
        if (BlockedPopups.Site(page) is { } site)
        {
            var title = tab.Private ? $"Allow {site} in this tab" : $"Always allow {site}";
            panel.Children.Add(Design.Button(title, title, () =>
            {
                DismissOverlay();
                if (target.IsDisposed || page != target.Source || requests.Requests.Count == 0) return;
                requests.AllowSite(Prefs, page, tab.Private);
                DrawChrome();
                if (!tab.Private) app.Dirty();
            }));
        }
        panel.Children.Add(Design.Button("Dismiss", "Dismiss blocked pop-ups", () =>
        {
            DismissOverlay();
            requests.Committed();
            DrawChrome();
        }));
    }
}
