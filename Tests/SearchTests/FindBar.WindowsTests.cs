using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using GlyphPath = System.Windows.Shapes.Path;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseFindBar(BrowserWindow window, string origin, CancellationToken token)
    {
        var before = window.Active;
        var prefs = window.Prefs;
        var preferences = (prefs.InstantMotion, prefs.FindCenters);
        var tab = window.OpenTab(origin + "/find-bar-fixture");
        var page = window.GetPage(tab);
        var view = page.FindView;
        Border? Pill() => VisualChildren(window).OfType<Border>().SingleOrDefault(item =>
            AutomationProperties.GetName(item) == "Find bar");
        Button Step(string label) => VisualChildren(Pill()!).OfType<Button>().Single(button =>
            AutomationProperties.GetName(button) == label);
        Border? Bubble() => (Pill()?.Parent as Canvas)?.Children.OfType<Border>()
            .SingleOrDefault(item => item.Child is Border { Background: ImageBrush });
        TextBlock Status() => VisualChildren(Pill()!).OfType<TextBlock>().Single(item =>
            AutomationProperties.GetAutomationId(item) == "Find result status");

        static Rect Bounds(FrameworkElement element, UIElement ancestor) =>
            new(element.TranslatePoint(new Point(), ancestor), element.RenderSize);
        static Color ColorOf(Brush brush) => ((SolidColorBrush)brush).Color;
        static void Click(Button button) => button.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));

        async Task Until(Func<bool> condition, string description)
        {
            for (var n = 0; n < 100; n++)
            {
                if (condition()) return;
                await Task.Delay(20, token);
            }
            Check(false, description);
        }

        void CheckPlacement(double fieldWidth, TextBox field)
        {
            var pill = Bounds(Pill()!, window);
            var viewport = Bounds(view, window);
            Check(Math.Abs(pill.Height - 40) <= 1 && Math.Abs(pill.Top - viewport.Top - 12) <= 1 &&
                Math.Abs(viewport.Right - pill.Right - 14) <= 1 && pill.Left >= viewport.Left - 1 &&
                Math.Abs(field.ActualWidth - fieldWidth) <= 1,
                "The 40-point Find capsule uses the release's page-corner insets and field width.");
        }

        try
        {
            prefs.InstantMotion = true;
            prefs.FindCenters = false;
            await WaitFor(page, "/find-bar-fixture", token);
            await page.Execute("""
                document.body.innerHTML = '<p>Orchid orchid orchid</p>' +
                  '<p id="ending" style="margin:2400px 0">endingword</p>';
                """);
            window.ExecuteCommand("find");
            await Idle(window, token);
            var pill = Pill()!;
            var field = VisualChildren(pill).OfType<TextBox>().Single(box =>
                AutomationProperties.GetName(box) == "Find on page");
            var prompt = VisualChildren(pill).OfType<TextBlock>().Single(item => item.Text == "Find on page");
            var previous = Step("Previous match");
            var next = Step("Next match");
            var options = Step("Search options");
            var close = Step("Close Find on Page");
            CheckPlacement(160, field);
            Check(pill.Opacity == 1 && pill.RenderTransform.Value.IsIdentity && field.FontSize == 12.5 &&
                prompt.Visibility == Visibility.Visible && Status().Visibility == Visibility.Collapsed,
                "Reduced motion shows the stationary pill with the plain, empty field.");
            foreach (var button in new[] { previous, next, options, close })
            {
                var buttonBounds = Bounds(button, window);
                var point = new Point(buttonBounds.Left + 12, buttonBounds.Top + 12);
                var hit = window.InputHitTest(point);
                Check(buttonBounds.Width == 24 && buttonBounds.Height == 24 && button.Content is GlyphPath &&
                    (hit == button || hit is DependencyObject child && button.IsAncestorOf(child)),
                    "Each Find icon has a 24-point interactive target.");
            }

            view.Width = 270;
            await Idle(window, token);
            CheckPlacement(160, field);
            Check(!previous.IsVisible && !next.IsVisible && options.IsVisible && close.IsVisible,
                "A narrow pane keeps options and close, and hides the two step buttons.");
            view.ClearValue(FrameworkElement.WidthProperty);
            await Idle(window, token);
            Check(previous.IsVisible && next.IsVisible, "The step buttons return as the pane widens.");

            field.Text = "orchid";
            await Until(() => Status().Text == "1 of 3", "The Find status reports the initial match.");
            var source = PresentationSource.FromVisual(field)!;
            PlainInput(() => field.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, source, Environment.TickCount, Key.Enter)
            {
                RoutedEvent = Keyboard.PreviewKeyDownEvent
            }));
            await Until(() => Status().Text == "2 of 3", "Enter advances the match from the Find field.");
            Check(window.RunShortcut(Key.F3, ModifierKeys.Shift), "Shift+F3 steps back.");
            await Until(() => Status().Text == "1 of 3", "The reverse shortcut returns to the first match.");
            field.Select(1, 2);
            Click(next);
            await Until(() => Status().Text == "2 of 3", "The Next control advances the match.");
            Check(field.SelectionStart == 1 && field.SelectionLength == 2, "Stepping preserves the field selection.");
            window.ExecuteCommand("find");
            await Idle(window, token);
            Check(Pill() == pill && field.SelectionLength == field.Text.Length &&
                (!window.IsActive || field.IsKeyboardFocused), "Reopening Find selects the query in the existing field.");

            var menu = options.ContextMenu!;
            Click(options);
            await Idle(window, token);
            Check(menu.IsOpen && ReferenceEquals(menu.PlacementTarget, options) && menu.FontFamily == Design.SmallText &&
                (SystemParameters.HighContrast ||
                    menu.Template.FindName("MenuSurface", menu) is Border { CornerRadius.TopLeft: 9 }),
                "Search options opens a themed dropdown under its button.");
            var casing = menu.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Match case"));
            casing.IsChecked = true;
            casing.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent, casing));
            menu.IsOpen = false;
            await Until(() => Status().Text == "1 of 2", "The search menu applies match case.");
            var glyph = (GlyphPath)options.Content;
            Check(ReferenceEquals(glyph.Fill, window.FindResource("Ink")), "The options glyph shows that a switch is on.");

            Design.Apply(window, Look.Dark);
            if (!SystemParameters.HighContrast)
                Check(ColorOf(pill.Background) == Color.FromRgb(25, 25, 25) &&
                    ColorOf(glyph.Fill) == Color.FromRgb(236, 236, 236) && prompt.Opacity == .3,
                    "The open capsule and selected options use the dark theme.");
            field.Text = "missingword";
            await Until(() => Status().Text == "No matches", "The Find status distinguishes a miss.");
            if (!SystemParameters.HighContrast)
                Check(ColorOf(Status().Foreground) == Color.FromArgb(204, 255, 0, 0) &&
                    VisualChildren(pill).OfType<Border>().Any(edge => edge.BorderBrush is SolidColorBrush brush &&
                        brush.Color == Color.FromArgb(89, 255, 0, 0) && edge.Opacity == 1),
                    "A miss uses the release's red status and hairline at reduced motion.");

            prefs.FindCenters = true;
            field.Text = "endingword";
            await Until(() => Status().Text == "1 of 1", "Find locates the last match.");
            Check(await page.Execute("Math.abs(ending.getBoundingClientRect().top + 9 - innerHeight / 2) < 14") == "true",
                "With reduced motion the last match lands at the viewport center before the status updates.");
            await Until(() => Bubble() != null, "Find shows the captured match callout.");
            var bubble = Bubble()!;
            Check(!bubble.IsHitTestVisible && bubble.RenderTransform.Value.IsIdentity && bubble.Opacity == 1 &&
                bubble.Child is Border { Background: ImageBrush { ImageSource.IsFrozen: true } } &&
                bubble.Width < view.ActualWidth, "The cropped picture is stationary and passes input through.");
            view.RaiseEvent(new MouseWheelEventArgs(Mouse.PrimaryDevice, Environment.TickCount, 120)
            {
                RoutedEvent = Mouse.PreviewMouseWheelEvent
            });
            Check(Bubble() == null, "Wheel input immediately dismisses the match callout.");
            Click(close);
            await Idle(window, token);
            Check(Pill() == null, "Closing Find removes the pill.");
            Check(!window.IsActive || view.IsKeyboardFocusWithin || await page.Execute("document.hasFocus()") == "true",
                "Closing Find returns focus to the page.");
        }
        finally
        {
            (prefs.InstantMotion, prefs.FindCenters) = preferences;
            Design.Apply(window, prefs.Look);
            view.ClearValue(FrameworkElement.WidthProperty);
            if (Pill() != null) window.RunShortcut(Key.Escape, ModifierKeys.None);
            if (window.Active == tab) window.ExecuteCommand("closeTab");
            if (before != null) window.Select(before);
        }
    }
}
