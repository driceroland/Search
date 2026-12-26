using System.Runtime.InteropServices;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    internal void ForgetClosedPages(string profile, DateTimeOffset cutoff)
    {
        foreach (var window in windows) window.ForgetClosedPages(profile, cutoff);
        RecentlyClosedWindows.Forget(profile, cutoff);
    }

    internal BrowserWindow? ReopenWindow(Guid id, string profile)
    {
        var owner = OneWindowClosedEntries(profile).FirstOrDefault(entry => entry.Id == id)?.Profile ?? profile;
        if (RecentlyClosedWindows.Take(id, owner) is not { } session) return null;
        Dirty();
        return RestoreOneWindowSessions([session], show: true) is { } restored ? ShowFront(restored) : null;
    }
}

internal sealed partial class BrowserWindow
{
    private int tabClickTicket;
    private TextBox? nameEditor;
    internal TextBox? TabNameEditor => nameEditor;
    internal void ForgetClosedPages(string profile, DateTimeOffset cutoff) => browser.ForgetClosedPages(profile, cutoff);

    private IEnumerable<ClosedWindows.Entry> ClosedWindowEntries =>
        PrivateWindow || Transient ? [] : app.OneWindowClosedEntries(CurrentProfile);

    private void AddRecentlyClosed(Panel panel)
    {
        if (PrivateWindow || Transient) return;
        var pages = browser.RecentlyClosed.Select(item =>
            (item.At, item.Title, Open: (Action)(() => ReopenPages(item.Id))));
        var windows = ClosedWindowEntries.Select(item =>
            (item.At, Title: $"Multiple Tabs ({item.TabCount})", Open: (Action)(() =>
            {
                if (app.ReopenWindow(item.Id, CurrentProfile) != null) ShowLibrary(LibraryPage.History);
            })));
        var list = new StackPanel();
        foreach (var entry in pages.Concat(windows).OrderByDescending(entry => entry.At).Take(12))
        {
            var row = Design.Button(Design.Text(entry.Title), "Reopen " + entry.Title, entry.Open);
            row.HorizontalContentAlignment = HorizontalAlignment.Left;
            list.Children.Add(row);
        }
        if (list.Children.Count == 0) return;
        panel.Children.Add(new Expander
        {
            Header = Design.Text("Recently closed", "Ink", 14), Content = list, Margin = new Thickness(3, 5, 3, 8)
        });
    }

    private void ReopenPages(Guid? id = null)
    {
        if (PrivateWindow || Transient) return;
        if (!id.HasValue && ClosedWindowEntries.FirstOrDefault() is { } recent &&
            recent.At > (browser.RecentlyClosed.FirstOrDefault()?.At ?? DateTimeOffset.MinValue))
        {
            app.ReopenWindow(recent.Id, CurrentProfile);
            return;
        }
        if (browser.Reopen(id) == null) return;
        ClosePeek();
        DismissOverlay();
        Draw();
        if (libraryPanel == LibraryPage.History) ShowLibrary(LibraryPage.History);
        app.Dirty();
    }

    internal string? CopyText(Tab? explicitTab = null, bool clean = false)
    {
        var addresses = browser.AddressesToCopy(peek?.Tab ?? Active, explicitTab);
        if (addresses.Length == 0) return null;
        return string.Join("\n", addresses.Select(url => AddressForCopy(url, clean)));
    }

    private string AddressForCopy(string url, bool clean)
    {
        if ((clean || Prefs.StripTracking) && Uri.TryCreate(url, UriKind.Absolute, out var target))
            url = Shield.CleanLink(target).AbsoluteUri;
        return Address.Clean(url);
    }

    private void CopyTabAddresses(Tab? explicitTab = null, bool clean = false)
    {
        if (CopyText(explicitTab, clean) is not { } text) return;
        try
        {
            Clipboard.SetText(text);
            var count = text.Count(c => c == '\n') + 1;
            Status(count == 1 ? "Address copied." : $"{count} addresses copied.");
        }
        catch (COMException) { Status("The clipboard is busy."); }
    }

    private void ReleasePage(Tab item)
    {
        TidyTitleClosed(item);
        CloseStack(item.Id);
        RemoveDocument(item);
        ForgetSwitcherPreview(item.Id);
        if (web.Remove(item.Id, out var target)) target.Dispose();
        privateSites.Remove(item.Id);
        item.Popups.Close();
    }

