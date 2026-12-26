using System.Text.Json;
using System.Windows.Automation;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class WelcomePanel : Grid
{
    private bool welcomeImportBusy;
    private string welcomeImportMessage = "";
    private Action? refreshWelcomeImport;

    private FrameworkElement Bring()
    {
        var profiles = app.IsTest ? Array.Empty<WelcomeImport.Profile>() :
            WelcomeImport.Profiles(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData));
        return Bring(profiles);
    }

    internal FrameworkElement Bring(IReadOnlyList<WelcomeImport.Profile> profiles)
    {
        var content = new StackPanel { MaxWidth = 520, HorizontalAlignment = HorizontalAlignment.Stretch };
        content.Children.Add(Heading("Bring things over.",
            "Bookmarks go into the menu, and history means the address field already knows where you go. Nothing in the other browser changes."));
        var selected = profiles.FirstOrDefault();
        var available = Copy("", 12, "Faint");
        FrameworkElement? source = null;
        var bookmarks = Design.Toggle("Bookmarks", true);
        var history = Design.Toggle("History", true);
        var bring = Big("Bring them in", () =>
        {
            if (selected is { } profile)
                Import(bookmarks.IsChecked == true ? profile.Bookmarks : null,
                    history.IsChecked == true ? profile.History : null);
        }, filled: true);
        bring.HorizontalAlignment = HorizontalAlignment.Left;
        bring.Margin = new Thickness(0, 20, 0, 0);

        if (profiles.Count > 0)
        {
            var labels = profiles.Select(p =>
            {
                var appName = p.Label.Split(" · ")[0];
                return profiles.Count(item => item.Label.StartsWith(appName + " · ", StringComparison.Ordinal)) == 1
                    ? appName : p.Label;
            }).ToArray();
            source = profiles.Count == 1 ? Copy("From " + labels[0]) : new ScrollViewer
            {
                Content = Design.Segmented("Bring from browser profile", labels, 0, index =>
                {
                    selected = profiles[index];
                    refreshWelcomeImport?.Invoke();
                }),
                HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                VerticalScrollBarVisibility = ScrollBarVisibility.Disabled, Focusable = false
            };
            source.HorizontalAlignment = HorizontalAlignment.Left;
            source.Margin = new Thickness(0, 0, 0, 12);
            content.Children.Add(source);
            content.Children.Add(available);
            content.Children.Add(Choice("Bookmarks", "Folders and all, behind the bookmark button", bookmarks));
            content.Children.Add(Choice("History", "Recent places, for finishing addresses", history));
            content.Children.Add(bring);
        }
        else
        {
            var empty = Copy("No other browser found on this PC — nothing to bring.", 13, "Faint");
            content.Children.Add(empty);
        }

        Button file = null!;
        const string fileLabel = "From a file another browser exported…";
        file = Design.Button(Copy(fileLabel, 11.5, "Ink"), fileLabel, () => Design.ShowMenu(file, Design.Menu([
            ("Bookmarks file…", () => PickFile(bookmarkFile: true)),
            ("History file…", () => PickFile(bookmarkFile: false))
        ])), "Ground");
        file.Template = Design.QuietPill.Value;
        file.SetResourceReference(FocusVisualStyleProperty, SystemParameters.FocusVisualStyleKey);
        file.Tag = new CornerRadius(12);
        file.Height = file.MinHeight = 24;
        file.Padding = new Thickness(10, 0, 10, 0);
        Design.Use(file, Control.BorderBrushProperty, "Hairline");
        file.HorizontalAlignment = HorizontalAlignment.Left;
        file.Margin = new Thickness(0, 22, 0, 0);
        content.Children.Add(file);

        var status = Copy(welcomeImportMessage);
        status.TextWrapping = TextWrapping.Wrap;
        status.Margin = new Thickness(0, 10, 0, 0);
        AutomationProperties.SetName(status, "Import status");
        content.Children.Add(status);

        bookmarks.Checked += (_, _) => Refresh();
        bookmarks.Unchecked += (_, _) => Refresh();
        history.Checked += (_, _) => Refresh();
        history.Unchecked += (_, _) => Refresh();
        refreshWelcomeImport = Refresh;
        Refresh();
        return content;

        static FrameworkElement Choice(string title, string detail, CheckBox toggle)
        {
            var row = new DockPanel { Margin = new Thickness(0, 12, 0, 0) };
            toggle.Margin = new Thickness(12, 0, 0, 0);
            AutomationProperties.SetName(toggle, title);
            AutomationProperties.SetHelpText(toggle, detail);
            DockPanel.SetDock(toggle, Dock.Right);
            row.Children.Add(toggle);
            var labels = new StackPanel();
            labels.Children.Add(Copy(title, 13.5, "Ink"));
            labels.Children.Add(Copy(detail, 11.5));
            row.Children.Add(labels);
            return row;
        }

        void Refresh()
        {
            var hasBookmarks = selected?.Bookmarks != null;
            var hasHistory = selected?.History != null;
            available.Text = selected?.Label + " can bring " + ((hasBookmarks, hasHistory) switch
            {
                (true, true) => "bookmarks and history.",
                (true, false) => "bookmarks.",
                (false, true) => "history.",
                _ => ""
            });
            if (source != null) source.IsEnabled = !welcomeImportBusy;
            bookmarks.IsEnabled = !welcomeImportBusy && hasBookmarks;
            history.IsEnabled = !welcomeImportBusy && hasHistory;
            bring.IsEnabled = !welcomeImportBusy &&
                (hasBookmarks && bookmarks.IsChecked == true || hasHistory && history.IsChecked == true);
            file.IsEnabled = !welcomeImportBusy;
            status.Text = welcomeImportMessage;
            status.Visibility = status.Text.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        }

        void PickFile(bool bookmarkFile)
        {
            var picker = new OpenFileDialog
            {
                Title = bookmarkFile ? "Import bookmarks" : "Import history",
                DereferenceLinks = false,
                Filter = bookmarkFile
                    ? "Bookmarks files|*.html;*.htm;*.zip;Bookmarks;Bookmarks.bak;*.json;places.sqlite"
                    : "History files|History;History.db;places.sqlite;*.json;*.zip"
            };
            if (picker.ShowDialog(Window.GetWindow(this) ?? browser) != true) return;
            Import(bookmarkFile ? picker.FileName : null, bookmarkFile ? null : picker.FileName);
        }

        async void Import(string? bookmarksPath, string? historyPath)
        {
            if (welcomeImportBusy || (bookmarksPath == null && historyPath == null) ||
                browser.PrivateWindow || browser.Transient) return;
            var library = browser.Library;
            welcomeImportBusy = true;
            welcomeImportMessage = "Bringing things over…";
            refreshWelcomeImport?.Invoke();
            try
            {
                var incoming = await Task.Run(() => WelcomeImport.Read(bookmarksPath, historyPath));
                welcomeImportMessage = browser.ApplyWelcomeImport(library, incoming);
            }
            catch (Exception error) when (WelcomeImport.Unreadable(error))
            {
                welcomeImportMessage = "Couldn't finish importing. " + error.Message;
            }
            finally
            {
                welcomeImportBusy = false;
                refreshWelcomeImport?.Invoke();
            }
        }
    }
}

