using System.Windows.Controls.Primitives;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private Popup? downloadsPopup;
    private DownloadsPanel? downloadsTabPanel;
    private Button? downloadDoor;
    private ProgressBar? downloadMeter;
    private DateTimeOffset showDownloadUntil;
    private readonly DispatcherTimer downloadPulse = new() { Interval = TimeSpan.FromMilliseconds(250) };

    internal string CurrentProfile => App.ProfileName(browser.Space.Profile);
    internal bool HasFloatingDownloads => downloadsPopup?.IsOpen == true;

    internal Guid SpaceFor(Tab tab) =>
        browser.Session.Spaces.FirstOrDefault(space => space.Tabs.Contains(tab))?.Id ?? browser.Space.Id;

    internal void ShowDownloads() => ShowDownloads(toggle: false);

    private void ShowDownloads(bool toggle)
    {
        if (HasFloatingDownloads)
        {
            if (toggle) CloseDownloadsPopup();
            return;
        }
        DismissOverlay();
        if (Prefs.DownloadsOpening == DownloadsOpening.Tab)
        {
            if (toggle && Active is { Url: Address.Downloads } active) CloseTab(active, single: true);
            else OpenDownloadsTab();
            return;
        }
        if (Prefs.DownloadsOpening == DownloadsOpening.SidePanel)
        {
            ShowDownloadsSidePanel(toggle);
            return;
        }

        OpenDownloadsPopup(downloadDoor?.IsVisible == true ? downloadDoor : null);
    }

    private void ShowDownloadsSidePanel(bool toggle)
    {
        if (libraryPanel == LibraryPage.Downloads)
        {
            if (toggle) CloseDownloadSidePanel();
            return;
        }
        CloseDownloadsPopup();
        ClosePeek();
        libraryPanel = LibraryPage.Downloads;
        ShowAccessory(new DownloadsPanel(app, this, CurrentProfile, CloseDownloadSidePanel), 410);
    }

    private Tab OpenDownloadsTab()
    {
        if (PrivateWindow || WebsitePopup) return app.RegularWindow(CurrentProfile).OpenDownloadsTab();
        CloseDownloadsPopup();
        CloseDownloadSidePanel();
        ClosePeek();
        DismissOverlay();
        var tab = browser.Space.Tabs.Find(item => item.Url == Address.Downloads) ?? browser.Open(Address.Downloads);
        tab.Title = "Downloads";
        browser.Select(tab);
        Draw();
        return tab;
    }

    private Grid? downloadsTabPage;

    private Grid DownloadsTabView()
    {
        if (downloadsTabPanel?.Profile == CurrentProfile && downloadsTabPage != null) return downloadsTabPage;
        var column = new DownloadsPanel(app, this, CurrentProfile, () =>
        {
            if (Active is { Url: Address.Downloads } active) CloseTab(active, single: true);
        }) { Margin = new Thickness(0, 35, 0, 0) };
        var page = new Grid();
        Design.Use(page, Panel.BackgroundProperty, "Ground");
        page.Children.Add(column);
        page.SizeChanged += (_, e) => column.MaxWidth = OwnPageMetrics.listWidth(560, e.NewSize.Width);
        downloadsTabPanel = column;
        return downloadsTabPage = page;
    }

    private void CloseDownloadSidePanel()
    {
        if (libraryPanel != LibraryPage.Downloads) return;
        libraryPanel = null;
        accessory.Children.Clear();
        accessory.Width = 0;
    }

    private void OpenDownloadsPopup(FrameworkElement? anchor)
    {
        var list = new DownloadsPanel(app, this, CurrentProfile, CloseDownloadsPopup)
        {
            MaxHeight = Math.Max(190, ActualHeight * .5)
        };
        var card = new Border
        {
            Width = Math.Min(450, Math.Max(320, ActualWidth - 32)), BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8), Padding = new Thickness(4), Child = list,
        };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        var popup = new Popup
        {
            Child = card, AllowsTransparency = true, StaysOpen = false,
            PlacementTarget = anchor ?? root,
            Placement = anchor is null ? PlacementMode.Center : top || little ? PlacementMode.Bottom :
                Prefs.SidebarOnRight ? PlacementMode.Left : PlacementMode.Right,
        };
        // A Popup lives in its own presentation source and needs the palette at that root.
        Design.Apply(card, Prefs.Look);
        card.PreviewKeyDown += (_, args) =>
        {
            if (args.Key != Key.Escape) return;
            args.Handled = true;
            CloseDownloadsPopup();
        };
        popup.Closed += (_, _) => { if (downloadsPopup == popup) downloadsPopup = null; };
        downloadsPopup = popup;
        popup.IsOpen = true;
    }

    private void CloseDownloadsPopup()
    {
        if (downloadsPopup is { } popup)
            popup.IsOpen = false;
        downloadsPopup = null;
    }

    private void AddDownloadDoor(Panel panel, Dock? dock = null)
    {
        if (downloadDoor is null)
        {
            var glyph = Design.Icon("\uE896");
            downloadMeter = new ProgressBar
            {
                Height = 2, Width = 15, Maximum = 1, VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(0, 0, 0, 1)
            };
            Design.Use(downloadMeter, Control.ForegroundProperty, "Muted");
            var content = new Grid { Height = 20, MinWidth = 19 };
            content.Children.Add(glyph);
            content.Children.Add(downloadMeter);
            downloadDoor = Design.Button(content, "Downloads (Ctrl+Shift+J)", () => ShowDownloads(toggle: true));
        }
        if (downloadDoor.Parent is Panel old) old.Children.Remove(downloadDoor);
        if (dock is { } place) DockPanel.SetDock(downloadDoor, place);
        panel.Children.Add(downloadDoor);
        UpdateDownloadDoor();
    }

    private void DownloadsChanged(string profile)
    {
        if (closed || profile != CurrentProfile) return;
        showDownloadUntil = DateTimeOffset.UtcNow.AddSeconds(1.1);
        UpdateDownloadDoor();
    }

    private void UpdateDownloadDoor()
    {
        if (downloadDoor is null || downloadMeter is null || closed) return;
        var active = app.Fetches.Running(CurrentProfile).ToList();
        var flash = active.Count == 0 && DateTimeOffset.UtcNow < showDownloadUntil;
        downloadDoor.Visibility = Prefs.AlwaysShowDownloads || active.Count > 0 || flash
            ? Visibility.Visible : Visibility.Collapsed;
        downloadMeter.Visibility = active.Count > 0 ? Visibility.Visible : Visibility.Hidden;
        var fractions = active.Select(item => item.Fraction).ToList();
        downloadMeter.IsIndeterminate = fractions.Contains(null);
        downloadMeter.Value = fractions.Count == 0 ? 0 : fractions.Average(value => value ?? 0);
        if (active.Count > 0 || flash) downloadPulse.Start();
        else downloadPulse.Stop();
    }

    internal void CopyDownloadAddress(string address) => CopyAddress(address);

    internal void DragDownload(DependencyObject source, string path)
    {
        var pages = browser.Space.Panes.Select(id => web.GetValueOrDefault(id)).Append(peek).OfType<TabPage>().ToArray();
        try
        {
            foreach (var target in pages) target.AcceptFileDrop(true);
            DragDrop.DoDragDrop(source, new DataObject(DataFormats.FileDrop, new[] { path }), DragDropEffects.Copy);
        }
        finally
        {
            foreach (var target in pages) target.AcceptFileDrop(false);
        }
    }
}
