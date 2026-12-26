using System.Text.Json;
using System.Windows.Automation;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class App
{
    internal void ClearHistorySince(string profile, DateTimeOffset cutoff)
    {
        if (cutoff > DateTimeOffset.UtcNow) return;
        profile = ProfileName(profile);
        var library = Library(profile);
        library.ForgetHistorySince(cutoff);
        ForgetClosedPages(profile, cutoff);
        Loot.ForgetAddresses(library.Downloads, cutoff);
        foreach (var item in Fetches.Listed(profile))
            if (item.Record.At >= cutoff) item.Record = item.Record with { Url = "" };
        Fetches.Refresh(profile);
        SaveHistoryRemoval(profile);
    }

    internal void SaveHistoryRemoval(string profile)
    {
        // A recovery copy made just before deletion must not bring the forgotten pages back.
        purgeLibraryBackups.Add(ProfileName(profile));
        Save();
    }
}

internal sealed partial class BrowserWindow
{
    internal async void ImportHistory()
    {
        if (PrivateWindow) { app.RegularWindow(CurrentProfile).ImportHistory(); return; }
        var library = Library;
        var dialog = new OpenFileDialog { Title = "Import History", Filter = Search.Core.ImportHistory.FileFilter, Multiselect = true };
        if (dialog.ShowDialog(this) != true) return;
        try
        {
            var paths = dialog.FileNames;
            var visits = await Task.Run(() => Search.Core.ImportHistory.ReadMany(paths));
            if (closed || Library != library) return;
            var count = library.ImportHistory(visits);
            app.Dirty();
            if (libraryPanel == LibraryPage.History) ShowLibrary(LibraryPage.History);
            Status(count == 1 ? "1 page imported." : $"{count:N0} pages imported.");
        }
        catch (Exception error) when (error is JsonException or IOException or UnauthorizedAccessException or InvalidDataException
            or ArgumentException or FormatException or NotSupportedException)
        {
            if (!closed) Status("Couldn't import history. " + error.Message);
        }
    }

    internal async void ExportHistory()
    {
        if (PrivateWindow) { app.RegularWindow(CurrentProfile).ExportHistory(); return; }
        var library = Library;
        var several = SpaceRows.Concat(app.OtherSpaces(this)).Any(space => App.ProfileName(space.Profile) != CurrentProfile);
        var name = library.ProfileLabel ?? (CurrentProfile == "Default" ? "Personal" : browser.Space.Name);
        var dialog = new SaveFileDialog
        {
            Filter = "Search history|*.json", Title = "Export History", DefaultExt = ".json",
            InitialDirectory = app.Fetches.DefaultFolder, FileName = HistoryExport.FileName(name, several)
        };
        if (dialog.ShowDialog(this) != true) return;
        var visits = library.History.ToArray();
        var path = dialog.FileName;
        try
        {
            var count = await Task.Run(() => HistoryExport.Write(path, visits));
            if (!closed) Status(count == 1 ? "1 page exported." : $"{count:N0} pages exported.");
        }
        catch (Exception error) when (error is JsonException or IOException or UnauthorizedAccessException or InvalidDataException
            or ArgumentException or FormatException or NotSupportedException)
        {
            if (!closed) Status("Couldn't save history. " + error.Message);
        }
    }

