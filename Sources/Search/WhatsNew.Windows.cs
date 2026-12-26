using System.Windows.Automation;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    private static readonly string whatsNewRunningVersion = typeof(App).Assembly.GetName().Version!.ToString(3);
    private WhatsNew.Progress whatsNewProgress = new();
    private bool checkedUpdateNote;
    private Window? updateNoteWindow;
    private Window? releaseHistoryWindow;

    internal bool HasUnreadWhatsNew => whatsNewProgress.IsUnread(WhatsNew.CurrentWindowsRelease.Version);

    private void InitializeWhatsNew()
    {
        if (IsTest) return;
        whatsNewProgress = store.Read(WhatsNew.StoreName, () => new WhatsNew.Progress());
        // A fresh data directory can start without ever showing a regular window.
        // Establish its baseline before the ordinary preferences save makes it look like an upgrade.
        if (!new[] { "preferences.json", "preferences.json.bak", "session.json", "session.json.bak" }
            .Any(name => File.Exists(Path.Combine(DataPath, name))))
            SaveWhatsNewProgress(whatsNewProgress.AtLaunch(whatsNewRunningVersion, firstRun: true, Prefs.UpdateNote).Progress);
    }

    private void TryShowUpdateNote(BrowserWindow window)
    {
        if (checkedUpdateNote || IsTest || window.PrivateWindow || window.Transient) return;
        _ = Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle, () =>
        {
            if (checkedUpdateNote || !window.IsVisible || window.IsClosed || window.IsTucked || IsExiting) return;
            checkedUpdateNote = true;
            if (whatsNewRunningVersion != WhatsNew.CurrentWindowsRelease.Version) return;
            var (next, show) = whatsNewProgress.AtLaunch(whatsNewRunningVersion, firstRun: false, Prefs.UpdateNote);
            SaveWhatsNewProgress(next);
            if (show) ShowUpdateNote(window, automatic: true);
        });
    }

    internal void MarkWhatsNewOpened() => SaveWhatsNewProgress(whatsNewProgress.Opened(WhatsNew.CurrentWindowsRelease.Version));

    private void SaveWhatsNewProgress(WhatsNew.Progress next)
    {
        if (next == whatsNewProgress || IsTest) return;
        whatsNewProgress = next;
        try { store.Write(WhatsNew.StoreName, next); }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            front?.Status("Search couldn't save What's New progress. " + error.Message);
        }
    }

    internal void SetUpdateNote(bool enabled)
    {
        Prefs.UpdateNote = enabled;
        Dirty();
    }

    internal void ShowUpdateNote(BrowserWindow owner, bool automatic = false)
    {
        if (updateNoteWindow is { } existing)
        {
            if (!automatic) existing.Activate();
            return;
        }

        var dialog = WhatsNewPresentation.OwnedWindow(owner, Prefs.Look, "Search has been updated", 430);
        dialog.ShowActivated = !automatic;
        dialog.ResizeMode = ResizeMode.NoResize;
        dialog.SizeToContent = SizeToContent.Height;
        dialog.MaxHeight = Math.Max(220, SystemParameters.WorkArea.Height - 40);
        var panel = new StackPanel { Margin = new Thickness(22) };
        panel.Children.Add(WhatsNewPresentation.Heading($"Search {WhatsNew.CurrentWindowsRelease.Version}", 20));
        panel.Children.Add(WhatsNewPresentation.Paragraph(WhatsNew.CurrentWindowsRelease.Summary, top: 8));

        var stop = new CheckBox { Content = WhatsNew.StopLabel, IsChecked = !Prefs.UpdateNote, Margin = new Thickness(0, 18, 0, 0) };
        Design.Use(stop, Control.ForegroundProperty, "Ink");
        stop.Click += (_, _) => SetUpdateNote(stop.IsChecked != true);
        panel.Children.Add(stop);

        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right,
            Margin = new Thickness(0, 18, 0, 0) };
        var details = Design.ActionPill(WpfSettings.WhatsNewPage, WpfSettings.WhatsNewPage, () =>
        {
            dialog.Close();
            owner.Activate();
            owner.OpenWhatsNew();
        });
        details.Margin = new Thickness(0, 0, 8, 0);
        details.IsDefault = true;
        buttons.Children.Add(details);
        buttons.Children.Add(Design.ActionPill("Close", "Close", dialog.Close, filled: true));
        panel.Children.Add(buttons);
        dialog.Content = new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        updateNoteWindow = dialog;
        dialog.Closed += (_, _) => updateNoteWindow = null;
        dialog.Show();
    }

    internal void ShowReleaseHistory(BrowserWindow owner)
    {
        if (releaseHistoryWindow is { } existing)
        {
            existing.Activate();
            return;
        }

        var dialog = WhatsNewPresentation.OwnedWindow(owner, Prefs.Look, "Search release history", 680);
        dialog.Height = Math.Min(700, SystemParameters.WorkArea.Height * 0.9);
        dialog.MinWidth = 340;
        dialog.MinHeight = 250;
        var frame = new DockPanel { Margin = new Thickness(22) };
        var close = Design.ActionPill("Close", "Close", dialog.Close, filled: true);
        close.HorizontalAlignment = HorizontalAlignment.Right;
        close.Margin = new Thickness(0, 12, 0, 0);
        DockPanel.SetDock(close, Dock.Bottom);
        frame.Children.Add(close);

        var list = new StackPanel();
        list.Children.Add(WhatsNewPresentation.Heading("Upstream Search releases", 20));
        var context = WhatsNewPresentation.Paragraph("These notes describe the original releases, including changes specific to macOS.", top: 5);
        context.Margin = new Thickness(0, 5, 0, 12);
        list.Children.Add(context);
        foreach (var release in WhatsNew.UpstreamHistory)
        {
            var title = $"{release.Version} · {release.Date}";
            var header = new StackPanel { Margin = new Thickness(4, 3, 5, 3) };
            header.Children.Add(WhatsNewPresentation.Heading(title, 14));
            header.Children.Add(WhatsNewPresentation.Paragraph(release.Headline));
            var changes = new StackPanel { Margin = new Thickness(24, 0, 14, 10) };
            AddGroup("Added", release.Added, changes);
            AddGroup("Improved", release.Improved, changes);
            AddGroup("Fixed", release.Fixed, changes);
            var entry = new Expander { Header = header, Content = changes, IsExpanded = list.Children.Count == 2,
                HorizontalContentAlignment = HorizontalAlignment.Stretch, Margin = new Thickness(0, 0, 0, 4) };
            Design.Use(entry, Control.ForegroundProperty, "Ink");
            AutomationProperties.SetName(entry, title);
            list.Children.Add(entry);
        }
        frame.Children.Add(new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        dialog.Content = frame;
        releaseHistoryWindow = dialog;
        dialog.Closed += (_, _) => releaseHistoryWindow = null;
        dialog.Show();

        static void AddGroup(string name, IReadOnlyList<string> entries, StackPanel stack)
        {
            if (entries.Count == 0) return;
            var heading = WhatsNewPresentation.Heading(name, 13);
            heading.Margin = new Thickness(0, 8, 0, 0);
            stack.Children.Add(heading);
            foreach (var entry in entries) stack.Children.Add(WhatsNewPresentation.Paragraph("• " + entry, top: 3));
        }
    }
}

