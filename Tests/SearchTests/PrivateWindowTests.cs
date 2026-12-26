using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePrivateWindow(BrowserWindow regular, App app, string origin, CancellationToken token)
    {
        app.Prefs.PrivateTabsInSeparateWindow = true;
        app.Prefs.SpaceHeading = true;
        app.Prefs.SpaceButtons = true;
        app.Prefs.Layout = TabLayout.Sidebar;
        app.Prefs.NewTabEveryTime = false;
        app.Prefs.KeepWindowOpen = true;
        var regularCount = app.SavedWindows().Count;
        var profile = regular.CurrentProfile;
        var initial = regular.Active;
        var secretWindows = () => app.Windows.OfType<BrowserWindow>().Where(window => window.PrivateWindow).ToArray();
        Check(regular.RunShortcut(Key.N, ModifierKeys.Control | ModifierKeys.Shift), "Ctrl+Shift+N requests a private tab.");
        await Idle(regular, token);
        var secret = secretWindows().Single();
        await Idle(secret, token);
        var first = secret.Active!;
        Check(secret.CurrentProfile == profile && first.Private && initial == regular.Active,
            "The separate private window keeps its source profile and leaves the regular selection alone.");
        Check(app.NextRegularWindow() == regular && app.SavedWindows().Count == regularCount,
            "A private window is excluded from window restoration and regular window selection.");
        var space = secret.SpaceRows.Single();
        secret.CreatePinFolder();
        Check(space.Groups.Count == 0 && !VisualChildren(secret).OfType<TextBlock>().Any(label => label.Text == space.Name),
            "No home space name or pin folders appear in a private window.");
        regular.RunShortcut(Key.N, ModifierKeys.Control | ModifierKeys.Shift);
        await Idle(secret, token);
        Check(secretWindows().Single() == secret && space.Tabs.Count == 1 && secret.Active == first,
            "The same profile reuses its private window and empty tab.");
        secret.RunShortcut(Key.Escape, ModifierKeys.None);
        secret.Navigate(origin + "/private-window");
        var page = secret.GetPage(first);
        await WaitFor(page, "/private-window", token);
        Check(page.Core!.Profile.IsInPrivateModeEnabled, "The private window runs WebView2 in private mode.");
        Check(!System.Text.Json.JsonSerializer.Serialize(app.SavedWindows()).Contains("/private-window"),
            "A private navigation never enters the regular snapshot.");
        secret.ShowSettingsCategory("Extensions");
        await Idle(regular, token);
        Check(secret.Active == first && regular.Active?.Url == Address.Settings &&
            VisualChildren(regular).OfType<TextBlock>().Any(text => text.Text == "Load unpacked"),
            "Extension settings are hosted in a regular window.");
        var otherProfile = "Profile-" + Guid.NewGuid().ToString("N");
        var other = app.OpenPrivateWindow(otherProfile, Address.Blank, focus: false);
        await Idle(other, token);
        Check(other != secret && other.CurrentProfile == otherProfile && app.NextRegularWindow(otherProfile) == null,
            "Private windows are separate per profile and cannot stand in for a regular window.");
        other.CloseRequested();
        app.Prefs.NewTabsPrivate = true;
        app.Prefs.FloatingNewTab = true;
        var original = regular.OpenTab(origin + "/regular-before-private");
        await WaitFor(regular.GetPage(original), "/regular-before-private", token);
        regular.FocusAddress(false);
        await Idle(regular, token);
        AddressField(regular).Text = "weather berlin";
        regular.RunShortcut(Key.T, ModifierKeys.Control);
        await Idle(secret, token);
        var blank = secret.Active!;
        Check(secretWindows().Single() == secret && blank.Private && blank != first && regular.Active == original &&
            blank.Draft == "weather berlin" && AddressField(secret).Text == blank.Draft,
            "Ctrl+T carries an address draft into a private tab even with the floating field enabled.");
        secret.RunShortcut(Key.Escape, ModifierKeys.None);
        secret.RunShortcut(Key.W, ModifierKeys.Control);
        await Idle(secret, token);
        Check(secret.Active == first, "Closing a private tab returns to the preceding private page.");
        secret.RunShortcut(Key.W, ModifierKeys.Control);
        await Idle(regular, token);
        Check(secret.IsClosed && secretWindows().Length == 0 && app.SavedWindows().Count == regularCount,
            "The last private tab closes its window without leaving a normal page or session.");
        app.Prefs.NewTabsPrivate = app.Prefs.PrivateTabsInSeparateWindow = app.Prefs.FloatingNewTab = false;

        static TextBox AddressField(BrowserWindow window) => VisualChildren(window).OfType<TextBox>().Single(box =>
            box.IsVisible && AutomationProperties.GetName(box) == "Search or enter an address");
    }
}
