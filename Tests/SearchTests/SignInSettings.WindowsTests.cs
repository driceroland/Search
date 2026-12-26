using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSignInSettings(App app, CancellationToken token)
    {
        Check(app.IsTest && !app.AgentsEnabled, "Settings checks require a fresh disposable browser.");
        var prefs = app.Prefs;
        var before = (prefs.ProvePasswordFill, prefs.OffersMessageCodes, prefs.UsesSpaces);
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 750 }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        try
        {
            prefs.ProvePasswordFill = prefs.OffersMessageCodes = false;
            prefs.UsesSpaces = true;
            async Task Show(string name)
            {
                window.ShowSettingsCategory(name);
                await Idle(window, token);
            }

            T Control<T>(string name) where T : FrameworkElement => VisualChildren(window).OfType<WpfSettings>()
                .SelectMany(view => VisualChildren(view).OfType<T>()).Single(item => AutomationProperties.GetName(item) == name);
            async Task Toggle(string name, bool on)
            {
                var item = Control<CheckBox>(name);
                Check(item.IsEnabled && item.IsChecked != on, "An available switch for " + name);
                item.IsChecked = on;
                item.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));
                await Idle(window, token);
            }
            await Show("Passwords");
            await Toggle("Require Windows Hello to fill Search logins", true);
            await Toggle("Offer codes from Messages", true);
            Check(prefs.ProvePasswordFill && prefs.OffersMessageCodes, "Both password switches update the live settings.");
            await Show("Spaces & Pins");
            Check(Control<Button>("Manage shared sign-ins").IsEnabled, "Space settings expose the shared site picker.");
            await Show("About");
            await Toggle("Let coding agents use Search", true);
            Check(app.AgentsEnabled && !app.HasAgent && Control<Button>("Copy command").IsEnabled,
                "Enabling the local connector only exposes its command.");
            await Toggle("Let coding agents use Search", false);
            Check(!app.AgentsEnabled, "The Settings switch removes the agent listener.");
            await Show("Passwords");
            await Toggle("Offer codes from Messages", false);
            await Toggle("Require Windows Hello to fill Search logins", false);

            // Exercise the real user-scoped Windows storage API with invented
            // values only. This folder belongs to the disposable test profile.
            var folder = Path.Combine(app.DataPath, "login-fixture-" + Guid.NewGuid().ToString("N"));
            var vault = new WindowsSavedLoginStore(folder);
            var first = SavedLoginSite.For("A", new Uri("https://one.example/login"), regular: true)!;
            var other = SavedLoginSite.For("B", new Uri("https://one.example/login"), regular: true)!;
            vault.Save(first, new SavedLogin("test-one", "synthetic-entry"));
            Check(vault.Read(other) == null && new WindowsSavedLoginStore(folder).Read(first) is
                { UserName: "test-one", Password: "synthetic-entry" }, "Protected logins survive a reopen within their own profile.");
            vault.Save(first, new SavedLogin("test-replaced", "updated-fixture"));
            vault.Save(other, new SavedLogin("test-two", "second-fixture"));
            Check(vault.Read(first)?.Password == "updated-fixture", "A replacement is saved to the same site.");
            vault.Clear("A");
            Check(!vault.Contains(first) && vault.Read(other)?.UserName == "test-two", "Clear only removes the chosen profile.");
            vault.Remove(other);
            Check(vault.Read(other) == null, "Removing a site forgets the stored login.");
        }
        finally
        {
            app.SetAgentsEnabled(false);
            (prefs.ProvePasswordFill, prefs.OffersMessageCodes, prefs.UsesSpaces) = before;
            if (!window.IsClosed) window.CloseRequested();
            app.PreferencesChanged();
        }
    }
}
