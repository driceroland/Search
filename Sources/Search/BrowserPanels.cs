using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Documents;
using System.Windows.Interop;
using System.Windows.Markup;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;

namespace Search.Windows;

internal enum LibraryPage { Bookmarks, History, Downloads }

internal sealed partial class BrowserWindow
{
    private LibraryPage? libraryPanel;
    private readonly Dictionary<string, Task<CoreWebView2Controller>> settingsProfiles = new(StringComparer.Ordinal);

    internal TabPage OpenPopup(TabPage opener, Uri link, string runtimeProfile, bool foreground)
    {
        var tab = browser.Space.Tabs.Contains(opener.Tab)
            ? browser.OpenLink(opener.Tab, link, controlClick: false, foreground)
            : browser.Open(link.AbsoluteUri, opener.Tab.Private, select: foreground);
        var target = new TabPage(this, app, tab, opener.Profile, popup: true, inheritedProfile: runtimeProfile);
        tab.Waiting = false;
        web.Add(tab.Id, target);
        Draw();
        if (!foreground) AnnounceBehind(tab);
        app.Dirty();
        return target;
    }

    internal void PageAskedToClose(TabPage target)
    {
        if (target.IsPeek) { RemovePeek(target); DrawChrome(); }
        else if (browser.Space.Tabs.Contains(target.Tab)) CloseTab(target.Tab, true);
    }

    private DockPanel SidePanel()
    {
        var panel = new DockPanel();
        Design.Use(panel, Panel.BackgroundProperty, "Ground");
        return panel;
    }

    private void ShowAccessory(FrameworkElement content, double width = 315)
    {
        CloseWebPanel();
        CloseExtensionPanel();
        accessory.Children.Clear();
        accessory.Width = width;
        var card = new Border
        {
            Child = content, CornerRadius = new CornerRadius(8), BorderThickness = new Thickness(1),
            Margin = new Thickness(5, 7, 7, 7)
        };
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        accessory.Children.Add(card);
    }

    internal void ShowLibrary(LibraryPage kind)
    {
        if (PrivateWindow) { app.RegularWindow(CurrentProfile).ShowLibrary(kind); return; }
        if (kind == LibraryPage.Downloads) { ShowDownloads(); return; }
        if (TakeBySpacesSpread(kind == LibraryPage.History ? SpreadPlace.History : SpreadPlace.Bookmarks)) return;
        if (kind == LibraryPage.History) { OpenHistoryTab(); return; }
        CloseDownloadsPopup();
        DismissOverlay();
        ClosePeek();
        libraryPanel = kind;
        var panel = BuildLibraryPanel(kind, () =>
        {
            libraryPanel = null;
            accessory.Children.Clear();
            accessory.Width = 0;
        });
        ShowAccessory(panel);
    }

    private DockPanel BuildLibraryPanel(LibraryPage kind, Action dismiss)
    {
        var panel = SidePanel();
        var header = new DockPanel { Margin = new Thickness(9, 6, 8, 3) };
        var close = Design.Button("×", "Close panel", dismiss);
        DockPanel.SetDock(close, Dock.Right);
        header.Children.Add(close);
        var title = Design.Text(kind.ToString(), "Ink", 16);
        title.FontWeight = FontWeights.SemiBold;
        header.Children.Add(title);
        DockPanel.SetDock(header, Dock.Top);
        panel.Children.Add(header);
        if (kind == LibraryPage.History)
        {
            ShowHistoryPanel(panel);
            return panel;
        }
        var filter = Design.Entry("Search " + kind.ToString().ToLowerInvariant());
        filter.Margin = new Thickness(9, 4, 9, 4);
        DockPanel.SetDock(filter, Dock.Top);
        panel.Children.Add(filter);
        var tools = new WrapPanel { Margin = new Thickness(5, 0, 5, 3) };
        tools.Children.Add(Design.ActionPill("Add bookmark", "Add bookmark", () => BookmarkEditor(tab: Active is { } tab && Address.IsBookmark(tab.Url) ? tab : null)));
        tools.Children.Add(Design.ActionPill("New folder", "New folder", () => NewBookmarkFolder()));
        tools.Children.Add(Design.ActionPill("All tabs", "Bookmark all tabs", BookmarkAllTabs));
        tools.Children.Add(Design.ActionPill("Import", "Import bookmarks", ImportBookmarks));
        tools.Children.Add(Design.ActionPill("Export", "Export bookmarks", ExportBookmarks));
        Button? recovery = null;
        recovery = Design.ActionPill("Restore", "Replace or restore bookmarks", () => BookmarkRecovery(recovery!));
        tools.Children.Add(recovery);
        foreach (Button action in tools.Children) action.Margin = new Thickness(4, 3, 4, 3);
        DockPanel.SetDock(tools, Dock.Top);
        panel.Children.Add(tools);
        var list = new StackPanel { Margin = new Thickness(6, 2, 6, 5) };
        var scroll = new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        panel.Children.Add(scroll);
        filter.TextChanged += (_, _) => FillBookmarks(list, filter.Text);
        FillBookmarks(list, "");
        return panel;
    }