    private void CloseSet(TabCloseAction kind, Tab? anchor = null)
    {
        var removed = browser.CloseTabs(kind, anchor, CanCloseDocument);
        if (removed.Length == 0) return;
        DismissOverlay();
        ClosePeek();
        ReleaseFind();
        foreach (var item in removed) ReleasePage(item);
        if (Active == null) { CloseRequested(); return; }
        Draw();
        if (libraryPanel == LibraryPage.History) ShowLibrary(LibraryPage.History);
        app.Dirty();
    }

    private void CloseFront()
    {
        if (overlay.Visibility == Visibility.Visible)
        {
            var keep = address == null || launching ||
                Active?.Url != Address.Blank && !Prefs.CloseUnderField;
            DismissOverlay();
            if (keep) return;
        }
        if (peek != null) { DismissPeek(); return; }
        if (extensionPanel != null) { CloseExtensionPanel(); return; }
        if (Active is not { } tab) return;
        if (browser.Selection.Count > 1)
        {
            var selected = browser.Space.Tabs.Where(item => browser.Selection.Contains(item.Id)).ToArray();
            if (selected.Any(item => item.IsPin || browser.ShouldPutAway(item)))
            {
                if (!selected.All(CanCloseDocument)) return;
                browser.Selection.Clear();
                browser.CloseTogether(() =>
                {
                    foreach (var item in selected.OrderBy(item => item == tab))
                        if (!closed && !PutAway(item)) CloseTab(item, single: true);
                }, TabCloseAction.Selected);
            }
            else CloseSet(TabCloseAction.Selected);
            return;
        }
        if (PutAway(tab)) return;
        if (browser.ClosesWindowWithPage(tab) && !PrivateWindow && !Transient)
        {
            CloseRequested();
            return;
        }
        if (browser.Space.Tabs.Count == 1 && tab.Url == Address.Blank && !tab.IsPin &&
            !PrivateWindow && !Transient && browser.KeepsEmptyTab)
        {
            tab.Draft = "";
            FocusAddress(true);
            return;
        }
        CloseTab(tab, single: true);
    }

    private bool PutAway(Tab tab, bool force = false)
    {
        if (!browser.ShouldPutAway(tab, force)) return false;
        if (!CanCloseDocument(tab)) return true;
        ClosePeek();
        ReleaseFind();
        browser.PutAwayGrouped(tab);
        ReleasePage(tab);
        Draw();
        app.Dirty();
        return true;
    }

    private async void ClickCurrentTab(Tab tab)
    {
        var ticket = ++tabClickTicket;
        if (Prefs.ClickKeepsName && Prefs.AlwaysShowAddress && !icons && tab.Url != Address.Blank) return;
        if (Prefs.ClickRenames && !icons)
        {
            await Task.Delay(System.Windows.Forms.SystemInformation.DoubleClickTime);
            if (closed || ticket != tabClickTicket || Active != tab || overlay.Visibility == Visibility.Visible ||
                !IsActive || nameEditor != null) return;
        }
        FocusAddress(icons || Prefs.FloatingAddressOnClick);
    }

    private void RenameFromMenu(Tab tab)
    {
        if (AskText("Rename tab", tab.Name ?? tab.Label) is not { } name) return;
        tab.Name = name.Length == 0 ? null : name;
        TidyTitleSaw(tab);
        Draw();
        app.Dirty();
    }

    private void RenameInRow(Button button, Tab tab)
    {
        tabClickTicket++;
        if (nameEditor != null) return;
        var field = Design.Entry("Rename tab", tab.Label);
        nameEditor = field;
        button.Content = field;
        button.Padding = new Thickness(2, 0, 2, 0);
        field.PreviewKeyDown += (_, args) =>
        {
            if (args.Key is not (Key.Enter or Key.Escape)) return;
            args.Handled = true;
            Finish(args.Key == Key.Enter);
        };
        field.LostKeyboardFocus += (_, _) => Finish(true);
        field.Unloaded += (_, _) => { if (nameEditor == field) nameEditor = null; };
        field.Loaded += (_, _) => { field.Focus(); field.SelectAll(); };

        void Finish(bool commit)
        {
            if (nameEditor != field) return;
            nameEditor = null;
            if (commit && field.Text != tab.Label)
            {
                var value = field.Text.Trim();
                tab.Name = value.Length == 0 ? null : value;
                TidyTitleSaw(tab);
                app.Dirty();
            }
            Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
            {
                if (closed) return;
                DrawChrome();
                UpdateTitle();
            });
        }
    }
}