    internal void ShowClearHistory()
    {
        if (PrivateWindow) { app.RegularWindow(CurrentProfile).ShowClearHistory(); return; }
        var profile = CurrentProfile;
        var library = Library;
        DismissOverlay();
        var content = new StackPanel { Margin = new Thickness(10) };
        content.Children.Add(Design.Text("Clear History", "Ink", 16));
        var explanation = Design.Text("Remove visits, recently closed pages and download addresses from this profile. Downloaded files are kept.", "Muted", 12);
        explanation.TextWrapping = TextWrapping.Wrap;
        explanation.Margin = new Thickness(0, 7, 0, 10);
        content.Children.Add(explanation);
        var span = new ComboBox
        {
            ItemsSource = Enum.GetValues<HistorySpan>().Select(History.Title).ToArray(),
            SelectedIndex = (int)HistorySpan.LastHour, MinHeight = 28, VerticalContentAlignment = VerticalAlignment.Center
        };
        AutomationProperties.SetName(span, "Clear history time range");
        content.Children.Add(span);
        var custom = new DockPanel { Margin = new Thickness(0, 7, 0, 0) };
        var start = DateTime.Now.AddHours(-1);
        var date = new DatePicker { SelectedDate = start.Date, DisplayDateEnd = DateTime.Today };
        var time = Design.Entry("Clear history start time", start.ToShortTimeString());
        time.Width = 105;
        time.Margin = new Thickness(6, 0, 0, 0);
        AutomationProperties.SetName(date, "Clear history start date");
        DockPanel.SetDock(time, Dock.Right);
        custom.Children.Add(time);
        custom.Children.Add(date);
        content.Children.Add(custom);
        var detail = Design.Text("", "Muted", 12);
        detail.TextWrapping = TextWrapping.Wrap;
        detail.Margin = new Thickness(0, 8, 0, 8);
        content.Children.Add(detail);
        var actions = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        actions.Children.Add(Design.Button("Cancel", "Cancel clearing history", DismissOverlay));
        var clear = Design.Button("Clear", "Confirm clear history", Confirm, "Tile");
        actions.Children.Add(clear);
        content.Children.Add(actions);
        span.SelectionChanged += (_, _) => Update();
        date.SelectedDateChanged += (_, _) => Update();
        time.TextChanged += (_, _) => Update();
        Update();
        ShowCard(content, width: 376, dim: true);
        _ = Dispatcher.BeginInvoke(() => { if (span.IsLoaded) span.Focus(); });

        bool Choice(out DateTimeOffset? cutoff)
        {
            var choice = (HistorySpan)span.SelectedIndex;
            var now = DateTimeOffset.Now;
            if (choice == HistorySpan.Custom)
            {
                cutoff = null;
                if (!History.TryCustom(date.SelectedDate, time.Text, now, out var from)) return false;
                cutoff = from;
                return true;
            }
            cutoff = History.Cutoff(choice, now);
            return true;
        }

        void Update()
        {
            custom.Visibility = span.SelectedIndex == (int)HistorySpan.Custom ? Visibility.Visible : Visibility.Collapsed;
            clear.IsEnabled = Choice(out var cutoff);
            if (!clear.IsEnabled) { detail.Text = "Choose a valid date and time in the past."; return; }
            var count = History.Everything(library.History).Count(item => cutoff == null || item.At >= cutoff.Value);
            detail.Text = count == 1 ? "1 history entry" : $"{count:N0} history entries";
            if (cutoff == null) detail.Text += ". Learned site searches will also be removed.";
        }

        void Confirm()
        {
            if (profile != CurrentProfile || library != Library || !Choice(out var cutoff)) { DismissOverlay(); return; }
            DismissOverlay();
            if (cutoff != null) app.ClearHistorySince(profile, cutoff.Value);
            else app.ClearHistory(profile);
            if (libraryPanel == LibraryPage.History) ShowLibrary(LibraryPage.History);
            Status("History cleared.");
        }
    }

    internal void FollowHistory(Visit item, ModifierKeys modifiers)
    {
        if (History.Kept(item.Url) is not { } link) return;
        var other = modifiers.HasFlag(ModifierKeys.Control);
        var foreground = !other || modifiers.HasFlag(ModifierKeys.Shift);
        if (foreground)
        {
            libraryPanel = null;
            accessory.Children.Clear();
            accessory.Width = 0;
        }
        if (other) OpenTab(link.AbsoluteUri, Active?.Private == true, foreground: foreground);
        else Navigate(link.AbsoluteUri);
    }

