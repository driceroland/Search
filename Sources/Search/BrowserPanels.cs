using System.Runtime.InteropServices;
using System.Windows.Interop;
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
        web.Add(tab.Id, target);
        Draw();
        app.Dirty();
        return target;
    }

    internal void OpenPeekPopup(Uri link, bool isPrivate)
    {
        ClosePeek();
        OpenTab(link.AbsoluteUri, isPrivate);
    }

    internal void PageAskedToClose(TabPage target)
    {
        if (target.IsPeek) ClosePeek();
        else if (browser.Space.Tabs.Contains(target.Tab)) CloseTab(target.Tab, true);
    }

    internal void PeekLink(TabPage source, Uri target)
    {
        if (source.Tab != Active) return;
        ClosePeek();
        CloseDownloadsPopup();
        DismissOverlay();
        libraryPanel = null;
        peek = new TabPage(this, app, new Tab { Url = target.AbsoluteUri, Private = source.Tab.Private },
            source.Profile, isPeek: true);
        ShowPeekPanel(peek);
    }

    private void ShowPeekPanel(TabPage target)
    {
        var panel = SidePanel();
        var header = new DockPanel { Margin = new Thickness(5, 2, 5, 2) };
        var close = Design.Button("×", "Close peek", ClosePeek);
        var keep = Design.Button("↗", "Open peek as tab", () =>
        {
            var url = target.Tab.Url;
            var isPrivate = target.Tab.Private;
            ClosePeek();
            OpenTab(url, isPrivate);
        });
        DockPanel.SetDock(close, Dock.Right);
        DockPanel.SetDock(keep, Dock.Right);
        header.Children.Add(close);
        header.Children.Add(keep);
        header.Children.Add(Design.Text(Address.Display(target.Tab.Url), "Muted"));
        DockPanel.SetDock(header, Dock.Top);
        panel.Children.Add(header);
        if (target.View.Parent is Panel old)
            old.Children.Remove(target.View);
        panel.Children.Add(target.View);
        ShowAccessory(panel, Math.Min(460, Math.Max(280, ActualWidth * .42)));
    }

    private void ClosePeek()
    {
        if (peek is null) return;
        if (findTerm is not null) CloseFind();
        privateSites.Remove(peek.Tab.Id);
        peek.Dispose();
        peek = null;
        accessory.Children.Clear();
        accessory.Width = 0;
    }

    private DockPanel SidePanel()
    {
        var panel = new DockPanel();
        Design.Use(panel, Panel.BackgroundProperty, "Ground");
        return panel;
    }

    private void ShowAccessory(FrameworkElement content, double width = 315)
    {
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
        CloseDownloadsPopup();
        DismissOverlay();
        ClosePeek();
        libraryPanel = kind;
        var panel = SidePanel();
        var header = new DockPanel { Margin = new Thickness(9, 6, 8, 3) };
        var close = Design.Button("×", "Close panel", () =>
        {
            libraryPanel = null;
            accessory.Children.Clear();
            accessory.Width = 0;
        });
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
            return;
        }
        var filter = Design.Entry("Search " + kind.ToString().ToLowerInvariant());
        filter.Margin = new Thickness(9, 4, 9, 4);
        DockPanel.SetDock(filter, Dock.Top);
        panel.Children.Add(filter);
        var tools = new WrapPanel { Margin = new Thickness(5, 0, 5, 3) };
        tools.Children.Add(Design.Button("Add bookmark", "Add bookmark", () => BookmarkEditor(tab: Active is { } tab && Address.IsBookmark(tab.Url) ? tab : null)));
        tools.Children.Add(Design.Button("New folder", "New folder", () => NewBookmarkFolder()));
        tools.Children.Add(Design.Button("All tabs", "Bookmark all tabs", BookmarkAllTabs));
        tools.Children.Add(Design.Button("Import", "Import bookmarks", ImportBookmarks));
        tools.Children.Add(Design.Button("Export", "Export bookmarks", ExportBookmarks));
        Button? recovery = null;
        recovery = Design.Button("Restore", "Replace or restore bookmarks", () => BookmarkRecovery(recovery!));
        tools.Children.Add(recovery);
        DockPanel.SetDock(tools, Dock.Top);
        panel.Children.Add(tools);
        var list = new StackPanel { Margin = new Thickness(6, 2, 6, 5) };
        var scroll = new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        panel.Children.Add(scroll);
        filter.TextChanged += (_, _) => FillBookmarks(list, filter.Text);
        FillBookmarks(list, "");
        ShowAccessory(panel);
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
            var directory = new OpenFolderDialog { Title = "Choose a bookmarks export folder" };
            if (directory.ShowDialog(this) != true) return;
            path = directory.FolderName;
        }
        else
        {
            var dialog = new OpenFileDialog
            {
                Title = replace ? "Replace bookmarks from file" : "Import bookmarks",
                Filter = "Bookmarks HTML or Safari ZIP|*.html;*.htm;*.zip"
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
                MessageBox.Show(this, $"Replace this profile’s bookmarks with {incoming.Count:N0} imported bookmarks? " +
                    BookmarksExport.ReplacingDetail(incoming.Dropped), "Replace bookmarks", MessageBoxButton.OKCancel,
                    MessageBoxImage.Warning, MessageBoxResult.Cancel) != MessageBoxResult.OK) return;
            if (closed || Library != library) return;
            var count = replace ? archive.Replace(library, incoming) : library.MergeBookmarks(incoming.Roots, incoming.Source);
            app.Dirty();
            DrawChrome();
            ShowLibrary(LibraryPage.Bookmarks);
            Status($"{count:N0} bookmarks imported." + (incoming.Dropped == 0 ? "" : $" {incoming.Dropped:N0} links skipped."));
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
        var library = Library;
        var several = SpaceRows.Concat(app.OtherSpaces(this)).Any(space => App.ProfileName(space.Profile) != CurrentProfile);
        var name = library.ProfileLabel ?? (CurrentProfile == "Default" ? "Personal" : browser.Space.Name);
        var dialog = new SaveFileDialog { Filter = "Bookmarks HTML|*.html", FileName = BookmarksExport.FileName(name, several), DefaultExt = ".html" };
        if (dialog.ShowDialog(this) != true) return;
        try { Status($"{BookmarksExport.Write(library, dialog.FileName):N0} bookmarks exported."); }
        catch (Exception error) when (BookmarkFileError(error)) { Status(error.Message); }
    }

    private void ShowSiteCard()
    {
        if ((peek ?? ActivePage) is not { Source: { } uri } target || uri.Scheme is not ("http" or "https")) return;
        DismissOverlay();
        var site = Site(target, uri);
        var panel = new StackPanel { Margin = new Thickness(8) };
        var url = Design.Text(uri.GetLeftPart(UriPartial.Authority), "Ink", 15);
        url.ToolTip = uri.AbsoluteUri;
        panel.Children.Add(url);
        panel.Children.Add(Design.Text(uri.Scheme == "https" ? "HTTPS connection" : "Connection is not encrypted", "Muted", 12));
        panel.Children.Add(Design.Line());
        var ownShield = new CheckBox { Content = "Block ads and trackers", IsChecked = site?.BlockAds ?? Prefs.Shield };
        if (Shield.Paused(Prefs.PausedShieldSites, uri.IdnHost))
        {
            ownShield.IsChecked = false;
            ownShield.IsEnabled = false;
            ownShield.Content = "Shield is paused in Privacy settings";
        }
        Design.Use(ownShield, Control.ForegroundProperty, "Ink");
        ownShield.Click += (_, _) =>
        {
            if (Site(target, uri, true) is not { } options) return;
            options.BlockAds = ownShield.IsChecked == true;
            app.Dirty();
            target.Reload();
        };
        panel.Children.Add(ownShield);
        AddAutoplayChoice(panel, target, uri);
        var awake = new CheckBox { Content = "Keep this site awake", IsChecked = target.Tab.Awake, Margin = new Thickness(0, 8, 0, 6) };
        Design.Use(awake, Control.ForegroundProperty, "Ink");
        awake.Click += (_, _) => { target.Tab.Awake = awake.IsChecked == true; app.Dirty(); };
        panel.Children.Add(awake);
        panel.Children.Add(Design.Button("Copy clean address", "Copy clean address", () => CopyAddress(target.Tab.Url, true)));
        panel.Children.Add(Design.Button("Hidden elements", "Hidden elements", ShowHidden));
        panel.Children.Add(Design.Button("Site stylesheet…", "Edit site stylesheet", () =>
        {
            if (AskText("CSS for " + uri.IdnHost, site?.Css ?? "", multiline: true) is not { } css ||
                Site(target, uri, create: true) is not { } options) return;
            if (css.Length > 256 * 1024) { Status("Site styles can contain up to 256 KB of CSS."); return; }
            options.Css = css;
            app.Dirty();
            DismissOverlay();
            target.Reload();
        }));
        if (target.Tab.Popups.Requests.Count > 0) PopupChoices(panel, target);
        ShowCard(panel, addressAnchor, 320);
    }

    internal void FollowEmailLink(Uri url, bool isPrivate)
    {
        if (Prefs.EmailLinks == Webmail.WindowsDefault)
        {
            if (MessageBox.Show(this, "Open the default mail app for this link?", "Search",
                    MessageBoxButton.YesNo, MessageBoxImage.Question) == MessageBoxResult.Yes)
                try { App.OpenSystem(url.AbsoluteUri); }
                catch (System.ComponentModel.Win32Exception error) { Status(error.Message); }
            return;
        }
        var fields = url.OriginalString["mailto:".Length..].Split('?', 2);
        var recipient = Uri.UnescapeDataString(fields[0]);
        var keys = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (fields.Length > 1)
            foreach (var field in fields[1].Split('&'))
            {
                var parts = field.Split('=', 2);
                if (parts.Length == 2 && parts[0] is "subject" or "body" or "cc" or "bcc")
                    keys[parts[0]] = Uri.UnescapeDataString(parts[1]);
            }
        var gmail = Prefs.EmailLinks == Webmail.Gmail;
        var address = gmail ? "https://mail.google.com/mail/?view=cm&fs=1&" : "https://outlook.live.com/mail/0/deeplink/compose?";
        keys["to"] = recipient;
        OpenTab(address + string.Join('&', keys.Select(field => (gmail && field.Key == "subject" ? "su" : field.Key) +
            "=" + Uri.EscapeDataString(field.Value))), isPrivate);
    }

    private void ShowHidden()
    {
        if ((peek ?? ActivePage) is not { Source: { } uri } target || Site(target, uri) is not { } site) return;
        DismissOverlay();
        var panel = new StackPanel { Margin = new Thickness(5) };
        panel.Children.Add(Design.Text("Hidden on " + uri.IdnHost, "Ink", 15));
        panel.Children.Add(Design.Line());
        if (site.Hidden.Count == 0) panel.Children.Add(Design.Text("No hidden elements", "Muted"));
        foreach (var selector in site.Hidden.ToArray())
        {
            var row = new DockPanel();
            var remove = Design.Button("Restore", "Restore hidden element", () =>
            {
                site.Hidden.Remove(selector);
                app.Dirty();
                target.Reload();
                ShowHidden();
            });
            DockPanel.SetDock(remove, Dock.Right);
            row.Children.Add(remove);
            row.Children.Add(Design.Text(selector, "Muted", 12));
            panel.Children.Add(row);
        }
        ShowCard(new ScrollViewer { Content = panel, MaxHeight = 350 }, addressAnchor, 365);
    }

    internal async Task<CoreWebView2Profile?> BrowserProfile()
    {
        if (Active?.Private == true) return null;
        var profile = App.ProfileName(browser.Space.Profile);
        var existing = web.Values.FirstOrDefault(target => !target.Tab.Private && target.Profile == profile && target.Core is not null);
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
