using System.Windows.Automation;
using System.Windows.Shapes;
using Path = System.IO.Path;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSpaces(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        var path = Path.Combine(app.DataPath, "Spaces.JSON");
        var html = Path.Combine(app.DataPath, "Spaces.html");
        var shared = new SpacesExport.Pin("Shared calendar", origin + "/calendar");
        var work = new SpacesExport.Space("Studio")
        {
            Gradient = SpaceGradient.Presets["Dusk"] with { Angle = 90, Grain = true },
            Colour = 2, Icon = "briefcase", Folders = [new("top", "Projects", Color: 3)],
            Pins = [new("Studio inbox", origin + "/inbox", true, "top")],
            Tabs = [new("Research tab", origin + "/research")]
        };
        var bundle = new SpacesExport.Bundle([
            new("Personal", [shared], [work, new("Reading")]),
            new("Club", [], [new("Club space") { Tabs = [new("Club tab", origin + "/club")] }])
        ]);
        await File.WriteAllBytesAsync(path, SpacesExport.Json(bundle), token);
        var result = await window.ImportSearchSpacesFrom(path);
        await Idle(window, token);
        Check(result is { Spaces: 3, Pins: 2, Tabs: 2 }, "Import creates the spaces and attaches shared and folder pins.");
        var studio = window.SpaceRows.Single(space => space.Name == "Studio");
        var reading = window.SpaceRows.Single(space => space.Name == "Reading");
        var club = window.SpaceRows.Single(space => space.Name == "Club space");
        Check(window.Active?.Url == Address.Blank && window.Active == studio.Active &&
            studio.Tabs.Where(tab => tab.Url != Address.Blank).All(tab => !window.HasLivePage(tab)),
            "Imported tabs wait for selection.");
        Check(await window.ImportSearchSpacesFrom(path) is { Spaces: 0, Pins: 0, Tabs: 0 }, "A second import is idempotent.");
        window.OpenSettings();
        await Idle(window, token);
        var settings = VisualChildren(window).OfType<WpfSettings>().Single();
        settings.SwitchTo("General");
        await Idle(window, token);
        Check(HasButton("Advanced General settings"), "General includes the Advanced disclosure.");
        if (!HasButton("Import spaces"))
        {
            Invoke(window, "Advanced General settings");
            await Idle(window, token);
        }
        Check(HasButton("Import spaces") && HasButton("Export spaces"), "Spaces files are available through General settings.");
        settings.SwitchTo("Spaces & Pins");
        await Idle(window, token);
        foreach (var label in new[] { "One button per space", "Other spaces as dots", "Space name above the tabs",
                     "Use the same tab across spaces", "Ctrl+1–9 switch spaces and Ctrl+Alt+1–9 switch tabs" })
        {
            var toggle = VisualChildren(settings).OfType<CheckBox>().Single(box => AutomationProperties.GetName(box) == label);
            toggle.IsChecked = true;
            toggle.RaiseEvent(new RoutedEventArgs(CheckBox.ClickEvent));
            await Idle(window, token);
        }
        Check(HasPlus() && HasButton("Reading") && !HasButton("Club space"), "The foot lists the current profile.");
        Check(VisualChildren(window).OfType<Button>().Any(button =>
            AutomationProperties.GetName(button) == "Reading" && button.Content is Ellipse), "Other spaces can use dots.");
        Check(VisualChildren(window).OfType<Button>().Count(button => AutomationProperties.GetName(button) == "Studio") == 2,
            "The space heading and the button both show the current space.");
        Invoke(window, "Change appearance");
        await Idle(window, token);
        Invoke(window, "Lagoon");
        await Idle(window, token);
        Invoke(window, "Vivid");
        await Idle(window, token);
        Check(studio.Gradient is { Name: "Lagoon", Angle: 90, Grain: true } && studio.Strength == SpaceStrength.Vivid,
            "Changing a preset keeps the previous direction and grain.");
        Check(window.RunShortcut(Key.Escape, ModifierKeys.None), "Escape handles a space preview.");
        await Idle(window, token);
        Check(studio.Gradient is { Name: "Dusk", Angle: 90, Grain: true } && studio.Strength == SpaceStrength.Subtle,
            "Escape restores the original gradient and strength.");
        if (!SystemParameters.HighContrast)
        {
            var wash = VisualChildren(window).OfType<Grid>().Select(grid => grid.Background).OfType<LinearGradientBrush>()
                .Single(brush => brush.GradientStops.Count == 24);
            Check(Math.Abs(wash.EndPoint.X - wash.StartPoint.X - window.ActualWidth) < 3,
                "The space gradient spans the entire frame.");
        }
        app.Prefs.SpacePlus = false;
        app.Prefs.SpaceButtonsEveryProfile = true;
        window.RefreshPreferences();
        await Idle(window, token);
        Check(!HasPlus() && HasButton("Club space"), "The plus and every-profile options affect the row.");
        Invoke(window, "Shared calendar");
        await Idle(window, token);
        var live = window.Active!;
        var page = window.GetPage(live);
        await WaitFor(page, "/calendar", token);
        await page.Execute("window.searchSpaceToken = 41");
        Check(window.RunShortcut(Key.D3, ModifierKeys.Control) && reading.Active == window.Active, "Ctrl-number switches spaces.");
        await Idle(window, token);
        Invoke(window, "Shared calendar");
        await Idle(window, token);
        Check(live == window.Active && window.GetPage(live) == page && await page.Execute("window.searchSpaceToken") == "41",
            "The same WebView2 instance follows a shared pin within a profile.");
        Check(window.RunShortcut(Key.D4, ModifierKeys.Control) && club.Active == window.Active, "Another profile is reachable by number.");
        await Idle(window, token);
        Check(!HasButton("Shared calendar"), "Shared pins stay in their profile.");
        var clubTab = club.Tabs.Single(tab => tab.Url.EndsWith("/club", StringComparison.Ordinal));
        window.Select(clubTab);
        var isolated = window.GetPage(clubTab);
        await WaitFor(isolated, "/club", token);
        Check(isolated.Profile != page.Profile && await isolated.Execute("document.cookie") == "\"\"",
            "A second imported profile has independent WebView2 storage.");
        Check(await window.ExportSpacesTo(path) == 4 && await window.ExportSpacesTo(html) == 4,
            "The native exporter can write both formats.");
        var saved = SpacesExport.Read(await File.ReadAllBytesAsync(path, token));
        Check(saved.Profiles.Count == 2 && saved.Profiles[0].EverySpace.Single() == shared &&
              saved.Profiles[0].Spaces.SelectMany(space => space.Tabs).All(tab =>
                  !tab.Url.Contains("/private", StringComparison.Ordinal) && tab.Url != shared.Url),
            "Only public page data and one shared pin are exported.");
        Check(Library.ImportBookmarks(await File.ReadAllTextAsync(html, token)).Any(row =>
            row.Folder == "Studio / Projects" && row.Title == "Studio inbox"), "HTML export preserves pin folders.");
        window.ChangeSpace(studio);
        var sibling = app.OpenWindow(new WindowSession { Spaces = [new Workspace { Name = "Other", Profile = studio.Profile }] });
        try
        {
            bool SharedButton() => VisualChildren(sibling).OfType<Button>().Any(button =>
                button.IsVisible && AutomationProperties.GetName(button) == "Shared calendar");
            await Idle(sibling, token);
            Check(SharedButton(), "A second window in the same profile shares the pin.");
            var other = sibling.OpenSharedPin(shared);
            var otherPage = sibling.GetPage(other);
            await WaitFor(otherPage, "/calendar", token);
            window.RemoveSharedPin(shared);
            await Idle(sibling, token);
            Check(!SharedButton() && other.SharedPinUrl is null && !otherPage.IsDisposed,
                "Unpinning in one window preserves the other window's running page.");
        }
        finally { sibling.Close(); }
        await Idle(window, token);
        Check(!HasButton("Shared calendar") && live.SharedPinUrl is null && !page.IsDisposed,
            "Removing a shared pin leaves its running page as an ordinary tab.");

        bool HasPlus() => VisualChildren(window).OfType<Button>().Any(button => button.IsVisible &&
            !button.IsDescendantOf(settings) && AutomationProperties.GetName(button) == "New space");
        bool HasButton(string name) => VisualChildren(window).OfType<Button>().Any(button =>
            button.IsVisible && AutomationProperties.GetName(button) == name);
    }
}
