using System.Runtime.InteropServices;
using System.Windows.Interop;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;

namespace Search.Windows;

internal enum LibraryPage { Bookmarks, History, Downloads }

internal sealed partial class BrowserWindow
{
    private LibraryPage? libraryPanel;
    private readonly Dictionary<string, CoreWebView2DownloadOperation> activeDownloads = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, Task<CoreWebView2Controller>> settingsProfiles = new(StringComparer.Ordinal);

    internal TabPage OpenPopup(TabPage opener, Uri link, string runtimeProfile)
    {
        var tab = browser.Open(link.AbsoluteUri, opener.Tab.Private);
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
        var filter = Design.Entry("Search " + kind.ToString().ToLowerInvariant());
        filter.Margin = new Thickness(9, 4, 9, 4);
        DockPanel.SetDock(filter, Dock.Top);
        panel.Children.Add(filter);
        var tools = new WrapPanel { Margin = new Thickness(5, 0, 5, 3) };
        if (kind == LibraryPage.Bookmarks)
        {
            tools.Children.Add(Design.Button("Add bookmark", "Bookmark this page", () => { BookmarkPage(); ShowLibrary(kind); }));
            tools.Children.Add(Design.Button("Import", "Import bookmarks", ImportBookmarks));
            tools.Children.Add(Design.Button("Export", "Export bookmarks", ExportBookmarks));
        }
        else
            tools.Children.Add(Design.Button(kind == LibraryPage.History ? "Clear history" : "Clear finished",
                kind == LibraryPage.History ? "Clear history" : "Clear finished downloads", () =>
                {
                    if (kind == LibraryPage.History)
                    {
                        if (MessageBox.Show(this, "Clear browsing history in this profile?", "Clear history", MessageBoxButton.YesNo,
                            MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes) return;
                        Library.History.Clear();
                    }
                    else Library.Downloads.RemoveAll(item => item.Status != "Downloading");
                    app.Dirty();
                    ShowLibrary(kind);
                }));
        DockPanel.SetDock(tools, Dock.Top);
        panel.Children.Add(tools);
        var list = new StackPanel { Margin = new Thickness(6, 2, 6, 5) };
        var scroll = new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        panel.Children.Add(scroll);
        filter.TextChanged += (_, _) => FillLibrary(kind, list, filter.Text);
        FillLibrary(kind, list, "");
        ShowAccessory(panel);
    }

    private void FillLibrary(LibraryPage kind, StackPanel list, string filter)
    {
        list.Children.Clear();
        bool Match(string value) => value.Contains(filter.Trim(), StringComparison.OrdinalIgnoreCase);
        var count = 0;
        if (kind == LibraryPage.Bookmarks)
        {
            var groups = Library.Bookmarks.Where(item => Match(item.Title) || Match(item.Url) || Match(item.Folder))
                .GroupBy(item => item.Folder);
            foreach (var group in groups)
            {
                if (group.Key.Length != 0) list.Children.Add(Design.Text(group.Key, "Muted", 12));
                foreach (var item in group.Take(250 - count))
                {
                    var row = Add(item.Title, Address.Display(item.Url), () => OpenTab(item.Url, Active?.Private == true));
                    row.ContextMenu = Design.Menu([
                        ("Open in new tab", () => OpenTab(item.Url, Active?.Private == true)),
                        ("Copy clean address", () => CopyAddress(item.Url, true)),
                        ("Edit bookmark…", () => EditBookmark(item)),
                        ("Remove bookmark", () => { Library.Bookmarks.Remove(item); app.Dirty(); DrawChrome(); ShowLibrary(kind); })
                    ]);
                }
                if (count >= 250) break;
            }
        }
        else if (kind == LibraryPage.History)
        {
            foreach (var item in Library.History.Where(item => Match(item.Title) || Match(item.Url)).Take(250))
            {
                var row = Add(item.Title, item.At.LocalDateTime.ToString("g") + " · " + Address.Display(item.Url),
                    () => OpenTab(item.Url, Active?.Private == true));
                row.ContextMenu = Design.Menu([
                    ("Copy clean address", () => CopyAddress(item.Url, true)),
                    ("Remove from history", () => { Library.History.Remove(item); app.Dirty(); ShowLibrary(kind); })
                ]);
            }
        }
        else
        {
            foreach (var item in Library.Downloads.Where(item => Match(item.Name) || Match(item.Url)).Take(250))
            {
                var row = Add(item.Name, item.Status, () => OpenDownload(item));
                var commands = new List<(string, Action?)>();
                if (activeDownloads.TryGetValue(item.Path, out var operation))
                {
                    commands.Add(("Pause", operation.Pause));
                    commands.Add(("Resume", () => { if (operation.CanResume) operation.Resume(); }));
                    commands.Add(("Cancel", operation.Cancel));
                }
                else
                {
                    commands.Add(("Open file", () => OpenDownload(item)));
                    commands.Add(("Open containing folder", () =>
                    {
                        var folder = Path.GetDirectoryName(item.Path);
                        if (folder is not null && Directory.Exists(folder)) App.OpenSystem(folder);
                    }));
                    commands.Add(("Remove from list", () => { Library.Downloads.Remove(item); app.Dirty(); ShowLibrary(kind); }));
                }
                row.ContextMenu = Design.Menu(commands);
            }
        }
        if (count == 0) list.Children.Add(Design.Text(filter.Length > 0 ? "No matches" : "Nothing here yet", "Muted"));

        Button Add(string name, string detail, Action open)
        {
            count++;
            var content = new StackPanel();
            content.Children.Add(Design.Text(name));
            content.Children.Add(Design.Text(detail, "Muted", 11.5));
            var button = Design.Button(content, name, open);
            button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            button.Padding = new Thickness(5);
            list.Children.Add(button);
            return button;
        }
    }

    private void OpenDownload(Download item)
    {
        if (item.Status != "Completed") return;
        if (!File.Exists(item.Path)) { Status("This download is no longer in its original folder."); return; }
        try { App.OpenSystem(item.Path); }
        catch (System.ComponentModel.Win32Exception error) { Status(error.Message); }
    }

    private void EditBookmark(Bookmark item)
    {
        if (AskText("Bookmark title", item.Title) is not { Length: > 0 } title) return;
        if (AskText("Bookmark folder", item.Folder) is not { } folder) return;
        var index = Library.Bookmarks.IndexOf(item);
        if (index < 0) return;
        Library.Bookmarks[index] = item with { Title = title, Folder = folder };
        app.Dirty();
        DrawChrome();
        ShowLibrary(LibraryPage.Bookmarks);
    }

    internal void ImportBookmarks()
    {
        var dialog = new OpenFileDialog { Filter = "Bookmarks HTML|*.html;*.htm" };
        if (dialog.ShowDialog(this) != true) return;
        try
        {
            if (new FileInfo(dialog.FileName).Length > 32 * 1024 * 1024) { Status("The bookmarks file is larger than 32 MB."); return; }
            var known = Library.Bookmarks.Select(item => (item.Url, item.Folder)).ToHashSet();
            foreach (var item in Library.ImportBookmarks(File.ReadAllText(dialog.FileName)))
                if (known.Add((item.Url, item.Folder))) Library.Bookmarks.Add(item);
            app.Dirty();
            DrawChrome();
            ShowLibrary(LibraryPage.Bookmarks);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { Status(error.Message); }
    }

    internal void ExportBookmarks()
    {
        var dialog = new SaveFileDialog { Filter = "Bookmarks HTML|*.html", FileName = "Search Bookmarks.html", DefaultExt = ".html" };
        if (dialog.ShowDialog(this) != true) return;
        try { File.WriteAllText(dialog.FileName, Library.ExportBookmarks(Library.Bookmarks)); }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { Status(error.Message); }
    }

    internal void DownloadStarted(TabPage source, CoreWebView2DownloadOperation operation, string file)
    {
        Status("Downloading " + Path.GetFileName(file));
        if (source.Tab.Private) return;
        var library = app.Library(source.Profile);
        var record = new Download(Path.GetFileName(file), operation.Uri, file, "Downloading");
        library.Downloads.Insert(0, record);
        activeDownloads[file] = operation;
        app.Dirty();
        if (libraryPanel == LibraryPage.Downloads) ShowLibrary(LibraryPage.Downloads);
        operation.StateChanged += (_, _) =>
        {
            if (operation.State == CoreWebView2DownloadState.InProgress) return;
            var index = library.Downloads.FindIndex(item => ReferenceEquals(item, record));
            if (index >= 0)
                library.Downloads[index] = record with
                {
                    Status = operation.State == CoreWebView2DownloadState.Completed ? "Completed" : operation.InterruptReason.ToString()
                };
            activeDownloads.Remove(file);
            app.Dirty();
            if (!closed && libraryPanel == LibraryPage.Downloads)
                ShowLibrary(LibraryPage.Downloads);
        };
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
        Design.Use(ownShield, Control.ForegroundProperty, "Ink");
        ownShield.Click += (_, _) =>
        {
            if (Site(target, uri, true) is not { } options) return;
            options.BlockAds = ownShield.IsChecked == true;
            app.Dirty();
            target.Reload();
        };
        panel.Children.Add(ownShield);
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
        if (blockedPopups.TryGetValue(target.Tab.Id, out var blocked))
            panel.Children.Add(Design.Button("Open blocked pop-up", "Open blocked pop-up", () =>
            {
                blockedPopups.Remove(target.Tab.Id);
                OpenTab(blocked.AbsoluteUri, target.Tab.Private);
                DismissOverlay();
            }));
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
