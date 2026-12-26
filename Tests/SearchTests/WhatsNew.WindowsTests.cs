using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseWhatsNew(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback &&
            Path.GetFullPath(app.Runtime.UserDataFolder).Equals(Path.Combine(app.DataPath, "WebView2"), StringComparison.OrdinalIgnoreCase),
            "What's New uses the fixture's loopback server and WebView2 data directory.");
        var page = new Tab { Url = origin + "/whats-new" };
        var space = new Workspace { Tabs = [page], ActiveId = page.Id, Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession { Spaces = [space], Width = 900, Height = 670 });
        var preference = app.Prefs.UpdateNote;
        try
        {
            var web = window.GetPage(page);
            await WaitFor(web, "/whats-new", token);
            await Idle(window, token);
            Check(window.OwnedWindows.Count == 0 && !File.Exists(Path.Combine(app.DataPath, WhatsNew.StoreName + ".json")),
                "A test launch leaves the automatic note and its persisted progress alone.");

            app.Prefs.UpdateNote = true;
            window.ShowWhatsNewNote();
            await Idle(window, token);
            var note = window.OwnedWindows.Cast<Window>().Single();
            Check(note.IsVisible && Labels(note).Contains(WhatsNew.CurrentWindowsRelease.Summary),
                "An owned native update note opens over a loaded loopback browser page.");
            var stop = VisualChildren(note).OfType<CheckBox>().Single(item => Equals(item.Content, WhatsNew.StopLabel));
            stop.IsChecked = true;
            Click(stop);
            CheckActionPill(Button(note, WpfSettings.WhatsNewPage));
            CheckActionPill(Button(note, "Close"));
            Click(Button(note, "Close"));
            Check(!app.Prefs.UpdateNote && window.OwnedWindows.Count == 0 && window.Active == page,
                "Opting out on the note updates the preference, and Close leaves the browser page selected.");

            window.ShowWhatsNewNote();
            await Idle(window, token);
            note = window.OwnedWindows.Cast<Window>().Single();
            Click(Button(note, WpfSettings.WhatsNewPage));
            await Idle(window, token);
            var settings = VisualChildren(window).OfType<WpfSettings>().Single();
            Check(window.Active?.Url == Address.Settings && window.OwnedWindows.Count == 0 &&
                Labels(settings).Contains("Search " + WhatsNew.CurrentWindowsRelease.Version + " for Windows") &&
                Labels(settings).Contains("Select pages in History"), "The note opens the native Windows release section in Settings.");
            Check(WpfSettings.PageNames.First() == WpfSettings.WhatsNewPage, "What's New leads the Settings navigation.");

            var search = VisualChildren(settings).OfType<TextBox>()
                .Single(item => AutomationProperties.GetName(item) == "Find a setting");
            search.Text = "update popup";
            await WaitForSettingsSearch(window, settings, search.Text, token);
            await Idle(window, token);
            Check(UpdateToggle(settings).IsChecked == false,
                "Settings search finds one preference and reflects the note's opt-out.");
            search.Clear();
            await Idle(window, token);
            var toggle = UpdateToggle(settings);
            toggle.IsChecked = true;
            Click(toggle);
            Check(app.Prefs.UpdateNote, "The Settings switch can re-enable future notes.");

            settings.SwitchTo("About");
            await Idle(window, token);
            Click(Button(settings, "Release history"));
            await Idle(window, token);
            var history = window.OwnedWindows.Cast<Window>().Single();
            var entries = VisualChildren(history).OfType<Expander>().ToArray();
            Check(history.IsVisible && Labels(history).Contains("Upstream Search releases") &&
                entries.Length == WhatsNew.UpstreamHistory.Count && entries[0].IsExpanded && !entries[^1].IsExpanded &&
                Labels(history).Any(label => label.Contains("macOS 15.0", StringComparison.Ordinal)),
                "About opens a native archive with every release and labels the original platform history.");
            entries[^1].IsExpanded = true;
            await Idle(window, token);
            Check(entries[^1].IsExpanded && Labels(history).Contains(WhatsNew.UpstreamHistory[^1].Headline),
                "The oldest release is still available through its native expander.");
            Click(Button(history, "Close"));
            window.CloseSettings();
            Check(window.Active == page && web.Core?.Source == origin + "/whats-new",
                "The native note and history leave the loopback document in its original tab.");
        }
        finally
        {
            app.Prefs.UpdateNote = preference;
            window.CloseRequested();
        }

        static IEnumerable<string> Labels(DependencyObject root) => VisualChildren(root).OfType<TextBlock>().Select(item => item.Text);
        static Button Button(DependencyObject root, string name) => VisualChildren(root).OfType<Button>()
            .Single(item => AutomationProperties.GetName(item) == name);
        static ToggleButton UpdateToggle(WpfSettings view) => VisualChildren(view).OfType<ToggleButton>()
            .Single(item => AutomationProperties.GetName(item) == WhatsNew.PreferenceTitle);
        static void Click(ButtonBase button) => button.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent, button));
    }
}
