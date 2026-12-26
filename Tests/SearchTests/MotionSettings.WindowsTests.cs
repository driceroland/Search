using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Media.Animation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseMotionSettings(App app, CancellationToken token)
    {
        const string downloads = "motion.downloads";
        const string snappy = "motion.snappySpaces";
        const string instant = "motion.instant";
        const string energy = "motion.light";
        var prefs = app.Prefs;
        var saved = (prefs.AnimatesDownloads, prefs.SnappySpaces, prefs.InstantMotion, prefs.SavePower,
            prefs.ScrollbarsFade, prefs.SleepAfterMinutes, prefs.UsesSpaces);
        var window = app.OpenWindow(new WindowSession { Width = 1280, Height = 680 }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        try
        {
            prefs.AnimatesDownloads = prefs.SnappySpaces = prefs.InstantMotion = prefs.ScrollbarsFade = prefs.UsesSpaces = false;
            prefs.SavePower = true;
            prefs.SleepAfterMinutes = 30;
            if (SystemParameters.ClientAreaAnimation)
            {
                foreach (var glide in new[] { false, true })
                {
                    Check(Design.Settle(2, 8, glide, energySaver: true) is DoubleAnimation shortMove &&
                        shortMove.Duration.TimeSpan == TimeSpan.FromMilliseconds(160) &&
                        shortMove.EasingFunction is QuadraticEase { EasingMode: EasingMode.EaseOut } &&
                        Design.Settle(2, 8, glide, energySaver: false) is DoubleAnimationUsingKeyFrames,
                        "Energy Saver exchanges both spring curves for a short ease-out.");
                    prefs.SavePower = false;
                    Check(Design.Settle(2, 8, glide, energySaver: true) is DoubleAnimationUsingKeyFrames,
                        "Disabling power saving keeps the spring even while Windows saves power.");
                    prefs.SavePower = true;
                }
            }
            window.ShowSettingsCategory("Appearance");
            await Idle(window, token);
            var view = VisualChildren(window).OfType<WpfSettings>().Single();
            T? Named<T>(string name) where T : FrameworkElement => VisualChildren(view).OfType<T>()
                .SingleOrDefault(item => AutomationProperties.GetName(item) == name);
            T? ById<T>(string id) where T : FrameworkElement => VisualChildren(view).OfType<T>()
                .SingleOrDefault(item => AutomationProperties.GetAutomationId(item) == id);
            void Press(string title) => Named<Button>(title)!.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            async Task SearchFor(string query)
            {
                Named<TextBox>("Find a setting")!.Text = query;
                await WaitForSettingsSearch(window, view, query, token);
                await Idle(window, token);
            }
            void Switch(CheckBox box, bool on)
            {
                box.IsChecked = on;
                box.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            }

            Check(ById<StackPanel>("motion.extras") == null && ById<CheckBox>(energy) == null &&
                Named<CheckBox>(Scrollbars.Title) == null, "Motion and scrollbar options start under Advanced.");
            Press("Advanced Appearance settings");
            await Idle(window, token);
            var panel = ById<StackPanel>("motion.extras")!;
            var switches = VisualChildren(panel).OfType<CheckBox>().ToArray();
            Check(Grid.GetRow(panel) == 1 && switches.Select(AutomationProperties.GetAutomationId).SequenceEqual([downloads, snappy, instant]) &&
                switches.All(box => box.IsChecked == false && box.IsEnabled),
                "The three release switches share one wide row, in order, and remain editable with spaces off.");
            Check(VisualChildren(view).OfType<TextBlock>().Any(label => label.Text == "Fewer animations, download arcs, or snappier space switches") &&
                AutomationProperties.GetHelpText(switches[1]) == "Quicker spring when changing spaces by click or key; swipes stay as they are",
                "The group and nested switches expose the release copy.");

            Press("Advanced Appearance settings");
            await SearchFor("motion");
            Check(ById<StackPanel>("motion.extras") != null && ById<CheckBox>(downloads) != null &&
                ById<CheckBox>(snappy) != null && ById<CheckBox>(instant) != null,
                "Motion search shows one copy of each live switch in the shared panel.");
            await SearchFor("saved line");
            Check(ById<StackPanel>("motion.extras") == null && ById<CheckBox>(downloads)?.IsEnabled == true &&
                ById<CheckBox>(snappy) == null && ById<CheckBox>(instant) == null,
                "A match in the additional help shows the individual download switch.");
            Press("More about Animate downloads");
            Check(VisualChildren(view).OfType<TextBlock>().Any(label =>
                label.Text.Contains("The Saved line still says when a file is in.", StringComparison.Ordinal)),
                "The search result can expand the help that matched the query.");
            Switch(ById<CheckBox>(downloads)!, true);
            window.RememberDownloadPress(new Point(120, 110));
            window.BeginDownloadMotion(true, "motion.txt");
            Check(window.HasDownloadFlight == SystemParameters.ClientAreaAnimation,
                "The search-result download switch enables the native flight when Windows animations are enabled.");
            await Poll(() => !window.HasDownloadFlight ? window : null, token, "The settings test flight did not finish.");
            await SearchFor("space spring");
            Check(ById<StackPanel>("motion.extras") == null && ById<CheckBox>(snappy)?.IsEnabled == true,
                "The space spring is searchable as a standalone live switch.");
            Switch(ById<CheckBox>(snappy)!, true);
            Press("Open Appearance at Motion");
            var row = Named<Grid>("Motion")!;
            Check(Named<TextBox>("Find a setting")?.Text == "" && row.ReadLocalValue(Panel.BackgroundProperty) != DependencyProperty.UnsetValue,
                "The child result opens Advanced Appearance and highlights the containing Motion row.");
            await Idle(window, token);
            await SearchFor("reduce motion");
            Check(ById<StackPanel>("motion.extras") == null && ById<CheckBox>(instant)?.IsEnabled == true,
                "Reduce animations can be found by the accessibility term Reduce Motion.");
            Switch(ById<CheckBox>(instant)!, true);
            Press("Open Appearance at Motion");
            await Idle(window, token);
            window.RememberDownloadPress(new Point(120, 110));
            window.BeginDownloadMotion(true, "motion.txt");
            Check(Design.Settle(2, 8, energySaver: true) == null && Design.Settle(2, 8, glide: true, energySaver: false) == null &&
                !FindIndicator.Animates(prefs) && !window.HasDownloadFlight &&
                ById<CheckBox>(downloads) is { IsChecked: true, IsEnabled: true } &&
                ById<CheckBox>(snappy) is { IsChecked: true, IsEnabled: true },
                "Reduce animations suppresses motion and keeps the individual choices editable and saved.");

            await SearchFor("low power mode");
            Check(ById<CheckBox>(energy) is { IsChecked: true, IsEnabled: true } &&
                Sleep.Wait(prefs, energySaver: true) == TimeSpan.FromMinutes(10) &&
                Sleep.Wait(prefs, energySaver: false) == TimeSpan.FromMinutes(30),
                "The Windows Energy Saver switch is findable by the release name and limits the sleep interval during Energy Saver.");
            Switch(ById<CheckBox>(energy)!, false);
            Check(Sleep.Wait(prefs, energySaver: true) == TimeSpan.FromMinutes(30),
                "Turning off the Energy Saver switch restores the regular sleep interval.");

            await SearchFor("scrollbars.fade");
            Check(Named<Button>("Open Appearance at Window") != null && Named<Button>("Open Appearance at Motion") == null,
                "Scrollbar fading appears in the Window group in search.");
            Switch(Named<CheckBox>(Scrollbars.Title)!, true);
            var restored = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs));
            Check(restored is { AnimatesDownloads: true, SnappySpaces: true, InstantMotion: true, ScrollbarsFade: true, SavePower: false },
                "Every changed Motion and scrollbar preference survives a settings round trip.");
        }
        finally
        {
            window.CloseRequested();
            (prefs.AnimatesDownloads, prefs.SnappySpaces, prefs.InstantMotion, prefs.SavePower,
                prefs.ScrollbarsFade, prefs.SleepAfterMinutes, prefs.UsesSpaces) = saved;
            app.PreferencesChanged();
        }
    }
}
