using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Media.Animation;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class WelcomePanel : Grid
{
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
        var selectedIndex = 0;
        var busy = false;
        var bringingProfile = false;
        var broughtProfile = false;
        var available = Copy("", 12, "Faint");
        FrameworkElement? source = null;
        var labels = profiles.Select(p =>
        {
            var appName = p.Label.Split(" · ")[0];
            return profiles.Count(item => item.Label.StartsWith(appName + " · ", StringComparison.Ordinal)) == 1
                ? appName : p.Label;
        }).ToArray();
        var bookmarks = Design.Toggle("Bookmarks", true);
        var history = Design.Toggle("History", true);
        var profileStatus = Status();
        var fileStatus = Status();
        fileStatus.Margin = new Thickness(0, 10, 0, 0);
        var turn = new RotateTransform();
        var ring = new System.Windows.Shapes.Path
        {
            Data = Geometry.Parse("M 5,0.75 A 4.25,4.25 0 1 1 0.75,5"),
            Width = 10, Height = 10, StrokeThickness = 1.5, StrokeStartLineCap = PenLineCap.Round,
            StrokeEndLineCap = PenLineCap.Round, RenderTransform = turn, RenderTransformOrigin = new Point(.5, .5),
            Margin = new Thickness(12, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center,
            Visibility = Visibility.Collapsed, IsHitTestVisible = false
        };
        Design.Use(ring, System.Windows.Shapes.Shape.StrokeProperty, "Muted");
        ring.IsVisibleChanged += (_, _) => turn.BeginAnimation(RotateTransform.AngleProperty,
            ring.IsVisible && AddressMotion.Animates(Prefs)
                ? new DoubleAnimation(0, 360, TimeSpan.FromSeconds(.85)) { RepeatBehavior = RepeatBehavior.Forever }
                : null);

        const string bringLabel = "Bring them in";
        const string fileLabel = "From a file another browser exported…";
        Button bring = null!, file = null!;
        bring = Design.Pill(bringLabel, BringProfile, filled: true);
        file = Design.Button(Copy(fileLabel, 11.5, "Ink"), fileLabel, PickFile, "Ground");

        if (profiles.Count > 0)
        {
            source = profiles.Count == 1 ? Copy("From " + labels[0]) : new ScrollViewer
            {
                Content = Design.Segmented("Bring from browser profile", labels, 0, index =>
                {
                    selectedIndex = index;
                    Refresh();
                }),
                HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                VerticalScrollBarVisibility = ScrollBarVisibility.Disabled, Focusable = false
            };
            source.HorizontalAlignment = HorizontalAlignment.Left;
            available.Margin = new Thickness(0, 14, 0, 0);
            content.Children.Add(source);
            content.Children.Add(available);
            content.Children.Add(Choice("Bookmarks", "Folders and all, behind the bookmark button", bookmarks));
            content.Children.Add(Choice("History", "The last few thousand places, for finishing addresses", history));
            var action = new DockPanel { Margin = new Thickness(0, 22, 0, 0) };
            profileStatus.Margin = new Thickness(12, 0, 0, 0);
            action.Children.Add(bring);
            action.Children.Add(ring);
            action.Children.Add(profileStatus);
            content.Children.Add(action);
        }
        else
        {
            var empty = Copy("No other browser found on this PC — nothing to bring.", 13, "Faint");
            content.Children.Add(empty);
        }

        file.Template = Design.QuietPill.Value;
        file.SetResourceReference(FocusVisualStyleProperty, SystemParameters.FocusVisualStyleKey);
        file.Tag = new CornerRadius(12);
        file.MinHeight = 24;
        file.Padding = new Thickness(10, 4, 10, 4);
        Design.Use(file, Control.BorderBrushProperty, "Hairline");
        file.HorizontalAlignment = HorizontalAlignment.Left;
        file.Margin = new Thickness(0, 22, 0, 0);
        content.Children.Add(file);
        content.Children.Add(fileStatus);

        bookmarks.Checked += (_, _) => Refresh();
        bookmarks.Unchecked += (_, _) => Refresh();
        history.Checked += (_, _) => Refresh();
        history.Unchecked += (_, _) => Refresh();
        Refresh();
        return content;

        static FrameworkElement Choice(string title, string detail, CheckBox toggle)
        {
            var row = new DockPanel { Margin = new Thickness(0, 14, 0, 0) };
            toggle.Margin = new Thickness(12, 0, 0, 0);
            AutomationProperties.SetName(toggle, title);
            AutomationProperties.SetHelpText(toggle, detail);
            DockPanel.SetDock(toggle, Dock.Right);
            row.Children.Add(toggle);
            var labels = new StackPanel();
            labels.Children.Add(Copy(title, 13.5, "Ink"));
            var hint = Copy(detail, 11.5, "Faint");
            hint.Margin = new Thickness(0, 2, 0, 0);
            labels.Children.Add(hint);
            row.Children.Add(labels);
            return row;
        }

        static TextBlock Status()
        {
            var status = Copy("");
            status.Visibility = Visibility.Collapsed;
            AutomationProperties.SetLiveSetting(status, AutomationLiveSetting.Polite);
            return status;
        }

        static void SetStatus(TextBlock status, string message)
        {
            status.Text = message;
            status.Visibility = message.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
            if (System.Windows.Automation.Peers.UIElementAutomationPeer.FromElement(status) is { } peer)
                peer.RaiseAutomationEvent(System.Windows.Automation.Peers.AutomationEvents.LiveRegionChanged);
        }

        bool CanBring() => profiles.Count > 0 &&
            (profiles[selectedIndex].Bookmarks != null && bookmarks.IsChecked == true ||
             profiles[selectedIndex].History != null && history.IsChecked == true);

        void Refresh()
        {
            var selected = profiles.Count == 0 ? null : profiles[selectedIndex];
            var hasBookmarks = selected?.Bookmarks != null;
            var hasHistory = selected?.History != null;
            available.Text = selected == null ? "" : labels[selectedIndex] + " can bring: " + ((hasBookmarks, hasHistory) switch
            {
                (true, true) => "bookmarks and history",
                (true, false) => "bookmarks",
                (false, true) => "history",
                _ => ""
            });
            if (source != null) source.IsEnabled = !busy;
            bookmarks.IsEnabled = !busy && hasBookmarks;
            history.IsEnabled = !busy && hasHistory;
            bring.IsEnabled = !busy && !broughtProfile && CanBring();
            var label = bringingProfile ? "Bringing…" : bringLabel;
            ((TextBlock)bring.Content).Text = label;
            AutomationProperties.SetName(bring, label);
            bring.ToolTip = label;
            ring.Visibility = bringingProfile ? Visibility.Visible : Visibility.Collapsed;
            file.IsEnabled = !busy;
        }

        void PickFile()
        {
            if (busy) return;
            var picker = new OpenFileDialog
            {
                Title = "Bring Things Over",
                DereferenceLinks = false,
                Filter = WelcomeImport.FileFilter
            };
            if (picker.ShowDialog(Window.GetWindow(this) ?? browser) != true) return;
            var path = picker.FileName;
            var kind = (WelcomeImport.FileKind)picker.FilterIndex;
            Import(() => WelcomeImport.ReadFile(path, kind), fromProfile: false);
        }

        void BringProfile()
        {
            if (!CanBring() || broughtProfile) return;
            var profile = profiles[selectedIndex];
            var bookmarksPath = bookmarks.IsChecked == true ? profile.Bookmarks : null;
            var historyPath = history.IsChecked == true ? profile.History : null;
            Import(() => WelcomeImport.Read(bookmarksPath, historyPath), fromProfile: true);
        }

        async void Import(Func<WelcomeImport.Incoming> read, bool fromProfile)
        {
            if (busy || browser.PrivateWindow || browser.Transient) return;
            var library = browser.Library;
            var status = fromProfile ? profileStatus : fileStatus;
            busy = true;
            bringingProfile = fromProfile;
            SetStatus(status, fromProfile ? "" : "Bringing…");
            Refresh();
            try
            {
                var incoming = await Task.Run(read);
                SetStatus(status, browser.ApplyWelcomeImport(library, incoming));
                if (fromProfile && browser.Library == library && incoming.Errors.Count == 0)
                    broughtProfile = true;
            }
            catch (Exception error) when (WelcomeImport.Unreadable(error))
            {
                SetStatus(status, "Couldn't finish importing. " + error.Message);
            }
            finally
            {
                busy = bringingProfile = false;
                Refresh();
            }
        }
    }
}