    private void ShowHistoryPanel(DockPanel panel)
    {
        var library = Library;
        var profile = CurrentProfile;
        var selection = new HistoryPick();
        var filter = Design.Entry("Search history");
        filter.Margin = new Thickness(9, 4, 9, 4);
        DockPanel.SetDock(filter, Dock.Top);
        panel.Children.Add(filter);
        var recent = new StackPanel();
        DockPanel.SetDock(recent, Dock.Top);
        panel.Children.Add(recent);
        AddRecentlyClosed(recent);
        AddArchive(recent);
        var tools = new WrapPanel { Margin = new Thickness(5, 2, 5, 5) };
        DockPanel.SetDock(tools, Dock.Bottom);
        panel.Children.Add(tools);
        var list = new StackPanel { Margin = new Thickness(6, 2, 6, 5) };
        var scroll = new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        panel.Children.Add(scroll);
        const int pageSize = 75;
        var shown = pageSize;
        Visit[] rows = [];
        string[] order = [];
        filter.TextChanged += (_, _) =>
        {
            selection.Cancel();
            shown = pageSize;
            scroll.ScrollToTop();
            Reload();
        };
        panel.Loaded += (_, _) => { library.HistoryChanged += Reload; Reload(); };
        panel.Unloaded += (_, _) => library.HistoryChanged -= Reload;
        panel.PreviewKeyDown += (_, args) =>
        {
            if (filter.IsKeyboardFocusWithin) return;
            if (args.Key == Key.A && Keyboard.Modifiers == ModifierKeys.Control) SelectAll();
            else if (!selection.Picking) return;
            else if (args.Key is Key.Delete or Key.Back) Remove(selection.Picked);
            else if (args.Key == Key.Escape) Cancel();
            else return;
            args.Handled = true;
        };
        ShowAccessory(panel, 344);

        void Reload()
        {
            if (Library != library) return;
            rows = History.Everything(library.History, filter.Text).ToArray();
            order = rows.Select(row => row.Key).ToArray();
            if (selection.Picked.Except(order).Any()) selection.Cancel();
            DrawRows();
        }

        void Cancel() { selection.Cancel(); DrawRows(); scroll.Focus(); }
        void SelectAll() { selection.SelectAll(order); DrawRows(); scroll.Focus(); }

        void Remove(IEnumerable<string> keys)
        {
            if (profile != CurrentProfile) return;
            var chosen = keys.ToArray();
            if (chosen.Length == 0) return;
            selection.Cancel();
            if (library.ForgetHistory(chosen) > 0) app.SaveHistoryRemoval(profile);
            scroll.Focus();
        }

        void DrawRows()
        {
            tools.Children.Clear();
            list.Children.Clear();
            if (selection.Picking)
            {
                tools.Children.Add(Design.Button("Cancel", "Cancel history selection", Cancel));
                tools.Children.Add(Design.Button("All", "Select all history", SelectAll));
                var remove = Design.Button($"Remove ({selection.Picked.Count})", "Remove selected history",
                    () => Remove(selection.Picked), "Tile");
                remove.IsEnabled = selection.Picked.Count != 0;
                tools.Children.Add(remove);
            }
            else
            {
                tools.Children.Add(Design.Button("Select", "Select history", () => { selection.Begin(); DrawRows(); scroll.Focus(); }));
                tools.Children.Add(Design.Button("Import…", "Import History", ImportHistory));
                tools.Children.Add(Design.Button("Export…", "Export History", ExportHistory));
                tools.Children.Add(Design.Button("Clear…", "Clear history", ShowClearHistory));
            }
            if (rows.Length == 0)
                list.Children.Add(Design.Text(filter.Text.Length > 0 ? "No matches" : "Nothing here yet", "Muted"));
            DateTime? day = null;
            foreach (var item in rows.Take(shown))
            {
                var when = item.At.LocalDateTime;
                if (day != when.Date)
                {
                    day = when.Date;
                    var title = day == DateTime.Today ? "Today" : day == DateTime.Today.AddDays(-1) ? "Yesterday" : when.ToString("D");
                    var heading = Design.Text(title, "Muted", 12);
                    heading.Margin = new Thickness(5, 8, 0, 3);
                    list.Children.Add(heading);
                }
                var text = new StackPanel();
                var label = item.Title.Length == 0 ? Address.Pretty(item.Url) : item.Title;
                var selected = selection.Picked.Contains(item.Key);
                var prefix = !selection.Picking ? "" : selected ? "✓  " : "○  ";
                text.Children.Add(Design.Text(prefix + label));
                text.Children.Add(Design.Text(when.ToShortTimeString() + "  ·  " + Address.Pretty(item.Url), "Muted", 11.5));
                var row = Design.Button(text, label, Click, selected ? "Wash" : null);
                row.HorizontalContentAlignment = HorizontalAlignment.Stretch;
                row.Padding = new Thickness(5);
                row.ToolTip = item.Url;
                row.ContextMenu = Design.Menu([
                    ("Open in a new tab", () => FollowHistory(item, ModifierKeys.Control | ModifierKeys.Shift)),
                    ("Open in a background tab", () => FollowHistory(item, ModifierKeys.Control)),
                    ("Copy address", () => CopyAddress(item.Url)),
                    ("Copy clean address", () => CopyAddress(item.Url, true)),
                    ("Remove from history", () => Remove([item.Key]))
                ]);
                list.Children.Add(row);

                void Click()
                {
                    if (profile != CurrentProfile) return;
                    var modifiers = Keyboard.Modifiers;
                    if (!selection.Picking && (modifiers != ModifierKeys.Shift))
                    {
                        FollowHistory(item, modifiers);
                        return;
                    }
                    selection.Click(order, item.Key, modifiers.HasFlag(ModifierKeys.Control), modifiers.HasFlag(ModifierKeys.Shift));
                    DrawRows();
                    scroll.Focus();
                }
            }
            if (shown < rows.Length) list.Children.Add(Design.Button("Show more", "Show more history", () =>
            {
                shown += pageSize;
                DrawRows();
            }));
        }
    }
}