internal static class WelcomeImport
{
    internal sealed record Profile(string Label, string? Bookmarks, string? History);
    internal sealed record Incoming(IReadOnlyList<Bookmark>? Bookmarks, BookmarksExport.Import? Export,
        Visit[]? History, IReadOnlyList<string> Errors);

    internal static IReadOnlyList<Profile> Profiles(string local, string roaming)
    {
        var found = new List<Profile>();
        Add("Edge", local, @"Microsoft\Edge\User Data");
        Add("Chrome", local, @"Google\Chrome\User Data");
        Add("Brave", local, @"BraveSoftware\Brave-Browser\User Data");
        Add("Vivaldi", local, @"Vivaldi\User Data");
        Add("Chromium", local, @"Chromium\User Data");
        Add("Firefox", roaming, @"Mozilla\Firefox\Profiles", gecko: true);
        Add("Zen", roaming, @"zen\Profiles", gecko: true);
        return found;

        void Add(string name, string home, string path, bool gecko = false)
        {
            if (Path.GetPathRoot(home)?.Length != 3) return;
            var root = new DirectoryInfo(Path.Combine(home, path));
            try
            {
                for (DirectoryInfo? directory = root; directory != null; directory = directory.Parent)
                    if (!directory.Exists || directory.Attributes.HasFlag(FileAttributes.ReparsePoint)) return;
                var options = new EnumerationOptions { IgnoreInaccessible = true, AttributesToSkip = FileAttributes.ReparsePoint };
                foreach (var profile in root.EnumerateDirectories("*", options).OrderBy(profile => profile.Name, StringComparer.OrdinalIgnoreCase))
                {
                    var bookmarks = Find(profile, gecko ? "places.sqlite" : "Bookmarks");
                    var history = gecko ? bookmarks : Find(profile, "History");
                    if (bookmarks != null || history != null)
                        found.Add(new Profile($"{name} · {profile.Name}", bookmarks, history));
                }
            }
            catch (Exception error) when (Unreadable(error)) { }
        }

        static string? Find(DirectoryInfo profile, string name)
        {
            var file = new FileInfo(Path.Combine(profile.FullName, name));
            return file.Exists && (file.Attributes & (FileAttributes.ReparsePoint | FileAttributes.Device)) == 0
                ? file.FullName : null;
        }
    }

