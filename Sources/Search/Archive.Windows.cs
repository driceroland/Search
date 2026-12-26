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

    private DockPanel BuildArchivePanel(Action dismiss, Action beforeOpen) =>
        BuildArchiveListing(dismiss, beforeOpen);

    private void WatchArchive(DockPanel body, Library library, Func<bool> isCurrent, Action refresh)
    {
        // Automatic tab closing updates the shared list in place. Check it only while this panel is visible.
        Archived[] snapshot = [];
        DateTimeOffset? expires = null;
        bool? closesTabs = null;
        WatchHistorySurface(body, () =>
        {
            if (!isCurrent()) return;
            var now = DateTimeOffset.UtcNow;
            var enabled = Prefs.CloseAfterHours > 0;
            if (closesTabs == enabled && (expires == null || now <= expires.Value) &&
                library.ArchivedTabs.SequenceEqual(snapshot)) return;

            closesTabs = enabled;
            snapshot = library.ArchivedTabs.ToArray();
            var oldest = snapshot.LastOrDefault(item => item.Closed >= now - Archive.Lifetime);
            expires = oldest?.Closed + Archive.Lifetime;
            refresh();
        });
    }
}