internal static class WelcomeImport
{
    internal enum FileKind { BrowserData = 1, Bookmarks, History }

    private const string BookmarksFiles = "*.html;*.htm;Bookmarks;Bookmarks.bak";
    private const string HistoryFiles = "History;History.db";
    private const string SharedFiles = "*.json;*.zip;places.sqlite";
    internal const string FileFilter =
        "Browser data files|" + BookmarksFiles + ";" + HistoryFiles + ";" + SharedFiles +
        "|Bookmarks files|" + BookmarksFiles + ";" + SharedFiles +
        "|History files|" + HistoryFiles + ";" + SharedFiles;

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

    internal static Incoming ReadFile(string path, FileKind kind)
    {
        if (kind == FileKind.Bookmarks) return Read(path, null);
        if (kind == FileKind.History) return Read(null, path);

        var name = Path.GetFileName(path).ToLowerInvariant();
        return Path.GetExtension(name) switch
        {
            ".html" or ".htm" => Read(path, null),
            ".json" or ".zip" => Read(path, path, probeExport: true),
            _ when name == "places.sqlite" => Read(path, path),
            _ when name is "bookmarks" or "bookmarks.bak" => Read(path, null),
            _ when name is "history" or "history.db" => Read(null, path),
            _ => new Incoming(null, null, null, ["Choose a bookmarks or history file."])
        };
    }

    internal static Incoming Read(string? bookmarksPath, string? historyPath, bool probeExport = false)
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
            catch (Exception error) when (Unreadable(error))
            {
                if (!probeExport || error is not InvalidDataException ||
                    error.Message is not ("Choose a bookmarks HTML file or an export containing bookmarks." or
                        "Choose the Bookmarks file from a Chromium profile or Firefox's places.sqlite."))
                    errors.Add("Couldn't import bookmarks. " + error.Message);
            }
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
            catch (Exception error) when (Unreadable(error))
            {
                if (!probeExport || error is not InvalidDataException ||
                    error.Message is not ("This ZIP contains no Safari history." or "Choose a Search or Safari history JSON file."))
                    errors.Add("Couldn't import history. " + error.Message);
            }
        }
        if (probeExport && bookmarks == null && export == null && history == null && errors.Count == 0)
            errors.Add("Choose a bookmarks or history file.");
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
