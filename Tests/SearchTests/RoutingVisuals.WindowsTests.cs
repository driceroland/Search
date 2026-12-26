using System.Windows.Automation;
using System.Windows.Media.Effects;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseRoutingVisuals(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        var uri = new Uri(origin);
        if (!app.IsTest || !uri.IsLoopback)
            throw new InvalidOperationException("The routing fixture requires an isolated smoke profile and local URLs.");
        var prefs = app.Prefs;
        var original = window.Active!;
        var saved = (prefs.UsesSpaces, prefs.SendsLinksToSpaces, prefs.SpaceRoutes, prefs.SpaceForOtherLinks,
            prefs.LinkChoices, prefs.Look, prefs.AsksSpaceForLinks, prefs.OpenLinksInLittle, prefs.LinksFindTabs);
        var choices = LinkChooser.Rows(app.LinkSpaces(), id => app.Library(id).ProfileLabel);
        var work = choices.First(row => row.ProfileId != window.CurrentProfile);
        var secondary = choices.First(row => row.ProfileId != "Default").ProfileId;
        var order = prefs.OneWindowProfileOrder;
        var missing = Guid.NewGuid();
        try
        {
            prefs.OneWindowProfileOrder = [secondary, "Default"];
            Check(app.LinkSpaces().First().Profile == secondary, "The chooser respects an explicit order that moves Default.");
            prefs.OneWindowProfileOrder = [secondary];
            Check(app.LinkSpaces().First().Profile == "Default", "The chooser puts an unlisted Default profile first.");
            prefs.OneWindowProfileOrder = order;
            prefs.UsesSpaces = prefs.SendsLinksToSpaces = true;
            prefs.SpaceRoutes = [new("missing.test", missing)];
            prefs.SpaceForOtherLinks = missing;
            prefs.LinkChoices = [];
            prefs.Look = Look.Dark;
            window.OpenSettings();
            await Idle(window, token);
            var settings = VisualChildren(window).OfType<WpfSettings>().Single();
            settings.SwitchTo("Spaces & Pins");
            await Idle(window, token);

            var homeProfile = window.CurrentProfile;
            var profiles = app.LinkSpaces().Select(space => space.Profile).Distinct().ToArray();
            var first = profiles[0];
            Check(!Find<Button>(settings, "ProfileOrder" + first + "up").IsEnabled,
                "The first profile cannot move up.");
            Click(Find<Button>(settings, "ProfileOrder" + first + "down"));
            await Idle(window, token);
            Check(app.LinkSpaces().First().Profile == profiles[1] && window.CurrentProfile == homeProfile,
                "Reordering profiles changes the link chooser without switching the browsing profile.");
            Click(Find<Button>(settings, "ProfileOrder" + first + "up"));
            await Idle(window, token);
            Check(app.LinkSpaces().Select(space => space.Profile).Distinct().SequenceEqual(profiles),
                "Moving a profile back restores the original order.");

            var input = Find<TextBox>(settings, "RoutingSite");
            var add = Find<Button>(settings, "RoutingAdd");
            var target = Find<Button>(settings, "RoutingSpacePicker");
            var fallback = Find<Button>(settings, "RoutingFallbackPicker");
            Check(input is { Text: "", FontSize: 12.5 } && AutomationProperties.GetName(input) == "Enter site" &&
                !add.IsEnabled && VisualChildren(settings).OfType<TextBlock>().Any(label => label.Text == "notion.so") &&
                Status(fallback) == "Current space" && VisualChildren(settings).OfType<TextBlock>()
                    .Any(label => label.Text == "Its space is gone, so links open as usual"),
                "The inline routing editor shows a hint and disabled Add, and provides a fallback for deleted spaces.");

            var targetName = $"{work.Profile} › {work.Name}";
            SelectMenu(target, targetName);
            Check(Status(target) == targetName, "The target picker exposes the selected profile and space.");
            input.Text = "not a site";
            Check(!add.IsEnabled, "An invalid site leaves Add disabled.");
            input.Text = "https://www.Example.test/path";
            Check(add.IsEnabled, "A valid URL enables Add.");
            input.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(input)!, 0, Key.Enter)
                { RoutedEvent = UIElement.PreviewKeyDownEvent });
            await Idle(window, token);
            input = Find<TextBox>(settings, "RoutingSite");
            target = Find<Button>(settings, "RoutingSpacePicker");
            Check(prefs.SpaceRoutes.Contains(new SpaceRoute("example.test", work.Space)) && input.Text.Length == 0 &&
                Status(target) == targetName && VisualChildren(settings).OfType<TextBlock>().Any(label =>
                    label.Text == $"Opens in {targetName}"),
                "Enter saves the canonical site, clears the entry, and keeps the selected destination.");

            var home = choices.First(row => row.ProfileId == window.CurrentProfile);
            SelectMenu(target, $"{home.Profile} › {home.Name}");
            input.Text = "*.example.test";
            Click(Find<Button>(settings, "RoutingAdd"));
            await Idle(window, token);
            Check(prefs.SpaceRoutes.Single(rule => rule.Site == "example.test").Space == home.Space,
                "Adding an existing site updates its rule in place.");
            var remove = VisualChildren(settings).OfType<Button>().Single(button =>
                AutomationProperties.GetName(button) == "Remove example.test routing rule");
            Click(remove);
            await Idle(window, token);
            Check(prefs.SpaceRoutes is [{ Site: "missing.test" }], "Remove affects only the named site.");

            fallback = Find<Button>(settings, "RoutingFallbackPicker");
            SelectMenu(fallback, targetName);
            Check(prefs.SpaceForOtherLinks == work.Space && Status(fallback) == targetName,
                "The external fallback can select a space in another profile.");
            prefs.AsksSpaceForLinks = true;
            prefs.OpenLinksInLittle = prefs.LinksFindTabs = false;
            app.OpenExternal(origin + "/chooser-before-fallback");
            Check(app.PendingLinkChooser?.Link?.AbsolutePath == "/chooser-before-fallback",
                "The external fallback leaves unmatched links for the chooser when asking is enabled.");
            app.PendingLinkChooser!.Cancel(handBack: false);
            SelectMenu(fallback, "Current space");
            Check(prefs.SpaceForOtherLinks == null && Status(fallback) == "Current space",
                "Current space clears the external fallback.");

            window.Select(original, focus: false);
            await Idle(window, token);
            var link = new UriBuilder(uri)
            {
                UserName = "fixture-user", Password = "fixture-password", Query = "private-query=value",
                Fragment = "private-fragment", Path = new string('a', 240) + "/last-segment"
            }.Uri;
            var panel = new LinkChooserPanel(app);
            try
            {
                panel.Ask(link, "Test app");
                await Idle(window, token);
                var card = Find<Border>(panel, "LinkChooserCard");
                var label = Find<TextBlock>(panel, "LinkChooserAddress");
                var always = Find<CheckBox>(panel, "LinkChooserAlways");
                var rows = VisualChildren(panel).OfType<Button>().Where(button =>
                    AutomationProperties.GetAutomationId(button) == "LinkChooserSpace").ToArray();
                Check(card.CornerRadius.TopLeft == 14 && card.Padding.Left == 6 && card.Margin.Left == 32 &&
                    (SystemParameters.HighContrast || card.Effect is DropShadowEffect { BlurRadius: 24, ShadowDepth: 8 }),
                    "The chooser uses the launcher card edge, spacing and shadow.");
                var displayed = AutomationProperties.GetName(label);
                Check(panel.Title == "Open a link from Test app" && label.Text.Contains('…') &&
                    label.Text.EndsWith("/last-segment", StringComparison.Ordinal) && displayed == Address.Pretty(link.AbsoluteUri) &&
                    !displayed.Contains("private", StringComparison.Ordinal) && !displayed.Contains("fixture-", StringComparison.Ordinal),
                    "The chooser elides a long path in the middle and keeps credentials, query and fragment out of its accessible address.");
                Check(panel is { IsVisible: true, Link: not null, AlwaysShown: true } &&
                    AutomationProperties.GetName(always) == $"Always open {uri.Host} links here" &&
                    rows[panel.Marked].Padding == new Thickness(12, 4, 12, 4) &&
                    Status(rows[panel.Marked]) == "Selected" && !panel.Take(Key.Tab) &&
                    !panel.Take(Key.Tab, ModifierKeys.Shift),
                    "The marked row exposes its selection and both directions of native Tab traversal remain available.");
                panel.Take(Key.Space);
                Check(panel.Always, "Space toggles the accessible Always switch.");
                panel.Take(Key.Escape);
                Check(!panel.IsVisible && prefs.LinkChoices.Count == 0 && prefs.SpaceRoutes.Count == 1,
                    "Cancelling a link does not save a choice or a routing rule.");
            }
            finally
            {
                if (panel.Link != null) panel.Cancel(handBack: false);
            }
        }
        finally
        {
            while (app.PendingLinkChooser is { Link: not null } waiting) waiting.Cancel(handBack: false);
            (prefs.UsesSpaces, prefs.SendsLinksToSpaces, prefs.SpaceRoutes, prefs.SpaceForOtherLinks,
                prefs.LinkChoices, prefs.Look, prefs.AsksSpaceForLinks, prefs.OpenLinksInLittle, prefs.LinksFindTabs) = saved;
            prefs.OneWindowProfileOrder = order;
            if (window.Active != original) window.Select(original);
            window.RefreshPreferences();
        }

        static T Find<T>(DependencyObject root, string id) where T : FrameworkElement => VisualChildren(root)
            .OfType<T>().Single(item => AutomationProperties.GetAutomationId(item) == id);
        static string Status(DependencyObject item) => AutomationProperties.GetItemStatus(item);
        static void Click(Button button) => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        static void SelectMenu(Button picker, string name)
        {
            Click(picker);
            var menu = picker.ContextMenu!;
            var item = menu.Items.OfType<MenuItem>().Single(choice => Equals(choice.Header, name));
            item.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            menu.IsOpen = false;
        }
    }
}
