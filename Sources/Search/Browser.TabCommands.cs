using System.Runtime.InteropServices;
using System.Windows.Controls.Primitives;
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

internal sealed partial class TabPage
{
    private static string TabUndoScript(string channel) => $$"""
        (() => {
          const send = globalThis.chrome?.webview?.postMessage?.bind(globalThis.chrome.webview);
          if (!send) return;
          let edits = 0;
          addEventListener("input", e => {
            if (!e.isTrusted) return;
            edits++;
            send("{{channel}}:close-undo-cancel");
          }, true);
          addEventListener("pointerdown", e => {
            if (e.isTrusted) send("{{channel}}:close-undo-cancel");
          }, true);
          addEventListener("keydown", e => {
            if (!e.isTrusted || ["Control", "Shift", "Alt", "Meta"].includes(e.key)) return;
            if (!e.repeat && !e.isComposing && e.ctrlKey && !e.shiftKey && !e.altKey && !e.metaKey &&
                e.key.toLowerCase() === "z") {
              const before = edits;
              setTimeout(() => send(!e.defaultPrevented && edits === before &&
                !document.fullscreenElement && !document.pointerLockElement && !document.hidden
                ? "{{channel}}:close-undo" : "{{channel}}:close-undo-cancel"), 0);
            } else send("{{channel}}:close-undo-cancel");
          }, true);
        })();
        """;
}

internal sealed partial class BrowserWindow
{
    private int tabClickTicket;
    private TextBox? nameEditor;
    internal TextBox? TabNameEditor => nameEditor;
    internal void ForgetClosedPages(string profile, DateTimeOffset cutoff) => browser.ForgetClosedPages(profile, cutoff);