    internal void ImportBookmarks() => ReadBookmarks(replace: false);

    private CancellationTokenSource? bookmarkRead;

    internal void ImportBookmarkFolder() => ReadBookmarks(replace: false, folder: true);

    private async void ReadBookmarks(bool replace, bool folder = false)
    {
        if (PrivateWindow || Transient) { app.RegularWindow(CurrentProfile).ReadBookmarks(replace, folder); return; }
        var library = Library;
        var archive = new BookmarksExport(app.DataPath, CurrentProfile);
        string path;
        if (folder)
        {
            var directory = new OpenFolderDialog
            {
                Title = "Choose a bookmarks export folder", InitialDirectory = app.Fetches.FolderFor(this)
            };
            if (directory.ShowDialog(this) != true) return;
            path = directory.FolderName;
        }
        else
        {
            var dialog = new OpenFileDialog
            {
                Title = replace ? "Replace bookmarks from file" : "Import bookmarks",
                InitialDirectory = app.Fetches.FolderFor(this),
                Filter = replace ? "Bookmarks HTML|*.html;*.htm" : "Bookmarks HTML or Safari ZIP|*.html;*.htm;*.zip"
            };
            if (dialog.ShowDialog(this) != true) return;
            path = dialog.FileName;
        }
        if (closed || Library != library) return;
        using var request = new CancellationTokenSource();
        try
        {
            var progress = new ProgressBar { Height = 4, Margin = new Thickness(0, 12, 0, 12), IsIndeterminate = true };
            var box = new StackPanel { Margin = new Thickness(9) };
            box.Children.Add(Design.Text("Reading bookmarks…", "Ink", 16));
            box.Children.Add(progress);
            box.Children.Add(Design.Button("Cancel", "Cancel bookmark import", DismissOverlay));
            ShowCard(box);
            bookmarkRead = request;
            var last = -1;
            void Progress(int position, int total)
            {
                var percent = (int)(100L * position / Math.Max(1, total));
                if (percent == last) return;
                last = percent;
                Dispatcher.BeginInvoke(() =>
                {
                    if (bookmarkRead != request) return;
                    progress.IsIndeterminate = false;
                    progress.Value = percent;
                });
            }
            var incoming = await Task.Run(() => BookmarksExport.Read(path, request.Token, Progress), request.Token);
            if (request.IsCancellationRequested || closed || Library != library) return;
            bookmarkRead = null;
            DismissOverlay();
            if (incoming.Roots.Count == 0) { Status("No bookmarks or folders to import."); return; }
            if (replace && (library.Bookmarks.Count > 0 || library.BookmarkFolders.Count > 0) &&
                MessageBox.Show(this, $"Replace {BookmarkCount(library.Bookmarks.Count)} in this profile with {BookmarkCount(incoming.Count)} from the file?\n\n" +
                    BookmarksExport.ReplacingDetail(incoming.Dropped), "Replace bookmarks", MessageBoxButton.OKCancel,
                    MessageBoxImage.Warning, MessageBoxResult.Cancel) != MessageBoxResult.OK) return;
            if (closed || Library != library) return;
            var count = replace ? archive.Replace(library, incoming) : library.MergeBookmarks(incoming.Roots, incoming.Source);
            BookmarksChanged();
            Status($"{BookmarkCount(count)} imported." + (incoming.Dropped == 0 ? "" : $" {incoming.Dropped:N0} links skipped."));
        }
        catch (OperationCanceledException) when (request.IsCancellationRequested) { }
        catch (Exception error) when (BookmarkFileError(error)) { if (!closed && !request.IsCancellationRequested) Status(error.Message); }
        finally
        {
            if (bookmarkRead == request)
            {
                bookmarkRead = null;
                if (!closed) DismissOverlay();
            }
        }
    }

    private static bool BookmarkFileError(Exception error) => error is IOException or UnauthorizedAccessException or
        InvalidDataException or ArgumentException or FormatException or NotSupportedException or System.Text.Json.JsonException;

