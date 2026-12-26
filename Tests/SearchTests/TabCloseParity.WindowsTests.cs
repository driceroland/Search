namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseTabCloseParity(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var saved = (prefs.NewTabAfterLast, prefs.CloseToPreviousTab, prefs.KeepWindowOpen, prefs.CloseWindowWithPage,
            prefs.UndoReopensTab, prefs.FloatingNewTab, prefs.TabKeyPins, prefs.CloseGroupedTabs, prefs.SleepTabs,
            prefs.NewTabPosition, prefs.PinFolders, prefs.ListPins);
        prefs.NewTabAfterLast = prefs.SleepTabs = true;
        prefs.CloseToPreviousTab = prefs.KeepWindowOpen = prefs.CloseWindowWithPage = prefs.FloatingNewTab = false;
        prefs.NewTabPosition = NewTabPlacement.End;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var pin = new Tab { Url = origin + "/parity-pin", Name = "Retained pin" };
        pin.SetPin(true);
        var initial = new Tab { Url = origin + "/parity-initial" };
        var space = new Workspace { Profile = profile, Tabs = [pin, initial], ActiveId = initial.Id };
        var window = app.OpenWindow(new WindowSession { Spaces = [space], SpaceId = space.Id });
        async Task Command(Key key, ModifierKeys modifiers = ModifierKeys.Control)
        {
            Check(window.RunShortcut(key, modifiers), "The tab shortcut is available: " + key);
            await Idle(window, token);
        }
        try
        {
            await WaitFor(window.GetPage(initial), "/parity-initial", token);
            await Command(Key.W);
            Check(!window.IsClosed && window.Active is { Url: Address.Blank } && space.Tabs.Contains(pin) &&
                !window.HasLivePage(pin), "Closing the last loose page leaves a New Tab and preserves a sleeping pin.");
            prefs.KeepWindowOpen = true;
            var blank = window.Active!;
            blank.Draft = "unused draft";
            await Command(Key.W);
            Check(window.Active == blank && blank.Draft.Length == 0, "Keep window clears and focuses the same blank tab.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            window.Select(pin);
            var pinPage = window.GetPage(pin);
            await WaitFor(pinPage, "/parity-pin", token);
            window.Select(blank);
            await Command(Key.W);
            Check(window.Active == pin && !space.Tabs.Contains(blank), "Closing a blank beside an open pin returns to the pin.");
            prefs.NewTabAfterLast = false;
            window.OpenTab(origin + "/parity-last");
            await Command(Key.W);
            Check(window.Active == pin, "The saved opt-out returns to a pin when the last page closes.");

            var opener = window.OpenTab(origin + "/parity-opener");
            var source = window.GetPage(opener);
            await WaitFor(source, "/parity-opener", token);
            var neighbour = window.OpenTab(origin + "/parity-neighbour");
            window.Select(opener);
            var child = window.OpenPageLink(opener, new(origin + "/parity-child"), foreground: true, controlClick: false);
            var childPage = window.GetPage(child);
            await WaitFor(childPage, "/parity-child", token);
            Check(await window.PutToSleep(opener, manual: true) == "the page on screen came from it",
                "A displayed child keeps its actual opener awake.");
            window.Select(neighbour);
            window.Select(child);
            Check(child.OpenedFrom == null && await window.PutToSleep(opener, manual: true) ==
                "the page on screen came from it", "Leaving the link run preserves the opener's sleep protection.");
            await Command(Key.W);
            Check(window.Active == neighbour && !space.Tabs.Contains(child), "A tab no longer directly opened from its opener closes to its neighbour.");
            await Idle(window, token);

            var prior = window.GetPage(neighbour);
            await WaitFor(prior, "/parity-neighbour", token);
            window.Activate();
            prior.FocusPage();
            async Task PageUndo()
            {
                foreach (var type in new[] { "rawKeyDown", "keyUp" })
                    await prior.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchKeyEvent", $$"""
                        {"type":"{{type}}","modifiers":2,"key":"z","code":"KeyZ","windowsVirtualKeyCode":90}
                        """).WaitAsync(token);
            }
            prefs.UndoReopensTab = false;
            await PageUndo();
            await Idle(window, token);
            Check(!space.Tabs.Contains(child), "With the legacy opt-out, a real WebView2 Ctrl+Z leaves the tab closed.");
            await Command(Key.T, ModifierKeys.Control | ModifierKeys.Shift);
            Check(window.Active == child, "Ctrl+Shift+T reopens the same tab independently of the undo setting.");
            prefs.UndoReopensTab = true;
            await Command(Key.W);
            Check(window.Active == neighbour, "The neighbour remains the page eligible to receive undo.");
            prior.FocusPage();
            await prior.Execute("""
                globalThis.keepOwnUndo = e => { if (e.ctrlKey && e.key === 'z') e.preventDefault(); };
                addEventListener('keydown', keepOwnUndo);
                """);
            await PageUndo();
            await Idle(window, token);
            Check(!space.Tabs.Contains(child), "A page which consumes Ctrl+Z keeps its own undo.");
            await prior.Execute("removeEventListener('keydown', keepOwnUndo)");
            await Command(Key.T, ModifierKeys.Control | ModifierKeys.Shift);
            await Command(Key.W);
            prior.FocusPage();
            await PageUndo();
            await Poll(() => space.Tabs.Contains(child) ? child : null, token,
                "An unused WebView2 Ctrl+Z should reopen the last close.");
            Check(window.Active == child, "The undone page returns to the foreground.");

            prefs.TabKeyPins = TabKeyPins.Squares;
            var shared = new SpacesExport.Pin("Shared square", origin + "/parity-shared");
            window.Library.SharedPins.Add(shared);
            window.Select(pin);
            await Command(Key.OemOpenBrackets, ModifierKeys.Control | ModifierKeys.Shift);
            Check(window.Active?.SharedPinUrl == shared.Url, "Position Previous wakes a previously unloaded shared square.");
            prefs.TabKeyPins = TabKeyPins.None;
            await Command(Key.OemCloseBrackets, ModifierKeys.Control | ModifierKeys.Shift);
            Check(window.Active == opener, "Position Next passes over both kinds of pin.");

            prefs.CloseToPreviousTab = true;
            window.Select(neighbour);
            window.Select(child);
            await Command(Key.W);
            Check(window.Active == neighbour && !space.Tabs.Contains(child), "There is a close before the group move.");
            using var moveTimeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            moveTimeout.CancelAfter(TimeSpan.FromSeconds(15));
            var before = space.Tabs.ToArray();
            Check(window.ApplyTabGroup(opener, "Work"), "The tab command creates a group.");
            prior.FocusPage();
            await Idle(window, token);
            await PageUndo();
            await Poll(() => opener.GroupId == null ? opener : null, moveTimeout.Token, "The WebView2 Ctrl+Z should undo the group move.");
            Check(space.Groups.Count == 0 && space.Tabs.SequenceEqual(before) && !space.Tabs.Contains(child),
                "Group undo restores the row and consumes the only undo without reopening the earlier close.");
            await PageUndo();
            await Idle(window, token);
            Check(!space.Tabs.Contains(child), "A second Ctrl+Z leaves the earlier close in history.");

            Check(window.ApplyTabGroup(pin, "Work", pinned: true), "The tab command files the pin in a new folder.");
            prior.FocusPage();
            await Idle(window, token);
            await PageUndo();
            await Poll(() => pin.GroupId == null ? pin : null, moveTimeout.Token, "The WebView2 Ctrl+Z should undo the folder move.");
            Check(pin.Pinned && !pin.PinnedAsRow && space.Groups.Count == 0 && space.Tabs.SequenceEqual(before),
                "Undo removes the new folder and restores the pin shape and tab order.");
            await Command(Key.T, ModifierKeys.Control | ModifierKeys.Shift);
            Check(window.Active == child, "The earlier tab remains available through Ctrl+Shift+T.");

            prefs.KeepWindowOpen = false;
            await Command(Key.W, ModifierKeys.Control | ModifierKeys.Shift);
            Check(window.IsClosed, "The explicit close-window shortcut closes the window.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(profile);
            (prefs.NewTabAfterLast, prefs.CloseToPreviousTab, prefs.KeepWindowOpen, prefs.CloseWindowWithPage,
                prefs.UndoReopensTab, prefs.FloatingNewTab, prefs.TabKeyPins, prefs.CloseGroupedTabs, prefs.SleepTabs,
                prefs.NewTabPosition, prefs.PinFolders, prefs.ListPins) = saved;
        }
    }
}
