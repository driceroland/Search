namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private void AddArchive(Panel panel)
    {
        if (PrivateWindow || Transient || Prefs.CloseAfterHours <= 0) return;
        var archive = Design.Button("Archived Tabs…", "Archived Tabs", ShowArchive, "Tile");
        DockPanel.SetDock(archive, Dock.Top);
        archive.Margin = new Thickness(8, 2, 8, 5);
        panel.Children.Add(archive);
    }

    internal void ShowArchive()
    {
        if (PrivateWindow || Transient) { app.RegularWindow(CurrentProfile).ShowArchive(); return; }
        if (TakeBySpacesSpread(SpreadPlace.Archive)) return;
        var body = BuildArchivePanel(DismissOverlay, DismissOverlay);
        body.MaxHeight = Math.Clamp(ActualHeight - 108, 190, 620);
        ShowCard(body, width: Math.Clamp(ActualWidth - 32, 260, 600), dim: true);
    }

    private DockPanel BuildArchivePanel(Action dismiss, Action beforeOpen)
    {
        var library = Library;
        var profile = CurrentProfile;
        var body = new DockPanel();
        var header = new DockPanel { Margin = new Thickness(0, 0, 0, 8) };
        var close = Design.Button("×", "Close archive", dismiss);
        DockPanel.SetDock(close, Dock.Right);
        header.Children.Add(close);
        header.Children.Add(Design.Text("Archived Tabs", "Ink", 16));
        DockPanel.SetDock(header, Dock.Top);
        body.Children.Add(header);
        var query = Design.Entry("Search the tabs Search closed");
        DockPanel.SetDock(query, Dock.Top);
        body.Children.Add(query);
        var list = new StackPanel();
        var scroll = new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        body.Children.Add(scroll);
        query.TextChanged += (_, _) => Render();
        Render();
        query.Loaded += (_, _) => { if (query.IsVisible) query.Focus(); };
        return body;

        void Render()
        {
            list.Children.Clear();
            DateTime? day = null;
            foreach (var item in Archive.Listed(library.ArchivedTabs, query.Text, DateTimeOffset.UtcNow))
            {
                if (day != item.Closed.LocalDateTime.Date)
                {
                    day = item.Closed.LocalDateTime.Date;
                    var date = Design.Text(day.Value.ToString("D"), "Muted", 12);
                    date.Margin = new Thickness(3, 10, 0, 5);
                    list.Children.Add(date);
                }
                var row = new DockPanel();
                var remove = Design.Button("×", "Remove archived tab", () =>
                {
                    library.ArchivedTabs.Remove(item);
                    app.Dirty();
                    Render();
                });
                DockPanel.SetDock(remove, Dock.Right);
                row.Children.Add(remove);
                var title = string.IsNullOrEmpty(item.Title) ? Address.Display(item.Url) : item.Title;
                var text = new StackPanel();
                text.Children.Add(Design.Text(title));
                text.Children.Add(Design.Text(Address.Display(item.Url), "Muted", 11.5));
                var open = Design.Button(text, "Reopen " + title, () =>
                {
                    if (profile != CurrentProfile || !library.ArchivedTabs.Remove(item)) return;
                    beforeOpen();
                    OpenTab(item.Url);
                    app.Dirty();
                });
                open.HorizontalContentAlignment = HorizontalAlignment.Stretch;
                row.Children.Add(open);
                list.Children.Add(row);
            }
            if (list.Children.Count == 0)
            {
                var empty = Design.Text(query.Text.Length != 0 ? "Nothing matches." :
                    Prefs.CloseAfterHours == 0 ? "Tabs never close by themselves." : "No archived tabs yet.", "Muted");
                empty.Margin = new Thickness(3, 14, 3, 10);
                list.Children.Add(empty);
            }
            scroll.ScrollToTop();
        }
    }
}