    private void BookmarkRecovery(FrameworkElement anchor)
    {
        var library = Library;
        var archive = new BookmarksExport(app.DataPath, CurrentProfile);
        try
        {
            var copies = archive.Copies();
            var items = new List<(string, Action?)> { ("Replace from file…", () => ReadBookmarks(replace: true)) };
            if (copies.Count > 0)
            {
                items.Add(("", null));
                foreach (var copy in copies)
                    items.Add(($"Restore {copy.SavedAt.LocalDateTime:G}", () => Restore(copy)));
            }
            Design.ShowMenu(anchor, Design.Menu(items));
        }
        catch (Exception error) when (BookmarkFileError(error)) { Status(error.Message); }

        void Restore(BookmarksExport.Copy copy)
        {
            if (Library != library || MessageBox.Show(this,
                $"Restore bookmarks from {copy.SavedAt.LocalDateTime:G}? Search will save a copy of the current list first.",
                "Restore bookmarks", MessageBoxButton.OKCancel, MessageBoxImage.Question, MessageBoxResult.Cancel)
                != MessageBoxResult.OK || Library != library) return;
            try
            {
                var count = archive.Restore(library, copy);
                BookmarksChanged();
                Status($"{count:N0} bookmarks restored.");
            }
            catch (Exception error) when (BookmarkFileError(error)) { Status(error.Message); }
        }
    }

    internal void ExportBookmarks()
    {
        if (PrivateWindow || Transient) { app.RegularWindow(CurrentProfile).ExportBookmarks(); return; }
        var library = Library;
        var several = SpaceRows.Concat(app.OtherSpaces(this)).Any(space => App.ProfileName(space.Profile) != CurrentProfile);
        var name = library.ProfileLabel ?? (CurrentProfile == "Default" ? "Personal" : browser.Space.Name);
        var dialog = new SaveFileDialog
        {
            Title = "Export Bookmarks", Filter = "Bookmarks HTML|*.html", InitialDirectory = app.Fetches.FolderFor(this),
            FileName = BookmarksExport.FileName(name, several), DefaultExt = ".html"
        };
        if (dialog.ShowDialog(this) != true) return;
        try { Status($"{BookmarkCount(BookmarksExport.Write(library, dialog.FileName))} exported."); }
        catch (Exception error) when (BookmarkFileError(error)) { Status(error.Message); }
    }

    private void ShowSiteCard() => ShowSiteCard(PaneAddressAnchor ?? addressAnchor, top || Prefs.Toolbar);

    private void ShowSiteCard(FrameworkElement? anchor, bool trailing)
    {
        if ((peek ?? ActivePage) is not { Source: { } uri } target || uri.Scheme is not ("http" or "https")) return;
        DismissOverlay();
        var site = Site(target, uri);
        var panel = new StackPanel { Margin = new Thickness(0, 5, 0, 5), UseLayoutRounding = true };
        var host = uri.IdnHost.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? uri.IdnHost[4..] : uri.IdnHost;
        var url = Design.Text(host, "Ink", 13);
        url.FontWeight = FontWeights.SemiBold;
        url.ToolTip = uri.AbsoluteUri;
        url.Margin = new Thickness(SiteCardMenu.TextInset, 0, SiteCardMenu.TextInset, 0);
        url.Height = SiteCardMenu.RowHeight;
        panel.Children.Add(url);
        panel.Children.Add(SiteCardMenu.Row(
            uri.Scheme == "https" ? "HTTPS connection" : "Connection is not encrypted", "Muted"));
        void Command(string title, Action invoke, string? id = null)
        {
            panel.Children.Add(SiteCardMenu.Command(title, () => Run(invoke), id is null ? "" : SiteCardShortcut(id)));
        }

        void Run(Action invoke)
        {
            DismissOverlay();
            _ = Dispatcher.BeginInvoke(() =>
            {
                if (!target.IsDisposed && target.Source == uri && target == (peek ?? ActivePage)) invoke();
            });
        }

        Command("Copy Address", () => CopyAddress(uri.AbsoluteUri), "copy");
        if (ShareAddress(target.Tab) != null) Command("Share…", () => ShareTabs([target.Tab]), "file.share");
        panel.Children.Add(SiteCardMenu.Separator());
        Command("Print…", () => target.Core?.ShowPrintUI(CoreWebView2PrintDialogKind.System), "print");
        AddZoomControls(panel, target, uri);
        var paused = Shield.Paused(Prefs.PausedShieldSites, uri.IdnHost);
        SiteCardMenu.AddSwitch(panel, "Block Ads and Trackers", !paused && (site?.BlockAds ?? Prefs.Shield), toggle =>
            {
                if (target.IsDisposed || target.Source?.IdnHost != uri.IdnHost ||
                    Shield.Paused(Prefs.PausedShieldSites, uri.IdnHost) || Site(target, uri, true) is not { } options) return;
                options.BlockAds = toggle.IsChecked == true;
                app.Dirty();
                target.Reload();
            },
            help: paused ? "Shield is paused in Privacy settings." : "Turn off here if the site breaks. The page reloads.",
            enabled: !paused);
        AddAutoplayChoice(panel, target, uri);
        AddFloatChoice(panel, target, uri);
        if (target.CanDusk)
        {
            SiteCardMenu.AddSwitch(panel, "Darken This Site", target.DuskShown, toggle =>
            {
                if (target.Source == uri && target.CanDusk && toggle.IsChecked != target.DuskShown) target.ToggleDusk();
                else toggle.IsChecked = target.DuskShown;
            }, SiteCardMenu.Shortcut(SiteCardShortcut("view.dusk")));
        }
        AddDeveloperModeChoice(panel, target, uri);
        AddKeepAwake(panel, target);
        panel.Children.Add(SiteCardMenu.Separator());
        Command("Copy clean address", () => CopyAddress(target.Tab.Url, true));
        Command("Hidden elements", ShowHidden);
        AddSiteStyleButton(panel, target, Run);
        if (target.Tab.Popups.Requests.Count > 0)
        {
            panel.Children.Add(SiteCardMenu.Separator());
            PopupChoices(panel, target, siteCard: true);
        }
        var viewport = new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        ChromeScrollbars.Use(viewport);
        ShowCard(viewport, anchor, 320, trailing: trailing, padding: 0);
    }

