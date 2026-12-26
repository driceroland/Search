using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseLinkChooser(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        if (!app.IsTest || !new Uri(origin).IsLoopback)
            throw new InvalidOperationException("The chooser fixture only loads local test pages.");
        var prefs = app.Prefs;
        var saved = (prefs.UsesSpaces, prefs.AsksSpaceForLinks, prefs.SendsLinksToSpaces, prefs.SpaceForOtherLinks,
            prefs.OpenLinksInLittle, prefs.LinksFindTabs, prefs.SpaceRoutes, prefs.LinkChoices, prefs.LastLittleFrame);
        var original = window.Active!;
        var home = window.SpaceRows.First(space => space.Id == window.CurrentLinkSpace);
        var work = window.SpaceRows.First(space => space.Profile != home.Profile);
        var site = SpaceRoutes.Site(new Uri(origin))!;
        try
        {
            prefs.UsesSpaces = true;
            prefs.AsksSpaceForLinks = false;
            prefs.OpenLinksInLittle = prefs.LinksFindTabs = prefs.SendsLinksToSpaces = false;
            prefs.SpaceRoutes = [];
            prefs.SpaceForOtherLinks = null;
            prefs.LinkChoices = [new("deleted.test", Guid.NewGuid())];

            window.OpenSettings();
            await Idle(window, token);
            var settings = VisualChildren(window).OfType<WpfSettings>().Single();
            settings.SwitchTo("Spaces & Pins");
            await Idle(window, token);
            VisualChildren(settings).OfType<Button>().Single(button =>
                AutomationProperties.GetName(button) == "Advanced Spaces & Pins settings")
                .RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            var toggle = VisualChildren(settings).OfType<CheckBox>().Single(box =>
                AutomationProperties.GetName(box) == "Ask which space for links from other apps");
            Check(toggle.IsEnabled && toggle.IsChecked == false, "Asking is independent of site routing.");
            toggle.IsChecked = true;
            toggle.RaiseEvent(new RoutedEventArgs(CheckBox.ClickEvent));
            Check(prefs.AsksSpaceForLinks, "Enabling the setting updates the link handler.");
            window.Select(original);
            await Idle(window, token);
            var tabsBefore = window.SpaceRows.Sum(space => space.Tabs.Count);
            app.OpenExternal(origin + "/chooser-first");
            var panel = app.PendingLinkChooser!;
            Check(panel is { IsVisible: true, AlwaysShown: false } && panel.Rows[panel.Marked].Space == home.Id &&
                panel.Rows.Any(row => row.Space == work.Id) && prefs.LinkChoices.Count == 0,
                "The foreground space is marked and all profiles are offered, excluding deleted choices.");
            Check(VisualChildren(panel).OfType<Button>().Count(item => !string.IsNullOrEmpty(AutomationProperties.GetAcceleratorKey(item))) ==
                Math.Min(10, panel.Rows.Count), "The first ten space controls expose number keys.");
            panel.Take(Key.Space);
            Check(!panel.Always, "Space cannot create a routing rule when site rules are off.");
            app.OpenExternal(origin + "/chooser-second");
            app.OpenExternal(origin + "/chooser-third");
            panel.Take(Key.D1, ModifierKeys.Shift);
            panel.Take(Key.Enter, repeat: true);
            Check(panel.Queued == 2 && panel.Link?.AbsolutePath == "/chooser-first" &&
                window.SpaceRows.Sum(space => space.Tabs.Count) == tabsBefore, "Links wait in order without navigating.");
            panel.Take(Key.Escape);
            panel.Take(Key.Escape, repeat: true);
            Check(panel.Queued == 1 && panel.Link?.AbsolutePath == "/chooser-second", "A held key cancels only once.");
            panel.Take(Key.W, ModifierKeys.Control);
            Check(panel.Link?.AbsolutePath == "/chooser-third" && panel.Queued == 0, "Ctrl+W dismisses one link.");
            for (var index = 0; index <= panel.Rows.Count; index++) panel.Take(Key.Up, repeat: true);
            Check(panel.Marked == 0, "Up stops at the first row.");
            for (var index = 0; index <= panel.Rows.Count; index++) panel.Take(Key.Down, repeat: true);
            Check(panel.Marked == panel.Rows.Count - 1, "Down reaches the final row.");
            panel.Cancel(handBack: false);
            Check(app.PendingLinkChooser == null && window.Active == original && prefs.LinkChoices.Count == 0,
                "Cancelling a batch leaves the browser and choice history alone.");

            // Give the chooser a temporary unselected row, then remove it as
            // another browser window could while the user was deciding.
            var spaces = (List<Workspace>)window.SpaceRows;
            var temporary = new Workspace { Name = "Temporary choice" };
            spaces.Add(temporary);
            try
            {
                app.OpenExternal(origin + "/chooser-stale");
                panel = app.PendingLinkChooser!;
                MoveTo(panel, temporary.Id);
            }
            finally { spaces.Remove(temporary); }
            panel.Take(Key.Enter);
            Check(panel.Gone && panel.Link?.AbsolutePath == "/chooser-stale" && panel.Rows.All(row => row.Space != temporary.Id)
                && prefs.LinkChoices.Count == 0 && window.Active == original, "A removed choice does not load in another profile.");
            panel.Cancel();

            prefs.SendsLinksToSpaces = true;
            prefs.OpenLinksInLittle = true;
            app.OpenExternal(origin + "/chooser-little");
            panel = app.PendingLinkChooser!;
            Check(panel.AlwaysShown && !panel.Always, "Always is offered for a routable site, initially off.");
            if (panel.Rows.First(row => row.Space == work.Id).Digit is int workDigit)
                panel.Take((Key)((int)Key.NumPad0 + workDigit));
            else
            {
                MoveTo(panel, work.Id);
                panel.Take(Key.Enter);
            }
            var little = app.Windows.OfType<BrowserWindow>().Single(item => item.LittlePreview);
            Check(app.PendingLinkChooser == null && little.ChosenLinkSpace == work.Id && little.CurrentProfile == work.Profile &&
                window.Active == original && prefs.LinkChoices.Single() == new LinkChooser.Choice(site, work.Id) &&
                prefs.SpaceRoutes.Count == 0, "The keypad picks a preview in the selected profile without changing the browser.");
            await WaitFor(little.GetPage(little.Active!), "/chooser-little", token);
            little.KeepLittlePage();
            Check(little.IsClosed && window.CurrentLinkSpace == work.Id && window.Active?.Url == origin + "/chooser-little",
                "Open in Search keeps the selected space.");
            await WaitFor(window.GetPage(window.Active!), "/chooser-little", token);

            prefs.LinksFindTabs = true;
            var existing = window.Active;
            app.OpenExternal(origin + "/chooser-little");
            Check(app.PendingLinkChooser == null && window.Active == existing, "Tab reuse takes precedence over asking.");
            window.ChangeSpace(home);
            app.OpenExternal(origin + "/chooser-always");
            panel = app.PendingLinkChooser!;
            Check(panel.Rows[panel.Marked].Space == work.Id, "The last choice for this host wins over the foreground space.");
            panel.Take(Key.Space);
            panel.Take(Key.Enter);
            Check(app.PendingLinkChooser == null && window.CurrentLinkSpace == work.Id && window.Active?.Url == origin + "/chooser-always"
                && prefs.SpaceRoutes.Single() == new SpaceRoute(site, work.Id), "Always stores a rule and opens a tab despite preview mode.");
            await WaitFor(window.GetPage(window.Active!), "/chooser-always", token);
            window.ChangeSpace(home);
            app.OpenExternal(origin + "/chooser-routed");
            Check(app.PendingLinkChooser == null && window.CurrentLinkSpace == work.Id && window.Active?.Url == origin + "/chooser-routed",
                "A saved rule opens subsequent links without asking.");
            await WaitFor(window.GetPage(window.Active!), "/chooser-routed", token);
        }
        finally
        {
            while (app.PendingLinkChooser is { Link: not null } waiting) waiting.Cancel(handBack: false);
            (prefs.UsesSpaces, prefs.AsksSpaceForLinks, prefs.SendsLinksToSpaces, prefs.SpaceForOtherLinks,
                prefs.OpenLinksInLittle, prefs.LinksFindTabs, prefs.SpaceRoutes, prefs.LinkChoices, prefs.LastLittleFrame) = saved;
            if (window.CurrentLinkSpace != home.Id) window.ChangeSpace(home);
            if (window.Active != original) window.Select(original);
        }

        static void MoveTo(LinkChooserPanel chooser, Guid id)
        {
            var target = chooser.Rows.ToList().FindIndex(row => row.Space == id);
            Check(target >= 0, "The requested space is available in the chooser.");
            var distance = target - chooser.Marked;
            for (var step = 0; step < Math.Abs(distance); step++) chooser.Take(distance < 0 ? Key.Up : Key.Down);
        }
    }
}
