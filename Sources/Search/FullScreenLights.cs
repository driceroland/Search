using System.Windows.Automation;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    // Keep the same Windows caption buttons and stack them in the icon strip.
    // The middle button exits full screen without changing the saved zoom state.
    private StackPanel MakeFullScreenControls(bool vertical)
    {
        var buttons = new StackPanel
        {
            Orientation = vertical ? Orientation.Vertical : Orientation.Horizontal,
            HorizontalAlignment = vertical ? HorizontalAlignment.Center : HorizontalAlignment.Left
        };
        if (!Prefs.LightsInFullScreen) return buttons;
        void Add(string glyph, string name, Action run, bool close = false)
        {
            var button = Design.Button(Design.Icon(glyph, "Muted", 9.5), name, run, close: close);
            button.Width = 29;
            button.MinHeight = vertical ? 23 : 26;
            button.Padding = new Thickness(0);
            buttons.Children.Add(button);
        }
        Add("\uE921", "Minimize", () => SystemCommands.MinimizeWindow(this));
        Add("\uE923", "Exit full screen", ToggleFullScreen);
        Add("\uE8BB", "Close", () => SystemCommands.CloseWindow(this), true);
        return buttons;
    }

    private readonly FullScreenEscape escapeSequence = new();
    private readonly DispatcherTimer fullScreenTimer = new();
    private Border? fullScreenMessage;
    private object? reminderTarget;

    internal bool ShowingFullScreenReminder => reminderTarget != null;

    private void HideFullScreenMessage()
    {
        fullScreenTimer.Stop();
        if (fullScreenMessage?.Parent is Panel host) host.Children.Remove(fullScreenMessage);
        fullScreenMessage = null;
        reminderTarget = null;
    }

    private void ResetFullScreenEscape()
    {
        HideFullScreenMessage();
        escapeSequence.Reset();
    }

    private void FullScreenTimerTick(object? sender, EventArgs args)
    {
        if (fullScreenMessage?.IsMouseOver == true && reminderTarget == null) return;
        HideFullScreenMessage();
    }

    private void RevealFullScreenExit(Point point)
    {
        if (fullScreenMessage != null || point.Y > 3 || point.Y < 0 ||
            !fullScreen && fullScreenPage == null) return;
        var panel = fullScreenLayer ?? root;
        if (Math.Abs(point.X - panel.ActualWidth / 2) <= 165) ShowFullScreenMessage();
    }

    // Render trusted UI above the composition surface, including the actual
    // site's name on entry. The page cannot hide or restyle this exit button.
    private void ShowFullScreenMessage(object? reminder = null)
    {
        HideFullScreenMessage();
        reminderTarget = reminder;
        var panel = fullScreenLayer ?? root;
        var line = new StackPanel { Orientation = Orientation.Horizontal };
        var pill = new Border
        {
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top,
            Child = line, Background = new SolidColorBrush(Color.FromArgb(238, 29, 29, 31)),
            CornerRadius = new CornerRadius(14), Padding = new Thickness(15, 9, 15, 9),
            Margin = new Thickness(8, 10, 8, 0), IsHitTestVisible = reminder == null,
            BorderBrush = new SolidColorBrush(Color.FromArgb(64, 255, 255, 255)), BorderThickness = new Thickness(1)
        };
        static TextBlock Text(string text) => new()
        {
            Text = text, Foreground = Brushes.White, VerticalAlignment = VerticalAlignment.Center,
            FontSize = 14, MaxWidth = 340, TextTrimming = TextTrimming.CharacterEllipsis
        };
        if (reminder != null)
        {
            AutomationProperties.SetName(pill, FullScreenEscape.Reminder);
            AutomationProperties.SetLiveSetting(pill, AutomationLiveSetting.Assertive);
            line.Children.Add(Text("Press "));
            line.Children.Add(new Border
            {
                BorderBrush = Brushes.Silver, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(4),
                Padding = new Thickness(5, 1, 5, 1), Child = Text("Esc")
            });
            line.Children.Add(Text(" again to exit full screen"));
        }
        else
        {
            if (fullScreenPage?.Source is { Scheme: "https" or "http" } site)
                line.Children.Add(Text(site.IdnHost + " is now full screen   "));
            var exit = Design.Button("Exit full screen", "Leave full screen", ToggleFullScreen);
            exit.Background = Brushes.White;
            exit.Foreground = Brushes.Black;
            exit.Padding = new Thickness(10, 4, 10, 4);
            exit.Cursor = Cursors.Hand;
            line.Children.Add(exit);
        }
        fullScreenMessage = pill;
        Panel.SetZIndex(pill, 200);
        panel.Children.Add(pill);
        fullScreenTimer.Interval = TimeSpan.FromMilliseconds(reminder != null ? FullScreenEscape.WithinMilliseconds : 3000);
        fullScreenTimer.Start();
    }

    private bool KeepFullScreenRepeat(Key key) => key == Key.Escape &&
        (fullScreen && Prefs.EscapeTwice || fullScreenPage != null && fullScreenVideo == null);

    private bool KeepFullScreenKeyUp(Key key) => key == Key.Escape && escapeSequence.ConsumeKeyUp();

    private bool EscapeWindowFullScreen()
    {
        if (!fullScreen) return false;
        if (escapeSequence.ShouldLeave(this, Environment.TickCount64, Prefs.EscapeTwice))
            LeaveWindowFullScreen();
        else ShowFullScreenMessage(this);
        return true;
    }
}