    private string SiteCardShortcut(string id) =>
        Prefs.Shortcuts.GetValueOrDefault(id, Shortcuts.First(s => s.Id == id).Default);

    private string SiteCardShortcutHelp(string title, string id) =>
        SiteCardShortcut(id) is { Length: > 0 } key ? $"{title} ({key})" : title;

    internal async Task<CoreWebView2Profile?> BrowserProfile()
    {
        if (Active?.Private == true) return null;
        return await StoreProfileAsync(CurrentSignInStore);
    }

    private async Task<CoreWebView2Profile> StoreProfileAsync(string profile)
    {
        var existing = web.Values.FirstOrDefault(target => !target.Tab.Private && target.RuntimeProfile == profile && target.Core is not null);
        if (existing?.Core is { } core) return core.Profile;
        if (!settingsProfiles.TryGetValue(profile, out var initializer))
            settingsProfiles[profile] = initializer = CreateSettingsProfile(profile);
        try { return (await initializer).CoreWebView2.Profile; }
        catch
        {
            if (settingsProfiles.GetValueOrDefault(profile) == initializer) settingsProfiles.Remove(profile);
            throw;
        }
    }

    private async Task<CoreWebView2Controller> CreateSettingsProfile(string profile)
    {
        var options = app.Runtime.CreateCoreWebView2ControllerOptions();
        options.ProfileName = profile;
        var controller = await app.Runtime.CreateCoreWebView2ControllerAsync(new WindowInteropHelper(this).EnsureHandle(), options);
        if (closed)
        {
            controller.Close();
            throw new InvalidOperationException("The Search window was closed.");
        }
        controller.IsVisible = false;
        Tracking.Apply(controller.CoreWebView2.Profile, Prefs);
        return controller;
    }

    internal async Task ClearSiteData()
    {
        if (await BrowserProfile() is not { } profile) return;
        await profile.ClearBrowsingDataAsync(CoreWebView2BrowsingDataKinds.AllSite | CoreWebView2BrowsingDataKinds.DiskCache);
        Status("Site data and cache cleared.");
    }

    internal async Task ClearPermissions()
    {
        if (await BrowserProfile() is not { } profile) return;
        foreach (var setting in await profile.GetNonDefaultPermissionSettingsAsync())
            await profile.SetPermissionStateAsync(setting.PermissionKind, setting.PermissionOrigin, CoreWebView2PermissionState.Default);
        Status("Site permissions cleared.");
    }
}

internal static class SiteCardMenu
{
    internal const double RowHeight = 24;
    internal const double TextInset = 16;
    private const double HighlightInset = 4;