    internal static Incoming Read(string? bookmarksPath, string? historyPath)
    {
        IReadOnlyList<Bookmark>? bookmarks = null;
        BookmarksExport.Import? export = null;
        Visit[]? history = null;
        var errors = new List<string>();
        if (bookmarksPath != null)
        {
            try
            {
                if (Path.GetExtension(bookmarksPath).ToLowerInvariant() is ".html" or ".htm" or ".zip")
                    export = BookmarksExport.Read(bookmarksPath);
                else if (Path.GetFileName(bookmarksPath).ToLowerInvariant() is "bookmarks" or "bookmarks.bak" or "places.sqlite" ||
                    Path.GetExtension(bookmarksPath).Equals(".json", StringComparison.OrdinalIgnoreCase))
                    bookmarks = ImportFile.BrowserBookmarks(bookmarksPath);
                else throw new InvalidDataException("Choose a bookmarks export, Chromium Bookmarks file, or places.sqlite.");
            }
            catch (Exception error) when (Unreadable(error)) { errors.Add("Couldn't import bookmarks. " + error.Message); }
        }
        if (historyPath != null)
        {
            try
            {
                if (Path.GetFileName(historyPath).ToLowerInvariant() is not ("history" or "history.db" or "places.sqlite") &&
                    Path.GetExtension(historyPath).ToLowerInvariant() is not (".json" or ".zip"))
                    throw new InvalidDataException("Choose a history export, Chromium History file, or places.sqlite.");
                history = Search.Core.ImportHistory.Read(historyPath);
            }
            catch (Exception error) when (Unreadable(error)) { errors.Add("Couldn't import history. " + error.Message); }
        }
        return new Incoming(bookmarks, export, history, errors);
    }

    internal static bool Unreadable(Exception error) => error is IOException or UnauthorizedAccessException or
        InvalidDataException or ArgumentException or FormatException or NotSupportedException or JsonException;
}

internal sealed partial class BrowserWindow
{
    internal string ApplyWelcomeImport(Library library, WelcomeImport.Incoming incoming)
    {
        if (closed) return "";
        if (Library != library) return "The profile changed during import. Try again in the profile you want to use.";
        var result = new List<string>();
        var bookmarks = incoming.Export is { } export ? library.MergeBookmarks(export.Roots, export.Source) :
            incoming.Bookmarks is { } browserBookmarks ? ImportFile.MergeBookmarks(browserBookmarks, library.Bookmarks) : 0;
        var history = incoming.History == null ? 0 : library.ImportHistory(incoming.History);

        if (bookmarks > 0 || incoming.Export?.Roots.Count > 0) BookmarksChanged();
        else if (history > 0) app.Dirty();
        if (incoming.Export != null || incoming.Bookmarks != null)
            result.Add(bookmarks == 1 ? "1 bookmark added." : $"{bookmarks:N0} bookmarks added.");
        if (incoming.Export?.Dropped is > 0)
            result.Add($"{incoming.Export.Dropped:N0} links skipped.");
        if (incoming.History != null)
            result.Add(history == 1 ? "1 history entry added or updated." : $"{history:N0} history entries added or updated.");
        result.AddRange(incoming.Errors);
        return string.Join(" ", result);
    }
}