    private void ReopenPages(Guid? id = null)
    {
        if (PrivateWindow || Transient) return;
        // A merged window can be restored from its surviving sibling even
        // when History only lists entries belonging to the current profile.
        if (!id.HasValue && app.OneWindowClosedEntries(CurrentProfile).FirstOrDefault() is { } recent &&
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
        if (Uri.TryCreate(url, UriKind.Absolute, out var target))
            url = Address.ForCopy(clean || Prefs.StripTracking ? Shield.CleanLink(target) : target);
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
        item.Suspended = false;
        privateSites.Remove(item.Id);
        item.Popups.Close();
    }

    private void WatchCloseUndo()
    {
        PreviewMouseDown += (_, _) => browser.ForgetCloseUndo();
        Deactivated += (_, _) => browser.ForgetCloseUndo();
    }

    private bool TakeCloseUndo()
    {
        if (!Prefs.UndoReopensTab || ActivePage?.View.IsKeyboardFocusWithin == true) return false;
        if (Keyboard.FocusedElement is PasswordBox or TextBoxBase { CanUndo: true })
        {
            browser.ForgetCloseUndo();
            return false;
        }
        if (TakeSplitUndo())
        {
            browser.ForgetCloseUndo();
            return true;
        }
        return ReopenLastEdit();
    }

    private bool ReopenLastEdit()
    {
        if (!Prefs.UndoReopensTab || closed || PrivateWindow || Transient || peek != null || extensionPanel != null ||
            spreadSurface != null || findTerm != null || HasFloatingDownloads ||
            overlay.Visibility == Visibility.Visible && !(address is { Text.Length: 0 } && Active?.Url == Address.Blank))
            return false;
        if (browser.UndoTabMove())
        {
            Draw();
            Status("Move undone");
            app.Dirty();
            return true;
        }
        if (browser.LastCloseToUndo is not Guid id) return false;
        ReopenPages(id);
        return true;
    }

    internal void CloseUndoFromPage(TabPage page, bool undo)
    {
        if (closed || !IsActive || !browser.Space.Panes.Contains(page.Tab.Id)) return;
        if (undo && Prefs.UndoReopensTab && AcceptsPageKeys(page))
        {
            if ((browser.CanUndoSplitEdit || browser.CanUndoSplitSize) && UndoSplitChange())
            {
                browser.ForgetCloseUndo();
                return;
            }
            if (ReopenLastEdit()) return;
        }
        browser.ForgetCloseUndo();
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
        if (address != null || overlay.Visibility == Visibility.Visible)
        {
            var keep = address == null || launching ||
                Active?.Url != Address.Blank && !Prefs.CloseUnderField;
            DismissOverlay();
            if (keep) return;
        }
        if (peek != null) { DismissPeek(); return; }
        if (extensionPanel != null) { CloseExtensionPanel(); return; }
        if (Active is not { } tab) return;
        if (browser.Selection.Count != 0)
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
        if (!PrivateWindow && !Transient && browser.KeepsBlankOnClose(tab))
        {
            browser.ForgetCloseUndo();
            tab.Draft = "";
            FocusAddress(true);
            return;
        }
        CloseTab(tab, single: true);
        if (!closed && tab.Url != Address.Blank && Active?.Url == Address.Blank && Prefs.FloatingNewTab)
            FocusAddress(true);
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

    internal bool ApplyTabGroup(Tab tab, string name, bool pinned = false)
    {
        if (!browser.GroupTabs(tab, name, pinned)) return false;
        Draw();
        app.Dirty();
        return true;
    }

    private sealed record AddressMenuEntry(string Id, string Title, Action Run, string Shortcut = "", string Keywords = "");

    private IEnumerable<AddressMenuEntry> AddressMenuEntries()
    {
        var tab = Active;
        var page = peek ?? ActivePage;
        var web = page?.Core != null && page.Source is { Scheme: "http" or "https" };
        var spaces = !PrivateWindow && !Transient ? app.OneWindowSpaces(this) : [];
        var profiles = spaces.GroupBy(space => space.Profile).ToArray();
        var panel = WebPanelCommands();

        foreach (var shortcut in Shortcuts)
        {
            var id = shortcut.Id;
            if (id.StartsWith("spaces.", StringComparison.Ordinal) && (!Prefs.UsesSpaces || spaces.Count == 0)) continue;
            if (id.StartsWith("profiles.", StringComparison.Ordinal) && profiles.Length < 2) continue;
            if (AddressCommands.RequiresPage(id) && !web) continue;

            var title = id switch
            {
                "address" or "switch" or "nextTab" or "previousTab" or "edit.findNext" or "edit.findPrevious" or
                    "toggleDownloadsPanel" => null,
                "tabs.closeAbove" => browser.Closing(TabCloseAction.Above).Length == 0 ? null : top ? "Close Tabs to the Left" : shortcut.Title,
                "tabs.closeBelow" => browser.Closing(TabCloseAction.Below).Length == 0 ? null : top ? "Close Tabs to the Right" : shortcut.Title,
                "tabs.closeOthers" => browser.Closing(TabCloseAction.Others).Length == 0 ? null : shortcut.Title,
                "tabs.sleep" => browser.Space.Panes.Count == 1 ? shortcut.Title : null,
                "view.style" => tab?.Private == false && Prefs.SitesStyles ? shortcut.Title : null,
                "view.sitePanel" => panel.FirstOrDefault().Item1,
                "view.capture" => Prefs.CapturesPages && web ? shortcut.Title : null,
                "view.dusk" => page?.CanDusk == true ? shortcut.Title : null,
                "view.duskPause" => !Prefs.DarkenPages ? null : app.DuskPaused ? "Resume Darkening" : shortcut.Title,
                "view.toolbar" => Prefs.Toolbar ? "Hide Toolbar" : shortcut.Title,
                "spaces.spread" => CanShowSpacesSpread ? shortcut.Title : null,
                "spaces.next" => AdjacentProfileSpace(1) != null ? shortcut.Title : null,
                "spaces.previous" => AdjacentProfileSpace(-1) != null ? shortcut.Title : null,
                "history.archive" => Prefs.CloseAfterHours != 0 ? shortcut.Title : null,
                "developer" or "view.webInspector" or "view.webConsole" or "view.inspectElement" =>
                    Prefs.EnableDeveloperTools && page?.Core != null ? shortcut.Title : null,
                "view.developerMode" => web ? shortcut.Title : null,
                "back" => CanStep(true) ? shortcut.Title : null,
                "forward" => CanStep(false) ? shortcut.Title : null,
                AddressCommands.BackHistory => HistoryPage()?.HasHistory(back: true) == true ? shortcut.Title : null,
                AddressCommands.ForwardHistory => HistoryPage()?.HasHistory(back: false) == true ? shortcut.Title : null,
                "reload" => CanReloadPages() ? shortcut.Title : null,
                "reloadOrigin" => CanReloadPages(fromOrigin: true) ? shortcut.Title : null,
                "view.translate" or "pip" or "hide" or "site" => page?.Core != null ? shortcut.Title : null,
                "split" => AddressSplitTitle(tab),
                "paneLeft" or "paneRight" => browser.Space.Panes.Count > 1 ? shortcut.Title : null,
                "bookmark" => (peek?.Tab ?? tab) is { Private: false } current ? BookmarkCommand(current) : null,
                "bookmarks.bar" => Prefs.ShowBookmarksBar ? "Hide Bookmarks Bar" : shortcut.Title,
                "bookmarks.all" => Search.Core.Library.BookmarkableTabs(browser.Space.Tabs).Count > 0 ? shortcut.Title : null,
                "sidebar" => FoldCommands.foldTitle(!top, RestingFolded,
                    !top && (Prefs.FoldToIcons || Prefs.NarrowStrip) && !Prefs.HideSidebarUntilHover, icons),
                "reopen" => AddressReopenTitle(shortcut.Title),
                _ => shortcut.Title
            };
            if (title == null) continue;

            if (id.StartsWith("spaces.", StringComparison.Ordinal) && int.TryParse(id.AsSpan(7), out var number))
            {
                if (spaces.ElementAtOrDefault(number - 1) is not { } space || space == browser.Space) continue;
                title = space.Name;
            }
            if (id.StartsWith("profiles.", StringComparison.Ordinal) && int.TryParse(id.AsSpan(9), out var index))
            {
                if (profiles.ElementAtOrDefault(index - 1) is not { } profile || profile.Key == browser.Space.Profile) continue;
                title = AddressProfileName(App.ProfileName(profile.Key), profile.First().Name);
            }

            yield return new(id, title, () => ExecuteCommand(id), Prefs.Shortcuts.GetValueOrDefault(id, shortcut.Default),
                title == shortcut.Title ? "" : shortcut.Title);
        }

        if (Prefs.UsesSpaces)
            foreach (var space in spaces.Skip(9).Where(space => space != browser.Space))
                yield return new("spaces.switch", space.Name, () => ChangeSpace(space), Keywords: "switch space");
        if (!PrivateWindow && !Transient)
        {
            var numbered = profiles.Take(9).Select(group => App.ProfileName(group.Key)).ToHashSet(StringComparer.OrdinalIgnoreCase);
            foreach (var group in app.LinkSpaces().GroupBy(space => App.ProfileName(space.Profile), StringComparer.OrdinalIgnoreCase))
            {
                var profile = group.Key;
                if (profile == CurrentProfile || numbered.Contains(profile)) continue;
                yield return new("profiles.switch", AddressProfileName(profile, group.First().Name),
                    () => app.ActivateProfile(profile), Keywords: "switch profile");
            }
        }

        yield return new("app.welcome", "Welcome…", ShowWelcome);
        if (app.HasAgent)
            yield return new("file.stopAgent", "Stop Agent", app.StopAgent);
        if (!PrivateWindow && !Transient)
        {
            yield return new("file.exportBookmarks", "Export Bookmarks…", ExportBookmarks);
            yield return new("file.exportHistory", "Export History…", ExportHistory);
            yield return new("history.clearData", "Clear History…", ShowClearHistory, Keywords: "clear browsing data");
        }

        foreach (var (name, action) in panel.Skip(1))
            if (action != null)
                yield return new("view.panelSite", name.Replace("__", "_", StringComparison.Ordinal), action);
        if (tab == null) yield break;

        if (CanShowWebPanel(tab))
            yield return new("view.openInPanel", "Open This Page in Side Panel", () => ShowWebPanel(tab));
        if (CanOpenInLittleWindow(tab))
            yield return new("tabs.smallWindow", "Open in Small Window", () => OpenInLittleWindow(tab));
        if (OffersPinless)
            yield return new("view.pinless", browser.PinlessTitle, TogglePinless);
        if (browser.Space.Panes.Count > 1)
        {
            if (browser.CanAddSplitPane(tab))
                yield return new("tabs.addPane", "Add Page to Split View", () => SplitWithNewPage(tab));
            yield return new("tabs.swapSplit", "Swap Pages", () => ChangeSplit(() => browser.SwapSplit(tab)));
        }
        if (web)
        {
            yield return new("file.exportPDF", "Save as PDF…", SavePdf, Keywords: "export as pdf");
            yield return new("tabs.mute", tab.Muted ? "Unmute Tab" : "Mute Tab", () => ToggleMute(tab));
        }

        var groups = browser.Space.Groups.Where(group => !group.PinFolder).ToArray();
        if (groups.Any(group => !group.Collapsed))
            yield return new("view.foldGroups", "Fold All Groups", () => FoldAddressGroups(groups, true));
        if (groups.Any(group => group.Collapsed))
            yield return new("view.unfoldGroups", "Unfold All Groups", () => FoldAddressGroups(groups, false));

        foreach (var pin in AddressPinEntries(tab)) yield return pin;
    }

    private string AddressProfileName(string profile, string space) =>
        app.Library(profile).ProfileLabel ?? (profile == "Default" ? "Personal" : space);

    private string? AddressSplitTitle(Tab? tab)
    {
        if (tab == null || Address.IsInternal(tab.Url)) return null;
        var count = browser.SplitSelectionCount(tab);
        if (count > 1) return $"Open {count} Tabs in Split View";
        return browser.Space.Panes.Count > 1 ? "Separate Split Tabs" : "Split Current Page";
    }

    private string? AddressReopenTitle(string title)
    {
        if (PrivateWindow || Transient) return null;
        var tabs = browser.RecentlyClosed.FirstOrDefault();
        var window = app.OneWindowClosedEntries(CurrentProfile).FirstOrDefault();
        if (window != null && (tabs == null || window.At > tabs.At)) return title;
        if (tabs == null) return null;
        return tabs.Count > 1 ? "Reopen " + tabs.Title : title;
    }

    private void FoldAddressGroups(TabGroup[] groups, bool fold)
    {
        foreach (var group in groups.Where(browser.Space.Groups.Contains)) group.Collapsed = fold;
        Draw();
        app.Dirty();
    }

    private IEnumerable<AddressMenuEntry> AddressPinEntries(Tab tab)
    {
        if (tab.Private || !Address.IsBookmark(tab.Url)) yield break;
        if (tab.Pinned)
        {
            yield return new("tabs.pin", "Unpin Tab", () => SetAddressPins([tab], pinned: false));
            if (Prefs.ShowsPinRows)
                yield return new("tabs.pinDisplay", tab.PinnedAsRow ? "Show Pin as Square" : "Show Pin as Row", () =>
                {
                    tab.PinnedAsRow = !tab.PinnedAsRow;
                    Draw();
                    app.Dirty();
                });
            yield break;
        }
        if (tab.IsPin) yield break;
        var targets = browser.Selection.Contains(tab.Id)
            ? browser.DrawnTabs.Where(item => browser.Selection.Contains(item.Id) && !item.IsPin && !item.Private &&
                Address.IsBookmark(item.Url)).ToArray()
            : [tab];
        var name = targets.Length > 1 ? $"Pin {targets.Length} Tabs" : "Pin Tab";
        yield return new("tabs.pin", name, () => SetAddressPins(targets, pinned: true));
        if (Prefs.ShowsPinRows)
            yield return new("tabs.pinRow", name + (targets.Length > 1 ? " as Rows" : " as Row"),
                () => SetAddressPins(targets, pinned: true, row: true));
    }

    private void SetAddressPins(Tab[] tabs, bool pinned, bool row = false)
    {
        foreach (var tab in tabs.Where(browser.Space.Tabs.Contains)) tab.SetPin(pinned, row);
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