    private static readonly Lazy<ControlTemplate> ButtonTemplate = new(() => (ControlTemplate)XamlReader.Parse("""
        <ControlTemplate TargetType="Button"
          xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
          xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
          <Border x:Name="Surface" Background="Transparent" CornerRadius="6">
            <ContentPresenter Margin="{TemplateBinding Padding}"
              HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center" />
          </Border>
          <ControlTemplate.Triggers>
            <MultiTrigger>
              <MultiTrigger.Conditions>
                <Condition Property="IsMouseOver" Value="True" />
                <Condition Property="IsEnabled" Value="True" />
              </MultiTrigger.Conditions>
              <Setter TargetName="Surface" Property="Background" Value="{DynamicResource {x:Static SystemColors.HighlightBrushKey}}" />
              <Setter TargetName="Surface" Property="TextElement.Foreground" Value="{DynamicResource {x:Static SystemColors.HighlightTextBrushKey}}" />
            </MultiTrigger>
            <Trigger Property="IsEnabled" Value="False">
              <Setter TargetName="Surface" Property="Opacity" Value=".55" />
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
        """));

    internal static DockPanel Row(string title, string brush = "Ink", FrameworkElement? trailing = null)
    {
        var row = new DockPanel { Height = RowHeight, Margin = new Thickness(TextInset, 0, TextInset, 0) };
        if (trailing is not null) AddTrailing(row, trailing);
        row.Children.Add(Design.Text(title, brush));
        return row;
    }

    internal static void AddSwitch(Panel panel, string title, bool on, Action<CheckBox> change, FrameworkElement? hint = null,
        string? help = null, bool enabled = true)
    {
        var toggle = Design.Toggle(title, on);
        toggle.IsEnabled = enabled;
        var row = Row(title, enabled ? "Ink" : "Muted", toggle);
        if (hint is not null)
        {
            hint.Margin = new Thickness(8, 0, 8, 0);
            DockPanel.SetDock(hint, Dock.Right);
            row.Children.Insert(1, hint);
        }
        if (help is not null)
        {
            row.ToolTip = toggle.ToolTip = help;
            ToolTipService.SetShowOnDisabled(toggle, true);
            AutomationProperties.SetHelpText(toggle, help);
        }
        toggle.Checked += Changed;
        toggle.Unchecked += Changed;
        panel.Children.Add(row);

        void Changed(object sender, RoutedEventArgs args) => change(toggle);
    }

    internal static TextBlock? Shortcut(string key) => key.Length == 0 ? null : Design.Text(key, "Muted");

    internal static Button Command(string title, Action run, string key = "")
    {
        var row = new DockPanel();
        if (key.Length > 0)
        {
            var hint = Label(key);
            hint.Margin = new Thickness(12, 0, 0, 0);
            if (!SystemParameters.HighContrast) hint.Opacity = .72;
            AddTrailing(row, hint);
        }
        row.Children.Add(Label(title));
        var button = MakeButton(row, title, run);
        button.Height = RowHeight;
        button.Margin = new Thickness(HighlightInset, 0, HighlightInset, 0);
        button.Padding = new Thickness(TextInset - HighlightInset, 0, TextInset - HighlightInset, 0);
        button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        return button;
    }

    internal static Button ZoomStep(string label, string help, Action run, bool reset)
    {
        var text = Label(label);
        if (reset) Typography.SetNumeralAlignment(text, FontNumeralAlignment.Tabular);
        else text.FontWeight = FontWeights.SemiBold;
        var button = MakeButton(text, help, run);
        button.Width = reset ? 44 : 22;
        button.Height = 18;
        return button;
    }

    internal static FrameworkElement Separator()
    {
        var rule = new Border { Height = 1, VerticalAlignment = VerticalAlignment.Center };
        Design.Use(rule, Border.BackgroundProperty, "Hairline");
        return new Grid { Height = 11, Margin = new Thickness(15, 0, 15, 0), Children = { rule } };
    }

    private static Button MakeButton(object content, string label, Action run)
    {
        var button = Design.Button(content, label, run);
        button.Template = ButtonTemplate.Value;
        button.MinHeight = 0;
        button.Padding = new Thickness(0);
        return button;
    }

    private static TextBlock Label(string title)
    {
        var text = Design.Text(title);
        text.ClearValue(TextBlock.ForegroundProperty);
        return text;
    }

    private static void AddTrailing(DockPanel row, FrameworkElement element)
    {
        DockPanel.SetDock(element, Dock.Right);
        row.Children.Add(element);
    }
}
