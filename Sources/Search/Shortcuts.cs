using System.Runtime.InteropServices;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal sealed record Shortcut(string Id, string Title, Key Key, ModifierKeys Modifiers, string Default);

    private const ModifierKeys Ctrl = ModifierKeys.Control;
    private const ModifierKeys Shift = ModifierKeys.Shift;
    private const ModifierKeys Alt = ModifierKeys.Alt;

    private static readonly Shortcut[] Commands =
    [
        new("window", "New window", Key.N, Ctrl, "Ctrl+N"),
        new("spaces.next", "Next space", Key.None, ModifierKeys.None, ""),
        new("spaces.previous", "Previous space", Key.None, ModifierKeys.None, ""),
        new("spaces.new", "New space", Key.None, ModifierKeys.None, ""),
        new("spaces.export", "Export spaces", Key.None, ModifierKeys.None, ""),
        new("profiles.next", "Next profile", Key.None, ModifierKeys.None, ""),
        new("profiles.previous", "Previous profile", Key.None, ModifierKeys.None, ""),
        new("closeWindow", "Close window", Key.W, Ctrl | Shift, "Ctrl+Shift+W"),
        new("quit", "Exit Search", Key.Q, Ctrl, "Ctrl+Q"),
        new("private", "New private tab", Key.N, Ctrl | Shift, "Ctrl+Shift+N"),
        new("address", "Focus address", Key.L, Ctrl, "Ctrl+L"),
        new("switch", "Switch tab", Key.K, Ctrl, "Ctrl+K"),
        new("nextTab", "Next tab", Key.Tab, Ctrl, "Ctrl+Tab"),
        new("previousTab", "Previous tab", Key.Tab, Ctrl | Shift, "Ctrl+Shift+Tab"),
        new("newTab", "New tab", Key.T, Ctrl, "Ctrl+T"),
        new("closeTab", "Close tab", Key.W, Ctrl, "Ctrl+W"),
        new("tabs.closeAbove", "Close tabs above", Key.None, ModifierKeys.None, ""),
        new("tabs.closeBelow", "Close tabs below", Key.None, ModifierKeys.None, ""),
        new("tabs.closeOthers", "Close other tabs", Key.None, ModifierKeys.None, ""),
        new("tabs.rename", "Rename tab", Key.None, ModifierKeys.None, ""),
        new("tabs.visitedBack", "Previous Visited Tab", Key.None, ModifierKeys.None, ""),
        new("tabs.visitedForward", "Next Visited Tab", Key.None, ModifierKeys.None, ""),
        new("tabs.sleep", "Put Tab to Sleep", Key.None, ModifierKeys.None, ""),
        new("history.archive", "Archived Tabs…", Key.None, ModifierKeys.None, ""),
        new("bookmarks.bar", "Show Bookmarks Bar", Key.None, ModifierKeys.None, ""),
        new("bookmarks.all", "Bookmark all tabs", Key.None, ModifierKeys.None, ""),
        new("reopen", "Reopen closed tab", Key.T, Ctrl | Shift, "Ctrl+Shift+T"),
        new("back", "Back", Key.OemOpenBrackets, Ctrl, "Ctrl+["),
        new("forward", "Forward", Key.OemCloseBrackets, Ctrl, "Ctrl+]"),
        new(AddressCommands.BackHistory, "Show Back History", Key.None, ModifierKeys.None, ""),
        new(AddressCommands.ForwardHistory, "Show Forward History", Key.None, ModifierKeys.None, ""),
        new("previousTabBracket", "Previous tab by position", Key.OemOpenBrackets, Ctrl | Shift, "Ctrl+Shift+["),
        new("nextTabBracket", "Next tab by position", Key.OemCloseBrackets, Ctrl | Shift, "Ctrl+Shift+]"),
        new("layout", "Move tabs to the side or top", Key.S, Ctrl | Shift, "Ctrl+Shift+S"),
        new("sidebar", "Fold or show tabs", Key.S, Ctrl, "Ctrl+S"),
        new("bookmark", "Bookmark this page", Key.B, Ctrl | Shift, "Ctrl+Shift+B"),
        new("bookmarks", "Show bookmarks", Key.B, Ctrl | Alt, "Ctrl+Alt+B"),
        new("reader", "Reading mode", Key.R, Ctrl | Shift, "Ctrl+Shift+R"),
        new("view.dusk", "Darken This Site", Key.D, Ctrl | Shift, "Ctrl+Shift+D"),
        new("view.duskPause", "Pause Darkening", Key.D, Ctrl | Shift | Alt, "Ctrl+Alt+Shift+D"),
        new("pip", "Float video", Key.P, Ctrl | Shift, "Ctrl+Shift+P"),
        new("hide", "Hide Elements…", Key.H, Ctrl | Shift, "Ctrl+Shift+H"),
        new("hidden", "Show hidden elements", Key.U, Ctrl | Shift, "Ctrl+Shift+U"),
        new("find", "Find on page", Key.F, Ctrl, "Ctrl+F"),
        new("help.feedback", "Send Feedback", Key.F, Ctrl | Shift, "Ctrl+Shift+F"),
        new("view.capture", "Capture…", Key.None, ModifierKeys.None, ""),
        new("view.style", "Edit Site Style…", Key.None, ModifierKeys.None, ""),
        new("view.toolbar", "Show Toolbar", Key.None, ModifierKeys.None, ""),
        new("view.sitePanel", "Show Side Panel", Key.None, ModifierKeys.None, ""),
        new("view.translate", "Translate Page", Key.None, ModifierKeys.None, ""),
        new("spaces.spread", "Every space side by side", Key.None, ModifierKeys.None, ""),
        new("edit.findNext", "Find next", Key.G, Ctrl, "Ctrl+G"),
        new("edit.findPrevious", "Find previous", Key.G, Ctrl | Shift, "Ctrl+Shift+G"),
        new("duplicate", "Duplicate tab", Key.D, Ctrl, "Ctrl+D"),
        new("file.share", "Share…", Key.None, ModifierKeys.None, ""),
        new("copy", "Copy address", Key.C, Ctrl | Shift, "Ctrl+Shift+C"),
        new("tabs.copyMarkdown", "Copy as Markdown Link", Key.None, ModifierKeys.None, ""),
        new("edit.copyCleanLink", "Copy clean link", Key.C, Ctrl | Shift | Alt, "Ctrl+Alt+Shift+C"),
        new("paste", "Paste and go", Key.V, Ctrl | Shift, "Ctrl+Shift+V"),
        new("history", "Show history", Key.Y, Ctrl, "Ctrl+Y"),
        new("download", "Show downloads", Key.J, Ctrl | Shift, "Ctrl+Shift+J"),
        new("toggleDownloadsPanel", "Toggle downloads side panel", Key.None, ModifierKeys.None, ""),
        new("preferences", "Settings", Key.OemComma, Ctrl, "Ctrl+,"),
        new("passwords", "Passwords", Key.L, Ctrl | Alt, "Ctrl+Alt+L"),
        new("reload", "Reload Page", Key.R, Ctrl, "Ctrl+R"),
        new("reloadOrigin", "Reload Page From Origin", Key.R, Ctrl | Alt, "Ctrl+Alt+R"),
        new("split", "Split or separate tabs", Key.N, Ctrl | Alt, "Ctrl+Alt+N"),
        new("paneLeft", "Focus previous pane", Key.Left, Ctrl | Alt, "Ctrl+Alt+Left"),
        new("paneRight", "Focus next pane", Key.Right, Ctrl | Alt, "Ctrl+Alt+Right"),
        new("site", "Site card", Key.I, Ctrl, "Ctrl+I"),
        new("fullscreen", "Full screen", Key.F11, ModifierKeys.None, "F11"),
        new("developer", "Developer tools", Key.F12, ModifierKeys.None, "F12"),
        new("view.webInspector", "Web Inspector", Key.I, Ctrl | Shift, "Ctrl+Shift+I"),
        new("view.webConsole", "Show web console", Key.J, Ctrl | Alt, "Ctrl+Alt+J"),
        new("view.inspectElement", "Inspect element", Key.C, Ctrl | Alt, "Ctrl+Alt+C"),
        new("view.developerMode", "Developer Mode", Key.I, Ctrl | Alt | Shift, "Ctrl+Alt+Shift+I"),
        new("extensions", "Extensions", Key.E, Ctrl | Alt, "Ctrl+Alt+E"),
        new("openFile", "Open file", Key.O, Ctrl, "Ctrl+O"),
        new("print", "Print", Key.P, Ctrl, "Ctrl+P"),
        new("zoomIn", "Zoom in", Key.OemPlus, Ctrl, "Ctrl+="),
        new("zoomOut", "Zoom out", Key.OemMinus, Ctrl, "Ctrl+-"),
        new("zoomReset", "Actual size", Key.D0, Ctrl, "Ctrl+0")
    ];

    internal IEnumerable<Shortcut> Shortcuts
    {
        get
        {
            foreach (var command in Commands)
                if ((command.Id != "view.capture" || Prefs.CapturesPages) && (command.Id != "view.style" || Prefs.SitesStyles))
                    yield return command;
            for (var n = 1; n <= 9; n++)
            {
                var key = Key.D0 + n;
                yield return new($"spaces.{n}", $"Space {n}", key, Prefs.SpacesOnControl ? Ctrl : Ctrl | Alt,
                    Prefs.SpacesOnControl ? $"Ctrl+{n}" : $"Ctrl+Alt+{n}");
                yield return new($"profiles.{n}", $"Profile {n}", Key.None, ModifierKeys.None, "");
            }
        }
    }

    internal static bool ParseShortcut(string text, out Key key, out ModifierKeys mods)
    {
        key = Key.None;
        mods = ModifierKeys.None;
        try
        {
            if (new KeyGestureConverter().ConvertFromInvariantString(text) is not KeyGesture gesture)
                return false;
            key = gesture.Key;
            mods = gesture.Modifiers;
            return true;
        }
        catch (Exception error) when (error is NotSupportedException or ArgumentException or FormatException) { return false; }
    }

    private bool MatchesShortcut(Shortcut shortcut, Key key, ModifierKeys mods)
    {
        if (key == Key.None) return false;
        if (Prefs.Shortcuts.TryGetValue(shortcut.Id, out var custom))
        {
            if (custom.Length == 0) return false;
            if (ParseShortcut(custom, out var alternateKey, out var alternateMods))
                return key == alternateKey && mods == alternateMods;
        }
        return key == shortcut.Key && mods == shortcut.Modifiers;
    }

    internal bool IsSwitcherGesture(Key key, ModifierKeys mods) =>
        Shortcuts.Any(s => s.Id is "nextTab" or "previousTab" && MatchesShortcut(s, key, mods));

    internal Shortcut? ShortcutOwner(Key key, ModifierKeys mods, string except) => Shortcuts.FirstOrDefault(
        shortcut => shortcut.Id != except && MatchesShortcut(shortcut, key, mods));

    internal bool RunShortcut(Key key, ModifierKeys mods)
    {
        if (Welcoming) return false;
        if (key is not (Key.LeftCtrl or Key.RightCtrl or Key.LeftShift or Key.RightShift or
            Key.LeftAlt or Key.RightAlt or Key.LWin or Key.RWin) && (key != Key.Z || mods != Ctrl))
            browser.ForgetCloseUndo();
        if (app.HasAgent && App.IsStopAgentKey(key, mods)) { app.StopAgent(); return true; }
        if (key == Key.F && mods == ModifierKeys.Alt) { ShowMainMenu(chrome); return true; }
        if (overlay.Visibility != Visibility.Visible && (spreadSettings ?? settings)?.KeepsKey(key, mods) == true) return false;
        if (TakePeekKey(key, mods)) return true;
        if (TakeHistoryPickKey(key, mods)) return true;
        if (key == Key.Escape && mods == ModifierKeys.None && CancelWebInspectorPick()) return true;
        if (TryWebInspectorKey(key, mods)) return true;
        if (TakeLittleMenuKey(key, mods)) return true;
        if (SwitcherKey(key, mods)) return true;
        if (HandlePageFullScreenKey(key, mods)) return true;
        if (key == Key.Escape && CancelPageCapture()) return true;
        if (key == Key.Z && mods == Ctrl && (peek ?? ActivePage)?.UndoPicking() == true) return true;
        if (key == Key.Z && mods == Ctrl && TakeCloseUndo()) return true;
        if (key == Key.Escape && mods == ModifierKeys.None && CancelSplitResize()) return true;
        if (nameEditor?.IsKeyboardFocusWithin == true && key is Key.Escape or Key.Enter) return false;
        if (key == Key.Escape && EscapeHomeSite()) return true;
        if (key == Key.S && mods == (Ctrl | Shift) && CurrentMarkdown is { } preview)
        {
            preview.SaveAs();
            return true;
        }
        if (key == Key.S && mods == Ctrl && CurrentMarkdown is { } document)
        {
            document.Save();
            return true;
        }
        if (key == Key.Escape)
        {
            if ((peek ?? ActivePage)?.ReleasePointer() == true) return true;
            if ((peek ?? ActivePage)?.CancelPermission() == true) return true;
            if (siteChip != null) { ClearSiteSearch(); return true; }
            if (HasFloatingDownloads) { CloseDownloadsPopup(); return true; }
            if (overlay.Visibility == Visibility.Visible) { cancelSpaceLook?.Invoke(); DismissOverlay(); }
            else if ((peek ?? ActivePage)?.CancelPicker() == true) { }
            else if (findTerm is not null) CloseFind();
            else if (peek is not null) DismissPeek();
            else if (extensionPanel != null) CloseExtensionPanel();
            else if (CloseSpacesSpread()) { }
            else if (CloseWebPanel()) { }
            else if (LittlePreview && CloseLittleOnEscape(mods)) CloseRequested();
            else if (hiddenRevealed) { hiddenRevealed = false; DrawChrome(); }
            else if (browser.Selection.Count > 0) { browser.Selection.Clear(); DrawChrome(); }
            else if (Prefs.EscapeStopsLoading && (ActivePage?.Loading == true || MarkdownOpening)) StopLoading();
            else if (fullScreen && Prefs.EscapeTwice) return EscapeWindowFullScreen();
            else return false;
            return true;
        }

        if (switchMode && overlay.Visibility == Visibility.Visible && key == Key.Tab && mods.HasFlag(Ctrl))
        {
            MoveOffer(mods.HasFlag(Shift) ? -1 : 1);
            return true;
        }
        if (key is >= Key.D1 and <= Key.D9)
        {
            var index = key - Key.D1;
            if (mods == (Prefs.UsesSpaces && Prefs.SpacesOnControl ? Ctrl | Alt : Ctrl) &&
                (SelectNumberedSplit(index) || SelectNumberedTab(index))) return true;
        }
        if (key == Key.F3 && findTerm is not null)
        {
            FindAgain(mods.HasFlag(Shift));
            return true;
        }
        if (mods == Alt && key is Key.Left or Key.Right)
        {
            _ = StepPage(key == Key.Left, peek ?? ActivePage);
            return true;
        }
        if (RunZoomVariant(key, mods)) return true;
        foreach (var shortcut in Shortcuts)
        {
            if (!MatchesShortcut(shortcut, key, mods)) continue;
            if (shortcut.Id is "view.dusk" or "view.duskPause" && !Prefs.DarkenPages) return false;
            if (shortcut.Id is "nextTab" or "previousTab")
            {
                CycleRecent(shortcut.Id == "nextTab" ? 1 : -1);
                if (!mods.HasFlag(Ctrl)) AcceptSwitcher();
                return true;
            }
            if (LittlePreview && shortcut.Id is not (AddressCommands.BackHistory or AddressCommands.ForwardHistory) &&
                TakeLittleShortcut(shortcut.Id)) return true;
            if (shortcut.Id.StartsWith("spaces.", StringComparison.Ordinal) &&
                int.TryParse(shortcut.Id.AsSpan(7), out var number))
            {
                if (!Prefs.UsesSpaces || PrivateWindow || app.OneWindowSpaces(this).ElementAtOrDefault(number - 1) is not { } space) return false;
                ChangeSpace(space);
                return true;
            }
            if (address?.IsKeyboardFocusWithin == true && shortcut.Id is "back" or "forward" or "zoomIn" or "zoomOut" or "zoomReset")
                return false;
            // WebView2 can forward PreviewKeyDown from its accelerator callback.
            _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () => ExecuteCommand(shortcut.Id));
            return true;
        }
        return false;
    }

    internal void ExecuteCommand(string id)
    {
        if (closed) return;
        var target = peek ?? ActivePage;
        if (id.StartsWith("profiles.", StringComparison.Ordinal))
        {
            var profiles = app.OneWindowSpaces(this).GroupBy(space => space.Profile).ToArray();
            var current = Array.FindIndex(profiles, group => group.Key == browser.Space.Profile);
            var index = id switch
            {
                "profiles.next" => (current + 1) % profiles.Length,
                "profiles.previous" => (current + profiles.Length - 1) % profiles.Length,
                _ => int.TryParse(id.AsSpan(9), out var n) ? n - 1 : -1,
            };
            if (index != current && profiles.ElementAtOrDefault(index) is { } profile && !app.TryJoinProfile(this, profile.Key))
                ChangeSpace(profile.MaxBy(space => space.Active?.LastUsed ?? DateTimeOffset.MinValue)!);
            return;
        }
        if (id.StartsWith("spaces.", StringComparison.Ordinal) && int.TryParse(id.AsSpan(7), out var number))
        {
            if (app.OneWindowSpaces(this).ElementAtOrDefault(number - 1) is { } numbered) ChangeSpace(numbered);
            return;
        }
        switch (id)
        {
            case "window": app.OpenWindow(); break;
            case "closeWindow": CloseRequested(); break;
            case "quit": app.ExitSearch(); break;
            case "newTab": LaunchNewTab(); break;
            case "blankTab": OpenTab(isPrivate: Active?.Private == true, focus: true); break;
            case "newSpace": case "spaces.new": CreateSpace(false); break;
            case "spaces.next": case "spaces.previous":
                if (Prefs.UsesSpaces && AdjacentProfileSpace(id == "spaces.next" ? 1 : -1) is { } space) ChangeSpace(space);
                break;
            case "spaces.export": ExportSpaces(); break;
            case "private": OpenTab(isPrivate: true, focus: true); break;
            case "address":
                if (address != null && !switchMode && !launching && Active?.Url != Address.Blank) DismissOverlay();
                else FocusAddress(Prefs.FloatingAddressOnCommand);
                break;
            case "switch": OpenSwitcher(); break;
            case "closeTab": CloseFront(); break;
            case "tabs.closeAbove": CloseSet(TabCloseAction.Above, Active); break;
            case "tabs.closeBelow": CloseSet(TabCloseAction.Below, Active); break;
            case "tabs.closeOthers": CloseSet(TabCloseAction.Others, Active); break;
            case "tabs.rename": if (Active != null) RenameFromMenu(Active); break;
            case "tabs.visitedBack": case "tabs.visitedForward":
                if (browser.VisitedTab(id == "tabs.visitedBack") is { } visited) Select(browser.SplitEntry(visited));
                break;
            case "bookmarks.bar": Prefs.ShowBookmarksBar = !Prefs.ShowBookmarksBar; app.PreferencesChanged(); break;
            case "reopen": ReopenPages(); break;
            case "nextTab": CycleRecent(1); break;
            case "previousTab": CycleRecent(-1); break;
            case "nextTabBracket": CycleTab(1); break;
            case "previousTabBracket": CycleTab(-1); break;
            case "back": _ = StepPage(true, target); break;
            case "forward": _ = StepPage(false, target); break;
            case AddressCommands.BackHistory: case AddressCommands.ForwardHistory:
                _ = ShowTabHistory(id == AddressCommands.BackHistory);
                break;
            case "layout": Prefs.Layout = top ? TabLayout.Sidebar : TabLayout.AcrossTop; app.PreferencesChanged(); break;
            case "sidebar": Fold(); break;
            case "bookmark": BookmarkPage(); break;
            case "bookmarks.all": BookmarkAllTabs(); break;
            case "bookmarks": ShowLibrary(LibraryPage.Bookmarks); break;
            case "history": ShowLibrary(LibraryPage.History); break;
            case "download": ShowDownloads(); break;
            case "toggleDownloadsPanel": ShowDownloadsSidePanel(toggle: true); break;
            case "tabs.sleep": SleepFront(); break;
            case "history.archive": ShowArchive(); break;
            case "view.reader": case "reader": if (target is not null) _ = target.ToggleReader(); break;
            case "view.dusk": target?.ToggleDusk(); break;
            case "view.duskPause":
                if (!Prefs.DarkenPages) break;
                app.PauseDusk();
                Status(app.DuskPaused ? "Pages as their sites made them" : "Light pages darkened again");
                break;
            case "view.float": case "pip": if (target is not null) _ = target.PictureInPicture(); break;
            case "hide": CancelPageCapture(); if (target is not null) _ = target.PickElement(); break;
            case "hidden": ShowHidden(); break;
            case "find":
                if (spreadSettings != null) spreadSettings.FocusSearch();
                else if (Active?.Url == Address.Settings) settings?.FocusSearch();
                else OpenFind();
                break;
            case "edit.findNext": if (findTerm != null) FindAgain(false); break;
            case "edit.findPrevious": if (findTerm != null) FindAgain(true); break;
            case "view.capture": if (Prefs.CapturesPages) CaptureScreenshot(); break;
            case "view.style": if (Prefs.SitesStyles) EditSiteStyle(); break;
            case "view.toolbar": Prefs.ToggleToolbar(); app.PreferencesChanged(); break;
            case "view.translate": TranslatePage(); break;
            case "view.sitePanel": WebPanelCommands().FirstOrDefault().Item2?.Invoke(); break;
            case "spaces.spread": if (Prefs.ShowsSpacesSpread && !PrivateWindow && !top) ShowSpacesSpread(); break;
            case "duplicate": if (Active is { } original) OpenTab(original.Url, original.Private); break;
            case "file.share":
                if ((target?.Tab ?? Active) is { } shareTab) ShareTabs([shareTab]);
                break;
            case "copy": CopyTabAddresses(); break;
            case "tabs.copyMarkdown": CopyMarkdownLink(target?.Tab); break;
            case "edit.copyCleanLink": CopyTabAddresses(target?.Tab, true); break;
            case "paste": if (Clipboard.ContainsText()) SubmitAddress(Clipboard.GetText(), false); break;
            case "preferences": OpenSettings(); break;
            case "help.feedback": WriteFeedback(); break;
            case "passwords": ShowSettingsCategory("Passwords"); break;
            case "reload": ReloadPages(); break;
            case "reloadOrigin": ReloadPages(fromOrigin: true); break;
            case "split": ToggleSplit(); break;
            case "paneLeft": MovePane(-1); break;
            case "paneRight": MovePane(1); break;
            case "site": ShowSiteCard(); break;
            case "fullscreen": ToggleFullScreen(); break;
            case "developer": if (Prefs.EnableDeveloperTools) target?.OpenSleepProtectedDevTools(); break;
            case "view.webInspector": ToggleWebInspector(); break;
            case "view.webConsole": ShowWebConsole(); break;
            case "view.inspectElement": InspectWebElement(); break;
            case "view.developerMode": ToggleDeveloperMode(); break;
            case "extensions": ShowExtensions(null); break;
            case "openFile":
                if (LittlePreview) KeepLittlePage();
                else if (FrontPeek != null) KeepPeek(false);
                else OpenFile();
                break;
            case "print": (target?.Core ?? CurrentMarkdown?.PreviewCore)?.ShowPrintUI(CoreWebView2PrintDialogKind.System); break;
            case "zoomIn": case "zoomOut": case "zoomReset": ZoomCommand(id); break;
        }
    }

    private readonly record struct NavigationState(bool Back, bool Forward, bool Loading, bool ReloadEnabled, bool FromOrigin);

    private NavigationState NavigationFor(Tab? pane = null)
    {
        // A kept Peek can stay in front when a different split pane takes focus.
        var preview = peek;
        if (pane != null && pane != Active)
            preview = Prefs.KeepPeeksOpen ? PeeksFor(pane).LastOrDefault() ?? peek : null;
        var tab = preview?.Tab ?? pane ?? Active;
        if (tab == null) return default;
        var page = preview ?? web.GetValueOrDefault(tab.Id);
        var history = preview == null && markdownStates.TryGetValue(tab, out var saved) ? saved : null;
        var hasPage = tab.Url != Address.Blank;
        var loading = hasPage && (page?.Loading == true || history is { Document: not null, Error: null } &&
            !documents.ContainsKey(tab.Id));
        var isWeb = IsWebForReload(tab);
        var reload = loading || preview != null ? isWeb : browser.ReloadTargets(front: pane).Any(IsWebForReload);
        return new(hasPage && (page?.Core?.CanGoBack == true || history?.Back.Count > 0),
            hasPage && (page?.Core?.CanGoForward == true || history?.Forward.Count > 0), loading, reload, isWeb);
    }

    private static Uri? ReloadAddress(Tab tab) => tab.Url != Address.Blank &&
        Uri.TryCreate(tab.Url, UriKind.Absolute, out var address) && Address.IsWebContent(address) ? address : null;

    private bool IsWebForReload(Tab tab) => ReloadAddress(tab) is { } address &&
        !(markdownStates.TryGetValue(tab, out var state) && state.Document != null) &&
        (web.ContainsKey(tab.Id) || !AcceptsMarkdown(address));

    private static void SetNavigationEnabled(Button button, bool enabled)
    {
        // TabBar.swift's Helm.dimmed is a single 50% fade. Stacking it with
        // the general button template makes the small chevrons disappear.
        button.Template = Design.NavigationButton.Value;
        button.IsEnabled = enabled;
        button.Opacity = enabled || SystemParameters.HighContrast ? 1 : .5;
    }

    private ContextMenu? MakeReloadMenu(NavigationState nav, Tab? pane = null)
    {
        if (nav.Loading || !nav.ReloadEnabled && !nav.FromOrigin) return null;
        return Design.Menu(ReloadMenuCommands(nav.ReloadEnabled, nav.FromOrigin, pane));
    }

    private IEnumerable<(string Name, Action? Run)> ReloadMenuCommands(bool reload, bool origin, Tab? pane = null)
    {
        if (reload) yield return ("Reload Page", () => ReloadPages(pane: pane));
        if (origin) yield return ("Reload Page From Origin", () => ReloadPages(fromOrigin: true, pane: pane));
    }

    private bool CanReloadPages(bool fromOrigin = false) => peek is { } preview ? ReloadAddress(preview.Tab) != null :
        browser.ReloadTargets(fromOrigin).Any(tab => ReloadAddress(tab) != null);

    private void PressReload(Tab? pane = null)
    {
        var nav = NavigationFor(pane);
        if (!nav.ReloadEnabled) return;
        if (!nav.Loading) ReloadPages(pane: pane);
        else if (pane == null || FocusReloadPane(pane)) StopLoading();
    }

    private bool FocusReloadPane(Tab pane)
    {
        if (!browser.Space.Panes.Contains(pane.Id)) return false;
        if (Active == pane) return true;
        // Focusing a split pane normally clears the picks. Keep them for Reload Page.
        var selection = browser.Selection.ToArray();
        FocusPane(pane);
        if (selection.Length > 0)
        {
            browser.Selection.UnionWith(selection);
            DrawChrome();
        }
        return true;
    }

    private void ReloadPages(bool fromOrigin = false, Tab? pane = null)
    {
        if (pane != null && !FocusReloadPane(pane)) return;
        if (peek is { } preview)
        {
            if (ReloadAddress(preview.Tab) != null) _ = preview.ReloadForNavigation(fromOrigin);
            return;
        }
        foreach (var tab in browser.ReloadTargets(fromOrigin, pane))
        {
            if (ReloadAddress(tab) == null) continue;
            if (tab == Active && ReloadMarkdown()) continue;
            if (tab != Active && markdownStates.TryGetValue(tab, out var state) && state.Document != null)
            {
                if (!CanCloseDocument(tab)) continue;
                LeaveMarkdown(tab, state);
                _ = MarkdownSurface(tab);
                if (browser.Space.Panes.Contains(tab.Id)) Draw();
            }
            else if (web.GetValueOrDefault(tab.Id) is { } page) _ = page.ReloadForNavigation(fromOrigin);
            else if (MarkdownSurface(tab) == null) _ = GetPage(tab).StartAsync();
        }
    }

    internal static double? WheelFactor(int delta, ModifierKeys modifiers, bool phased, bool enabled)
    {
        const int WindowsWheelNotch = 120;
        var notch = new WheelZoom.Notch(modifiers.HasFlag(Ctrl), (modifiers & ~Ctrl) != ModifierKeys.None,
            delta % WindowsWheelNotch != 0, phased, delta);
        return WheelZoom.Factor(notch, enabled);
    }

    private void CycleTab(int step)
    {
        var shared = PrivateWindow || browser.HidesPins ? [] : Library.SharedPins.Select(pin =>
            SharedPage(pin) ?? new Tab { SharedPinUrl = pin.Url }).ToArray();
        if (browser.StepTab(step, shared) is not { } tab) return;
        if (!browser.Space.Tabs.Contains(tab) && Library.SharedPins.Find(pin => pin.Url == tab.SharedPinUrl) is { } pin)
            OpenSharedPin(pin);
        else Select(browser.SplitEntry(tab));
    }

    private bool SelectNumberedSplit(int index)
    {
        if (browser.Space.Splits.Count == 0) return false;
        var targets = TabTargets();
        var shared = CountSharedTargets;
        var slot = Browser.NumberIndex(index + 1, shared + targets.Count) - shared;
        if (slot < 0) return false;
        var target = targets[slot];
        var pane = browser.SplitEntry(target.Page);
        if (pane == target.Page) return false;
        if (browser.PreviousForNumber(pane) is { } previous) Select(previous);
        else Select(pane, keepFolded: target.Folded);
        return true;
    }

    private void Fold()
    {
        if (!top && Prefs.HideSidebarUntilHover && Prefs.Sidebar != SidebarState.Hidden)
        {
            hiddenRevealed = false;
            dockedOverride = !dockedOverride;
            DrawChrome();
            return;
        }
        hiddenRevealed = false;
        if (Prefs.NarrowStrip && Prefs.Sidebar != SidebarState.Hidden)
        {
            Prefs.Narrowed = false;
            app.PreferencesChanged();
            return;
        }
        Prefs.Sidebar = Prefs.Sidebar switch
        {
            SidebarState.Full when !top && Prefs.FoldToIcons => SidebarState.Icons,
            SidebarState.Icons when !top && Prefs.FoldToIcons => SidebarState.Full,
            SidebarState.Full or SidebarState.Icons => SidebarState.Hidden,
            _ => SidebarState.Full
        };
        app.PreferencesChanged();
    }

    private void ToggleSplit()
    {
        if (browser.SplitSelection())
        {
            Draw();
            app.Dirty();
            return;
        }
        if (Active is not { } target || Address.IsInternal(target.Url)) return;
        if (browser.Space.Panes.Count > 1)
        {
            browser.Separate();
            Draw();
            app.Dirty();
            return;
        }
        SplitWithNewPage(target);
    }

    private void SplitWithNewPage(Tab target)
    {
        if (!browser.SplitWithNewTab(target)) return;
        DismissOverlay();
        Draw();
        app.Dirty();
        FocusAddress(false);
    }

    private void MovePane(int step)
    {
        var ids = browser.Space.Panes.ToList();
        if (ids.Count < 2 || Active is not { } tab) return;
        var index = (ids.IndexOf(tab.Id) + step + ids.Count) % ids.Count;
        if (browser.Space.Tabs.Find(item => item.Id == ids[index]) is { } pane) Select(pane);
    }

    // Toggling an existing browser is distinct from opening a transient link preview.
    // Keep its normal placement intact even if Search exits in Little mode.
    private sealed record RegularFrame(Rect Bounds, WindowState State, double MinWidth, double MinHeight, bool Topmost);
    private RegularFrame? beforeLittle;

    internal void ToggleLittle()
    {
        if (LittlePreview) { KeepLittlePage(); return; }
        if (WebsitePopup) return;
        EndFullScreen();
        if (beforeLittle is { } frame)
        {
            WindowState = WindowState.Normal;
            MinWidth = frame.MinWidth;
            MinHeight = frame.MinHeight;
            SetProfileWindowBounds(frame.Bounds);
            Topmost = frame.Topmost;
            WindowState = frame.State;
            little = false;
            beforeLittle = null;
        }
        else
        {
            beforeLittle = new(ProfileWindowBounds(), WindowState, MinWidth, MinHeight, Topmost);
            little = true;
            WindowState = WindowState.Normal;
            MinWidth = Math.Min(420, MinWidth);
            MinHeight = Math.Min(320, MinHeight);
            Width = Math.Min(520, SystemParameters.WorkArea.Width);
            Height = Math.Min(400, SystemParameters.WorkArea.Height);
            Topmost = true;
        }
        DrawChrome();
        app.Dirty();
    }

    private void CaptureRegularFrame(WindowSession session)
    {
        if (beforeLittle is not { } frame) return;
        session.Width = frame.Bounds.Width;
        session.Height = frame.Bounds.Height;
        session.Left = frame.Bounds.Left;
        session.Top = frame.Bounds.Top;
        session.Maximized = frame.State == WindowState.Maximized;
    }

    private void CopyAddress(string url, bool clean = false)
    {
        if (url == Address.Blank) return;
        try
        {
            Clipboard.SetText(AddressForCopy(url, clean));
            Status("Address copied.");
        }
        catch (COMException) { Status("The clipboard is busy."); }
    }

    private void OpenFile()
    {
        var dialog = new OpenFileDialog { Filter = "Web pages and documents|*.htm;*.html;*.pdf;*.txt;*.md;*.markdown;*.svg|All files|*.*" };
        if (dialog.ShowDialog(this) == true)
            OpenTab(new Uri(dialog.FileName).AbsoluteUri, Active?.Private == true);
    }

    private void BookmarkPage()
    {
        BookmarkTab(peek?.Tab ?? Active, launching ? address?.Text : null);
    }

    private ContextMenu TabMenu(Tab tab)
    {
        var menu = Design.Menu([
            (tab.Pinned ? "Unpin tab" : "Pin tab", () =>
            {
                if (tab.Private || Address.IsInternal(tab.Url)) return;
                tab.SetPin(!tab.Pinned);
                Draw();
                app.Dirty();
            }),
            ("Pin as row", () =>
            {
                if (tab.Private || Address.IsInternal(tab.Url)) return;
                tab.SetPin(true, row: true);
                Prefs.ListPins = true;
                Draw();
                app.Dirty();
            }),
            ("Pin in folder…", () => GroupTab(tab, pinned: true)),
            ("Pin in every space", () => SharePin(tab)),
            ("Rename tab", () => RenameFromMenu(tab)),
            ("Duplicate tab", () => OpenTab(tab.Url, tab.Private)),
            ("Move to new window", () => MoveToWindow(tab)),
            ("Group tab…", () => GroupTab(tab)),
            (tab.Muted ? "Unmute tab" : "Mute tab", () => ToggleMute(tab)),
            ("Put Tab to Sleep", () => SleepByHand(tab)),
            (tab.Awake || Prefs.KeepsAwake(tab) ? "Let this site sleep" : "Keep this site awake", () =>
            {
                Prefs.KeepAwake(tab, !(tab.Awake || Prefs.KeepsAwake(tab)));
                app.PreferencesChanged();
            }),
            ("Add page to Split View", () => SplitWithNewPage(tab)),
            ("Copy address", () => CopyTabAddresses(tab)),
            ("Share…", ShareAddress(tab) != null || browser.Selection.Contains(tab.Id) &&
                browser.TabsToShare(tab).Any(item => ShareAddress(item) != null)
                ? () => ShareTabs(browser.TabsToShare(tab)) : null),
            ("Copy as Markdown Link", () => CopyMarkdownLink(tab)),
            ("Copy clean address", () => CopyTabAddresses(tab, true)),
            ("", null),
            (top ? "Close tabs to the left" : "Close tabs above", () => CloseSet(TabCloseAction.Above, tab)),
            (top ? "Close tabs to the right" : "Close tabs below", () => CloseSet(TabCloseAction.Below, tab)),
            ("Close other tabs", () => CloseSet(TabCloseAction.Others, tab)),
            ("Close tab", () => CloseTab(tab))
        ]);
        AddHomeTileMenu(menu, tab);
        AddSplitTabMenu(menu, tab);
        if (CanOpenInLittleWindow(tab))
        {
            var small = new MenuItem { Header = "Open in Small Window" };
            small.Click += (_, _) => OpenInLittleWindow(tab);
            menu.Items.Add(small);
        }
        AddGroundCommand(menu, tab);
        if (CanShowWebPanel(tab))
        {
            var inPanel = new MenuItem { Header = "Open in Side Panel" };
            inPanel.Click += (_, _) => ShowWebPanel(tab);
            menu.Items.Add(inPanel);
        }
        AddBrowserMenu(menu, tab, () => tab.Url, 1);
        if (Prefs.BookmarksFromMenu && Address.IsBookmark(tab.Url))
        {
            var bookmark = new MenuItem { Header = BookmarkCommand(tab) };
            bookmark.Click += (_, _) => BookmarkTab(tab);
            menu.Items.Insert(1, bookmark);
        }
        if (browser.ShouldPutAway(tab, force: true))
        {
            var putAway = new MenuItem { Header = "Put away" };
            putAway.Click += (_, _) => PutAway(tab, force: true);
            menu.Items.Insert(menu.Items.Count - 1, putAway);
        }
        if (tab.IsPin && menu.Items[^1] is MenuItem close) close.IsEnabled = CanCloseTab(tab);
        if (tab.Pinned)
        {
            void Add(string name, Action run)
            {
                var item = new MenuItem { Header = name };
                item.Click += (_, _) => run();
                menu.Items.Insert(0, item);
            }
            Add("Delete pin", () => CloseTab(tab, single: true, deletePin: true));
            Add("Change letter…", () => EditPinLetter(tab));
            if (PinIconHome.Away(tab))
            {
                Add("Replace pinned page with current URL", () =>
                {
                    tab.PinHome = tab.Url;
                    tab.PinTitle = tab.Title;
                    DrawChrome();
                    app.Dirty();
                });
                Add("Back to pinned page", () => GoToPinHome(tab));
            }
        }
        return menu;
    }

    private void GroupTab(Tab tab, bool pinned = false)
    {
        if (tab.Private || Address.IsInternal(tab.Url)) return;
        if (pinned && browser.Space.Splits.Any(split => split.Contains(tab.Id)))
        {
            Status("A pinned split stays at the top level.");
            return;
        }
        var name = AskText(pinned ? "Pin folder" : "Tab group", browser.Space.Groups.Find(group => group.Id == tab.GroupId)?.Name ?? "");
        if (name is not null) ApplyTabGroup(tab, name, pinned);
    }

    private void ShowMainMenu(FrameworkElement anchor)
    {
        var menu = Design.Menu([
            ("New tab", () => ExecuteCommand("newTab")),
            ("New private tab", () => ExecuteCommand("private")),
            ("New window", () => ExecuteCommand("window")),
            (browser.RecentlyClosed.FirstOrDefault() is { Count: > 1 } group &&
                (app.OneWindowClosedEntries(CurrentProfile).FirstOrDefault()?.At ?? DateTimeOffset.MinValue) < group.At
                ? "Reopen " + group.Title : "Reopen closed tab", () => ExecuteCommand("reopen")),
            ("Switch tab…", OpenSwitcher),
            ("Previous Visited Tab", () => ExecuteCommand("tabs.visitedBack")),
            ("Next Visited Tab", () => ExecuteCommand("tabs.visitedForward")),
            .. HistoryMenuCommands(),
            .. (Prefs.CloseAfterHours != 0 ? new (string, Action?)[] { ("Archived Tabs…", ShowArchive) } : []),
            ("Spaces and profiles", () => ShowSpaces(anchor)),
            ("", null),
            ("Site card", ShowSiteCard),
            ("Share…", ShareAddress(peek?.Tab ?? Active) != null ? () => ExecuteCommand("file.share") : null),
            .. (!PrivateWindow && !Transient && ActivePage is { Tab.Private: false, Source.Scheme: "https" }
                ? new (string, Action?)[] {
                    ("Fill saved login", FillSavedLoginForCurrentTab),
                    ("Manage saved login for this site…", ManageSavedLoginForCurrentTab) } : []),
            ("Find on page", OpenFind),
            .. ReloadMenuCommands(CanReloadPages(), CanReloadPages(fromOrigin: true)),
            ("Reading mode", () => ExecuteCommand("reader")),
            .. (Prefs.DarkenPages ? new (string, Action?)[] {
                (((peek ?? ActivePage)?.DuskShown == true ? "✓  " : "") + "Darken This Site",
                    (peek ?? ActivePage)?.CanDusk == true ? () => ExecuteCommand("view.dusk") : null),
                ((app.DuskPaused ? "✓  " : "") + "Pause Darkening", () => ExecuteCommand("view.duskPause"))
            } : []),
            ("Translate Page", TranslatePage),
            ("Float video", () => ExecuteCommand("pip")),
            ("Hide an element", () => ExecuteCommand("hide")),
            ("Show hidden elements", ShowHidden),
            .. (Prefs.SitesStyles ? new (string, Action?)[] { ("Edit Site Style…", () => EditSiteStyle()) } : []),
            .. (Prefs.CapturesPages ? new (string, Action?)[] { ("Capture…", CaptureScreenshot) } : []),
            ("Save as PDF…", SavePdf),
            ("", null),
            ("Split View", ToggleSplit),
            ("Add page to Split View", () => { if (Active is { } tab) SplitWithNewPage(tab); }),
            ("Little window", ToggleLittle),
            .. (OffersPinless ? new (string, Action?)[] { (browser.PinlessTitle, TogglePinless) } : []),
            ("Full screen", ToggleFullScreen),
            ("Tabs down the side / across the top", () => ExecuteCommand("layout")),
            (Prefs.Toolbar ? "Hide Toolbar" : "Show Toolbar", () => ExecuteCommand("view.toolbar")),
            (FoldCommands.foldTitle(!top, RestingFolded,
                !top && (Prefs.FoldToIcons || Prefs.NarrowStrip) && !Prefs.HideSidebarUntilHover, icons), Fold),
            ("", null),
            ("Bookmark this page", BookmarkPage),
            ("Bookmark all tabs…", BookmarkAllTabs),
            (Prefs.ShowBookmarksBar ? "Hide bookmarks bar" : "Show bookmarks bar", () => ExecuteCommand("bookmarks.bar")),
            ("Bookmarks", () => ShowLibrary(LibraryPage.Bookmarks)),
            ("History", () => ShowLibrary(LibraryPage.History)),
            ("Import History…", ImportHistory),
            ("Export History…", ExportHistory),
            ("Clear History…", ShowClearHistory),
            ("Downloads", ShowDownloads),
            ("Extensions", () => ExecuteCommand("extensions")),
            .. (app.HasAgent ? new (string, Action?)[] { ("Stop Agent", app.StopAgent) } : []),
            .. (CanStartLocalAutomation ? new (string, Action?)[] {
                ("Run local test plan…", ChooseLocalAutomationPlan) } : []),
            .. (IsLocalAutomationRunning ? new (string, Action?)[] {
                ("Stop local test plan", CancelLocalAutomation) } : []),
            ("Developer tools", () => ExecuteCommand("developer")),
            .. (CanUseDeveloperLite ? new (string, Action?)[] {
                ("Device Toolbar", ToggleDeviceToolbar), ("Lighthouse", ToggleLighthouse) } : []),
            .. (Prefs.EnableDeveloperTools ? new (string, Action?)[] {
                ("Web Inspector", ToggleWebInspector), ("Show web console", ShowWebConsole),
                ("Inspect element", InspectWebElement) } : []),
            .. (app.Updates.ShouldShowNotice ? new (string, Action?)[] {
                ("Search update…", () => ShowSettingsCategory("About")) } : []),
            ("Settings", OpenSettings),
            ("What's New…", OpenWhatsNew),
            ("Welcome…", ShowWelcome),
            ("Send Feedback", WriteFeedback),
            ("Exit Search", app.ExitSearch)
        ]);
        if (!PrivateWindow && !Transient && Active is not { Private: true })
        {
            var side = new MenuItem { Header = "Side Panel" };
            foreach (var (name, action) in WebPanelCommands())
            {
                if (action == null) { side.Items.Add(new Separator()); continue; }
                var item = new MenuItem { Header = name };
                item.Click += (_, _) => action();
                side.Items.Add(item);
            }
            if (side.Items.Count > 0) menu.Items.Insert(3, side);
        }
        Design.ShowMenu(anchor, menu);
    }

    private void ShowProfiles(FrameworkElement anchor)
    {
        if (PrivateWindow) return;
        var choices = new List<(string, Action?)>();
        foreach (var group in app.LinkSpaces().GroupBy(space => App.ProfileName(space.Profile)))
        {
            var profile = group.Key;
            var name = app.Library(profile).ProfileLabel ?? (profile == "Default" ? "Personal" : group.First().Name);
            var local = SpaceRows.FirstOrDefault(space => App.ProfileName(space.Profile) == profile);
            choices.Add(((profile == CurrentProfile ? "✓  " : "") + name, () =>
            {
                if (profile == CurrentProfile || app.TryJoinProfile(this, profile)) return;
                if (local != null) ChangeSpace(local);
                else app.ActivateProfile(profile);
            }));
        }
        choices.Add(("", null));
        choices.Add(("New profile…", () => CreateSpace(true)));
        choices.Add(("Download folder for this profile…", () => app.Fetches.SetDestination(this, false)));
        if (Prefs.ProfileDownloadFolders?.ContainsKey(CurrentProfile) == true)
            choices.Add(("Use the default download folder", () => app.Fetches.SetDestination(this, false, reset: true)));
        choices.Add(("Manage spaces and profiles", () => ShowSettingsCategory("Spaces & Pins")));
        Design.ShowMenu(anchor, Design.Menu(choices));
    }

    private void ShowSpaces(FrameworkElement anchor)
    {
        if (PrivateWindow) { ShowSettingsCategory("Spaces & Pins"); return; }
        var choices = app.OneWindowSpaces(this).Select<Workspace, (string, Action?)>(space =>
            (space.Name, () => ChangeSpace(space))).ToList();
        choices.Add(("", null));
        choices.Add(("New space…", () => CreateSpace(false)));
        choices.Add(("New space with separate sign-ins…", () => CreateSpace(false, separateSignIns: true)));
        choices.Add(("New space with separate profile…", () => CreateSpace(true)));
        choices.Add(("Rename this space…", RenameSpace));
        choices.Add(("Change space color…", ColorSpace));
        choices.Add(("Change space icon…", PickSpaceIcon));
        if (Prefs.UsesSpaces)
        {
            choices.Add(("Download folder for this space…", () => app.Fetches.SetDestination(this, true)));
            if (Prefs.SpaceDownloadFolders?.ContainsKey(browser.Space.Id) == true)
                choices.Add(("Use the profile download folder", () => app.Fetches.SetDestination(this, true, reset: true)));
        }
        choices.Add(("Send links to this space…", EditSpaceRoutes));
        choices.Add(("Import Search spaces…", ImportSearchSpaces));
        choices.Add(("Export spaces…", ExportSpaces));
        if (browser.Session.Spaces.Count > 1 || ProfileMergeId != null)
            choices.Add(("Delete this space…", DeleteSpace));
        Design.ShowMenu(anchor, Design.Menu(choices));
    }

    internal void CreateSpace(bool separateProfile, bool separateSignIns = false)
    {
        if (PrivateWindow) { app.RegularWindow(CurrentProfile).CreateSpace(separateProfile, separateSignIns); return; }
        if (AskText(separateProfile ? "New profile space" : separateSignIns ? "New space with separate sign-ins" : "New space", "") is not { Length: > 0 } name) return;
        Prefs.UsesSpaces = true;
        if (separateProfile) { app.OpenProfileSpace(this, name); return; }
        browser.NewSpace(name, separateProfile: false, separateSignIns: separateSignIns);
        CloseAllPeeks();
        Draw();
        app.Dirty();
    }

    internal void ChangeSpace(Workspace space, bool precise = false, Tab? taking = null)
    {
        if (app.TryJoinProfileSpace(this, space, precise)) return;
        var direction = Math.Sign(browser.Session.Spaces.IndexOf(space) - browser.Session.Spaces.IndexOf(browser.Space));
        DismissOverlay();
        CloseAllPeeks();
        ReleaseFind();
        browser.SwitchSpace(space);
        if (taking != null && space.Tabs.Contains(taking))
        {
            TakeLiveTwin(taking);
            browser.Select(taking);
        }
        Draw();
        SlideToSpace(direction, precise);
        if (libraryPanel == LibraryPage.Downloads) { CloseDownloadSidePanel(); ShowDownloadsSidePanel(toggle: false); }
        else if (libraryPanel is { } panel) ShowLibrary(panel);
        app.Dirty();
    }

    private void RenameSpace()
    {
        if (AskText("Rename space", browser.Space.Name) is not { Length: > 0 } name) return;
        browser.Space.Name = name;
        DrawChrome();
        app.Dirty();
    }

    private void DeleteSpace()
    {
        if (browser.Session.Spaces.Count < 2 && ProfileMergeId == null) return;
        var space = browser.Space;
        if (MessageBox.Show(this, $"Close the tabs in {space.Name} and delete the space?", "Delete space",
                MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes) return;
        if (browser.Session.Spaces.Count < 2) { app.DeleteOneWindowProfile(this); return; }
        if (!space.Tabs.All(CanCloseDocument)) return;
        var next = browser.Session.Spaces.First(row => row != space);
        browser.HandOffSharedPinsBeforeRemoving(space);
        foreach (var tab in space.Tabs)
        {
            RemoveDocument(tab);
            if (web.Remove(tab.Id, out var engine)) engine.Dispose();
            privateSites.Remove(tab.Id);
            tab.Popups.Close();
        }
        ChangeSpace(next);
        browser.Session.Spaces.Remove(space);
        app.Fetches.ForgetFolder(space.Id);
        app.SpacesChanged();
        if (space.SeparateSignIns)
        {
            app.Library(space.Profile).ForgetSpaceHistory(space.Id);
            app.SaveHistoryRemoval(space.Profile);
        }
    }

    private async void SavePdf()
    {
        var target = peek ?? ActivePage;
        if ((target?.Core ?? CurrentMarkdown?.PreviewCore) is not { } core) return;
        var profile = target?.Profile ?? CurrentProfile;
        var isPrivate = target?.Tab.Private ?? Active?.Private == true;
        var address = target?.Source?.AbsoluteUri;
        var dialog = new SaveFileDialog { FileName = "Search.pdf", Filter = "PDF document|*.pdf", DefaultExt = ".pdf" };
        if (dialog.ShowDialog(this) != true) return;
        try
        {
            if (await core.PrintToPdfAsync(dialog.FileName)) app.Fetches.Saved(this, profile, isPrivate, dialog.FileName, address);
            else Status("The page couldn't be saved as PDF.");
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or COMException) { Status(error.Message); }
    }
}

internal sealed partial class TabPage
{
    internal async Task ReloadForNavigation(bool fromOrigin)
    {
        if (Core is not { } core) await StartAsync();
        else if (!Tab.Suspended || TryWake(core)) await ReloadWithDeveloperMode(fromOrigin);
    }
}
