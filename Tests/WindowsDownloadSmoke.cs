using System.Text;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Threading;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static readonly byte[] SlowDownload = Enumerable.Range(0, 3 * 1024 * 1024).Select(index => (byte)(index % 251)).ToArray();

    private static async Task ExerciseDownloads(BrowserWindow window, TabPage page, App app, string origin, CancellationToken token)
    {
        app.Prefs.AlwaysShowDownloads = true;
        app.PreferencesChanged();
        await Idle(window, token);
        Check(VisualChildren(window).OfType<Button>().Any(item => item.IsVisible &&
            AutomationProperties.GetName(item) == "Downloads (Ctrl+Shift+J)"), "The always-show setting keeps Downloads visible when idle.");
        var savedSpaces = app.Prefs.UsesSpaces;
        app.Prefs.UsesSpaces = true;
        var scoped = Directory.CreateDirectory(Path.Combine(app.DataPath, "scoped-downloads")).FullName;
        var profile = Directory.CreateDirectory(Path.Combine(app.DataPath, "profile-downloads")).FullName;
        app.Fetches.FolderForTest = chooser => chooser.InitialDirectory == app.Prefs.DownloadFolder ? profile : scoped;
        Check(app.Fetches.SetDestination(window, false) && app.Fetches.FolderFor(window) == profile,
            "The profile chooses its own destination starting at Settings.");
        Check(app.Fetches.SetDestination(window, true) && app.Fetches.FolderFor(window) == scoped,
            "The space chooses its own destination starting at the profile.");
        app.Fetches.FolderForTest = null;
        Check(!app.Fetches.SetDestination(window, true) && app.Fetches.FolderFor(window) == scoped,
            "Cancelling a folder choice preserves the existing space destination.");
        StartDownload(page, origin, "/fixture-download");
        var first = await Poll(() => window.Library.Downloads.FirstOrDefault(item => item.Url == origin + "/fixture-download"),
            token, "The original fixture was not recorded.");
        Check(Path.GetDirectoryName(first.Path) == scoped, "WebView2 saves in the originating space's folder.");
        Check(await File.ReadAllTextAsync(first.Path, token) == "Search download fixture", "A completed WebView2 transfer is saved and listed.");
        var prompt = new TaskCompletionSource<bool>();
        app.Fetches.ConfirmRepeatForTest = record =>
        {
            prompt.TrySetResult(record.Path == first.Path);
            return DownloadRepeat.Cancel;
        };
        StartDownload(page, origin, "/fixture-download");
        Check(await prompt.Task.WaitAsync(token), "The repeat download found the existing file.");
        Check(window.Library.Downloads.Count == 1, "Declining the repeat left the original file alone.");
        var revealed = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
        app.Fetches.ConfirmRepeatForTest = _ => DownloadRepeat.Reveal;
        app.Fetches.RevealForTest = path => revealed.TrySetResult(path);
        StartDownload(page, origin, "/fixture-download");
        Check(await revealed.Task.WaitAsync(token) == first.Path && window.Library.Downloads.Count == 1,
            "Show in File Explorer reveals the first copy without starting another transfer.");
        app.Fetches.RevealForTest = null;
        app.Fetches.ConfirmRepeatForTest = _ => DownloadRepeat.Again;
        StartDownload(page, origin, "/fixture-download");
        var second = await Poll(() => window.Library.Downloads.FirstOrDefault(item => item.Url == first.Url && item.Path != first.Path),
            token, "The approved repeat was not saved.");
        Check(Path.GetFileName(second.Path) == "fixture (1).txt", "Approving the repeat saves a separate copy.");
        Check(File.Exists(first.Path), "A repeat never overwrites the original.");
        app.Fetches.ConfirmRepeatForTest = null;

        Check(app.Fetches.SetDestination(window, true, reset: true) && app.Fetches.FolderFor(window) == profile,
            "Resetting a space restores its profile's location.");
        app.Prefs.UsesSpaces = savedSpaces;

        var chosenFolder = Directory.CreateDirectory(Path.Combine(app.DataPath, "remembered")).FullName;
        app.Prefs.AskToSaveDownloads = true;
        app.Prefs.RememberDownloadFolder = true;
        var choices = new List<string>();
        app.Fetches.ChooseForTest = dialog =>
        {
            choices.Add(dialog.InitialDirectory);
            return Path.Combine(chosenFolder, dialog.FileName);
        };
        StartDownload(page, origin, "/saved-one");
        await Poll(() => window.Library.Downloads.FirstOrDefault(item => item.Path == Path.Combine(chosenFolder, "saved-one.txt")),
            token, "The save dialog destination was not honored.");
        StartDownload(page, origin, "/saved-two");
        await Poll(() => window.Library.Downloads.FirstOrDefault(item => item.Path == Path.Combine(chosenFolder, "saved-two.txt")),
            token, "The second save dialog destination was not honored.");
        Check(choices.SequenceEqual([profile, chosenFolder]), "A space's second save dialog remembers its last directory.");
        Check(app.Fetches.SetDestination(window, false, reset: true) && app.Fetches.FolderFor(window) == app.Prefs.DownloadFolder,
            "Resetting a profile restores the global destination.");
        app.Prefs.AskToSaveDownloads = false;
        app.Fetches.ChooseForTest = null;

        app.Prefs.ShowDownloadSpeed = true;
        app.Prefs.DownloadIcons = true;
        StartDownload(page, origin, "/slow-download");
        var transfer = await Poll(() => app.Fetches.Listed(window.CurrentProfile).FirstOrDefault(item =>
            item.Record.Name == "slow.bin" && item.Operation.BytesReceived >= 64 * 1024), token,
            "The streamed transfer did not reach its first 64 KiB.");
        var destination = transfer.Record.Path;
        app.Prefs.DownloadsOpening = DownloadsOpening.Tab;
        StartDownload(page, origin, "/slow-download");
        await Poll(() => window.Active is { Url: Address.Downloads } active ? active : null, token,
            "Trying to repeat the transfer already underway did not show Downloads.");
        Check(app.Fetches.Listed(window.CurrentProfile).Count(item => item.Record.Name.StartsWith("slow")) == 1,
            "A duplicate in flight keeps the existing transfer.");
        Check(transfer.Spotlit, "An in-progress duplicate highlights its existing row.");
        await Idle(window, token);
        Check(window.Active?.Url == Address.Downloads, "Downloads can open in its own tab.");
        Check(VisualChildren(window).OfType<TextBlock>().Any(label => label.Text == "Clearing the list leaves the files where they are"),
            "The Downloads tab explains what clearing the list does.");
        Check(window.Capture().Spaces.SelectMany(space => space.Tabs).All(tab => tab.Url != Address.Downloads),
            "The Downloads tab is omitted from session restoration.");
        await Poll(() => VisualChildren(window).OfType<TextBlock>().FirstOrDefault(text => text.Text.Contains("/s")),
            token, "The active row did not display its live transfer speed.");
        var pause = VisualChildren(window).OfType<Button>().Single(button => button.IsVisible && AutomationProperties.GetName(button) == "Pause");
        Check(pause.Content is TextBlock glyph && glyph.FontFamily == Design.Symbols,
            "The icon setting uses a glyph and keeps the Pause automation name.");
        Invoke(window, "Pause");
        await Poll(() => transfer.IsPaused ? transfer : null, token, "Pausing did not leave the live download paused.");
        Check(transfer.CanResume, "The paused transfer is resumable.");
        app.ClearHistory(window.CurrentProfile);
        Check(transfer.Record.Url == "" && window.Library.Downloads.All(item => item.Url == ""),
            "Clearing history removes addresses from saved and paused transfers.");
        await Idle(window, token);
        Invoke(window, "Resume");
        var finished = await Poll(() => window.Library.Downloads.FirstOrDefault(item => item.Path == destination),
            token, "The paused transfer did not resume and finish in the same file.");
        Check(finished.Url == "" && (await File.ReadAllBytesAsync(destination, token)).SequenceEqual(SlowDownload),
            "Resuming saves the complete payload and preserves the history deletion.");

        window.Select(page.Tab);
        app.Prefs.DownloadsOpening = DownloadsOpening.SidePanel;
        window.ShowDownloads();
        await Idle(window, token);
        Check(window.Active == page.Tab && VisualChildren(window).OfType<DownloadsPanel>().Any(panel => panel.IsVisible),
            "The side-panel mode keeps the current tab and shows Downloads alongside it.");
        Check(window.RunShortcut(Key.J, ModifierKeys.Control | ModifierKeys.Shift), "The Downloads shortcut is assigned.");
        await Idle(window, token);
        Check(VisualChildren(window).OfType<DownloadsPanel>().Any(panel => panel.IsVisible), "Show Downloads keeps the side panel open.");
        Invoke(window, "Downloads (Ctrl+Shift+J)");
        await Idle(window, token);
        Check(!VisualChildren(window).OfType<DownloadsPanel>().Any(panel => panel.IsVisible), "The toolbar button closes the open side panel.");
        app.Prefs.DownloadsOpening = DownloadsOpening.Floating;
        window.ShowDownloads();
        await Idle(window, token);
        Check(window.Active == page.Tab && window.HasFloatingDownloads, "Floating Downloads opens above the selected tab.");
        window.ShowDownloads();
        await Idle(window, token);
        Check(window.HasFloatingDownloads, "Show Downloads keeps the floating list open.");
        Check(window.RunShortcut(Key.Escape, ModifierKeys.None), "Escape handles the floating list.");
        Check(!window.HasFloatingDownloads, "Escape closes the floating list.");
        app.Prefs.DownloadsOpening = DownloadsOpening.Tab;

        app.Prefs.Shortcuts["toggleDownloadsPanel"] = "Ctrl+Alt+J";
        Check(window.RunShortcut(Key.J, ModifierKeys.Control | ModifierKeys.Alt), "A custom key can toggle the downloads side panel.");
        await Idle(window, token);
        Check(window.Active == page.Tab && VisualChildren(window).OfType<DownloadsPanel>().Any(panel => panel.IsVisible),
            "The side panel shortcut opens Downloads even when the default is a tab.");
        window.RunShortcut(Key.J, ModifierKeys.Control | ModifierKeys.Alt);
        await Idle(window, token);
        Check(!VisualChildren(window).OfType<DownloadsPanel>().Any(panel => panel.IsVisible), "The custom shortcut closes the side panel.");
        app.Prefs.Shortcuts.Remove("toggleDownloadsPanel");

        var screenshotFolder = Directory.CreateDirectory(Path.Combine(app.DataPath, "screenshots")).FullName;
        var existing = Path.Combine(screenshotFolder, "existing.png");
        await File.WriteAllBytesAsync(existing, [1], token);
        app.Prefs.ScreenshotsInDownloads = true;
        app.PreferencesChanged();
        var temp = Path.Combine(screenshotFolder, "incoming.tmp");
        await File.WriteAllBytesAsync(temp, [1, 2, 3], token);
        var shot = Path.Combine(screenshotFolder, "Screenshot 1.png");
        File.Move(temp, shot);
        var captured = await Poll(() => window.Library.Downloads.FirstOrDefault(item => item.Path == shot), token,
            "The screenshot did not appear in Downloads.");
        Check(captured.IsScreenshot && captured.Url == "" && window.Library.Downloads[0] == captured,
            "A new local screenshot goes first in the profile's list and has no web address.");
        Check(window.Library.Downloads.All(item => item.Path != existing), "The screenshot watcher ignores images already in the folder.");
        app.Prefs.ScreenshotsInDownloads = false;
        app.PreferencesChanged();
        await ExerciseDownloadLifecycle(app, token);
        await ExerciseDownloadFlight(app, origin, token);
    }

    private static async Task ExerciseDownloadFlight(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback &&
            Path.GetFullPath(app.Prefs.DownloadFolder).StartsWith(Path.TrimEndingDirectorySeparator(app.DataPath) +
                Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase), "Flights require the loopback test storage.");
        var prefs = app.Prefs;
        var saved = (prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.HideSidebarUntilHover,
            prefs.AnimatesDownloads, prefs.InstantMotion);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Hidden;
        prefs.SidebarOnRight = true;
        prefs.HideSidebarUntilHover = false;
        prefs.AnimatesDownloads = true;
        prefs.InstantMotion = false;
        var tab = new Tab { Url = origin + "/flight" };
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N"), Tabs = [tab], ActiveId = tab.Id };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        try
        {
            var page = window.GetPage(tab);
            await WaitFor(page, "/flight", token);
            window.RememberDownloadPress(new Point(310, 202));
            StartDownload(page, origin, "/fixture-download");
            await Poll(() => window.Library.Downloads.FirstOrDefault(), token, "A quick download did not finish.");
            if (SystemParameters.ClientAreaAnimation)
            {
                Check(window.DownloadsEdge && window.DownloadChecking,
                    "A quick transfer shows a check at the folded column's edge.");
                await Poll(() => !window.HasDownloadFlight ? window : null, token, "The file didn't land.");
                var button = VisualChildren(window).OfType<Button>().Single(item => item.IsVisible &&
                    AutomationProperties.GetName(item) == "Downloads (Ctrl+Shift+J)");
                var area = (FrameworkElement)window.Content;
                var middle = button.TranslatePoint(new Point(button.ActualWidth / 2, button.ActualHeight / 2), area);
                Check(!button.IsHitTestVisible && !button.Focusable && Math.Abs(button.ActualWidth - 24) <= 1 &&
                    Math.Abs(area.ActualWidth - middle.X - 24) <= 1 && Math.Abs(area.ActualHeight - middle.Y - 24) <= 1,
                    "The landing tab sits beside the hidden right sidebar without blocking the page.");
                window.BeginDownloadMotion(true, "again.txt");
                Check(!window.HasDownloadFlight, "A scripted second transfer cannot reuse the same click.");
                await Poll(() => !window.DownloadChecking && !window.DownloadsEdge ? window : null, token,
                    "The completion mark and temporary landing spot should go away.");
            }
            else Check(!window.HasDownloadFlight && !window.DownloadChecking && !window.DownloadsEdge,
                "The Windows motion setting disables the flight and completion mark.");

            prefs.InstantMotion = true;
            window.RememberDownloadPress(new Point(80, 110));
            StartDownload(page, origin, "/saved-one");
            await Poll(() => window.Library.Downloads.FirstOrDefault(file => file.Url == origin + "/saved-one"),
                token, "An instant-mode download didn't complete.");
            Check(!window.HasDownloadFlight && !window.DownloadChecking && !window.DownloadsEdge,
                "Reduce animations also keeps the button still on a fresh click.");
        }
        finally
        {
            (prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.HideSidebarUntilHover,
                prefs.AnimatesDownloads, prefs.InstantMotion) = saved;
            app.Fetches.ForgetFolder(space.Id);
            window.CloseRequested();
            app.ClearHistory(space.Profile);
        }
    }

    private static async Task CheckPrivateDownload(BrowserWindow window, TabPage page, App app, string origin, CancellationToken token)
    {
        var count = window.Library.Downloads.Count;
        var seenFolder = "";
        var expected = Path.Combine(app.Prefs.DownloadFolder, "private-download.txt");
        app.Prefs.AskToSaveDownloads = true;
        app.Fetches.ChooseForTest = dialog =>
        {
            seenFolder = dialog.InitialDirectory;
            return expected;
        };
        try
        {
            StartDownload(page, origin, "/private-download");
            // WebView2 creates the destination before it releases the final write handle.
            var contents = await Poll(() =>
            {
                if (!File.Exists(expected) || app.Fetches.Running(window.CurrentProfile).Any(item => item.Private)) return null;
                try { return File.ReadAllText(expected); }
                catch (IOException error) when ((error.HResult & 0xffff) == 32) { return null; }
            }, token, "The private file was not saved or remained locked.");
            Check(contents == "Search download fixture", "The private download writes its chosen file.");
            Check(seenFolder == app.Prefs.DownloadFolder, "Private save dialogs ignore regular remembered folders.");
            Check(window.Library.Downloads.Count == count && !app.Fetches.Listed(window.CurrentProfile).Any(item => item.Private),
                "A private transfer is absent from both active rows and completed history.");
        }
        finally
        {
            app.Prefs.AskToSaveDownloads = false;
            app.Fetches.ChooseForTest = null;
        }
    }

    private static void StartDownload(TabPage page, string origin, string route) =>
        page.Navigate(new Uri(origin + route));

    private static async Task<T> Poll<T>(Func<T?> ready, CancellationToken token, string failure) where T : class
    {
        try
        {
            while (true)
            {
                if (ready() is { } result) return result;
                await Task.Delay(50, token);
            }
        }
        catch (OperationCanceledException error) { throw new InvalidOperationException(failure, error); }
    }

    private static Task Idle(BrowserWindow window, CancellationToken token) =>
        window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle, token).Task;

    private static void Invoke(BrowserWindow window, string name)
    {
        var shown = VisualChildren(window).OfType<Button>().Where(button => button.IsVisible).ToArray();
        var target = shown.SingleOrDefault(button => AutomationProperties.GetName(button) == name)
            ?? throw new InvalidOperationException($"Missing visible button '{name}'. Available buttons " +
                string.Join(", ", shown.Select(button => AutomationProperties.GetName(button)).Take(65)));
        var peer = new ButtonAutomationPeer(target);
        ((IInvokeProvider)peer.GetPattern(PatternInterface.Invoke)).Invoke();
    }

    private static async Task ServeSlowDownload(Stream stream, int offset, CancellationToken token)
    {
        var status = offset > 0 ? "206 Partial Content" : "200 OK";
        var length = SlowDownload.Length - offset;
        var range = offset > 0 ? $"Content-Range: bytes {offset}-{SlowDownload.Length - 1}/{SlowDownload.Length}\r\n" : "";
        var head = Encoding.ASCII.GetBytes($"HTTP/1.1 {status}\r\nContent-Type: application/octet-stream\r\n" +
            $"Content-Disposition: attachment; filename=slow.bin\r\nAccept-Ranges: bytes\r\nETag: \"fixture\"\r\n{range}" +
            $"Content-Length: {length}\r\nConnection: close\r\n\r\n");
        await stream.WriteAsync(head, token).ConfigureAwait(false);
        while (offset < SlowDownload.Length)
        {
            var count = Math.Min(64 * 1024, SlowDownload.Length - offset);
            await stream.WriteAsync(SlowDownload.AsMemory(offset, count), token).ConfigureAwait(false);
            offset += count;
            await Task.Delay(60, token).ConfigureAwait(false);
        }
    }
}
