using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static void ExerciseSiteCardControls()
    {
        var card = new StackPanel { Width = 318 };
        Design.Apply(card, Look.Light);
        var commands = 0;
        var command = SiteCardMenu.Command("Copy Address", () => commands++, "Ctrl+Shift+C");
        card.Children.Add(command);
        var separator = SiteCardMenu.Separator();
        card.Children.Add(separator);
        var changes = new List<bool>();
        SiteCardMenu.AddSwitch(card, "Developer Mode", false, toggle => changes.Add(toggle.IsChecked == true),
            SiteCardMenu.Shortcut("Ctrl+Alt+Shift+I"));
        SiteCardMenu.AddSwitch(card, "Block Ads and Trackers", false, _ => { },
            help: "Shield is paused in Privacy settings.", enabled: false);
        var zoom = 1.0;
        var steps = new ZoomControls("Zoom out", "Actual size", "Zoom in", () => zoom,
            direction => zoom = direction == 0 ? 1 : zoom + direction * .1, siteCard: true);
        card.Children.Add(SiteCardMenu.Row("Zoom", trailing: steps));

        card.Measure(new Size(318, double.PositiveInfinity));
        card.Arrange(new Rect(card.DesiredSize));
        card.UpdateLayout();
        var developer = (DockPanel)card.Children[2];
        var toggle = developer.Children.OfType<CheckBox>().Single();
        Check(command.ActualHeight == 24 && developer.ActualHeight == 24 && separator.ActualHeight == 11 &&
            command.Template.FindName("Surface", command) is Border { CornerRadius.TopLeft: 6 },
            "The site card uses compact menu rows and a rounded highlight.");
        Check(toggle.Template.FindName("Track", toggle) is Border { ActualWidth: 30, ActualHeight: 18 } &&
            toggle.TranslatePoint(new Point(toggle.ActualWidth, 0), card).X == card.ActualWidth - 16 &&
            AutomationProperties.GetName(toggle) == "Developer Mode",
            "The site card aligns its accessible capsule switch at the trailing inset.");
        var shield = ((DockPanel)card.Children[3]).Children.OfType<CheckBox>().Single();
        Check(!shield.IsEnabled && ToolTipService.GetShowOnDisabled(shield) &&
            AutomationProperties.GetHelpText(shield) == "Shield is paused in Privacy settings.",
            "A paused shield explains why the site switch is disabled.");

        var automation = (IToggleProvider)new CheckBoxAutomationPeer(toggle).GetPattern(PatternInterface.Toggle);
        automation.Toggle();
        automation.Toggle();
        Check(changes.SequenceEqual([true, false]), "The site switch reports each change, including through accessibility.");
        Press(command);
        Check(commands == 1, "The site card menu button invokes its command once.");

        var minus = (Button)steps.Children[0];
        var reset = (Button)steps.Children[1];
        var plus = (Button)steps.Children[2];
        Check(minus.ActualWidth == 22 && reset.ActualWidth == 44 && plus.ActualWidth == 22 && plus.ActualHeight == 18,
            "The site card zoom steps and percent use the compact menu sizes.");
        Press(plus);
        Check(reset.Content is TextBlock { Text: "110%" }, "Zoom in updates the visible percent.");
        Press(reset);
        Check(reset.Content is TextBlock { Text: "100%" }, "Pressing the percent restores actual size.");

        static void Press(Button button) => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
    }
}