internal sealed partial class BrowserWindow
{
    internal void OpenWhatsNew()
    {
        var target = Transient ? app.RegularWindow(CurrentProfile) : this;
        target.ShowSettingsCategory(WpfSettings.WhatsNewPage);
    }

    internal void ShowWhatsNewNote()
    {
        if (PrivateWindow || Transient) app.RegularWindow(CurrentProfile).ShowWhatsNewNote();
        else app.ShowUpdateNote(this);
    }
}

internal sealed partial class WpfSettings
{
    internal const string WhatsNewPage = "What's New";

    private void RenderWhatsNew(string query)
    {
        if (query.Length != 0) return;

        var release = WhatsNew.CurrentWindowsRelease;
        Heading($"Search {release.Version} for Windows");
        var summary = WhatsNewPresentation.Paragraph(release.Summary);
        summary.Margin = new Thickness(0, 0, 0, 8);
        rows.Children.Add(summary);
        foreach (var highlight in release.Highlights)
        {
            Heading(highlight.Title);
            rows.Children.Add(WhatsNewPresentation.Paragraph(highlight.Detail));
        }
        Heading("Settings");

        Toggle("Arc sidebar layout", Prefs.ArcSidebar, value => { Prefs.ArcSidebar = value; Changed(); });
        Toggle("Full screen in this window", Prefs.FullScreenInWindow, value => { Prefs.FullScreenInWindow = value; Changed(); });
        Toggle("Open pins stay under a folded folder", Prefs.PinFolderKeepsOpen,
            value => { Prefs.PinFolderKeepsOpen = value; Changed(); }, enabled: Prefs.ShowsPinRows);
        Toggle(WhatsNew.PreferenceTitle, Prefs.UpdateNote, value =>
        {
            app.SetUpdateNote(value);
            message.Text = "Saved";
        });

        void Toggle(string title, bool value, Action<bool> set, bool enabled = true)
        {
            var control = Design.Toggle(title, value);
            control.IsEnabled = enabled;
            control.Click += (_, _) => set(control.IsChecked == true);
            Row(title, control);
        }
    }

    private void RenderWhatsNewAbout(string query)
    {
        var terms = Fuzzy.Words(query);
        Add("What's New on Windows", "Show update note", browser.ShowWhatsNewNote);
        Add("Original Search releases", "Release history", () => app.ShowReleaseHistory(browser));

        void Add(string title, string name, Action open)
        {
            if (Fuzzy.Rank(terms, title + " " + name + " changelog") >= 0)
                Row(title, Design.Button(name, name, open, "Tile"));
        }
    }
}

internal static class WhatsNewPresentation
{
    internal static Window OwnedWindow(BrowserWindow owner, Look look, string title, double width)
    {
        var window = new Window { Owner = owner, Title = title, Width = width, ShowInTaskbar = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, FontFamily = new FontFamily("Segoe UI") };
        Design.Apply(window, look);
        Design.Use(window, Control.BackgroundProperty, "Ground");
        window.PreviewKeyDown += (_, args) =>
        {
            if (args.Key != Key.Escape) return;
            args.Handled = true;
            window.Close();
        };
        return window;
    }

    internal static TextBlock Heading(string text, double size)
    {
        var heading = Design.Text(text, "Ink", size);
        heading.FontWeight = FontWeights.SemiBold;
        heading.TextWrapping = TextWrapping.Wrap;
        AutomationProperties.SetHeadingLevel(heading, AutomationHeadingLevel.Level2);
        return heading;
    }

    internal static TextBlock Paragraph(string text, double top = 0)
    {
        var paragraph = Design.Text(text, "Muted");
        paragraph.TextWrapping = TextWrapping.Wrap;
        paragraph.Margin = new Thickness(0, top, 0, 0);
        return paragraph;
    }
}
