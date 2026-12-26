using System.Windows.Automation;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private static readonly object tileControl = new();

    private static bool OnTileControl(object source)
    {
        for (var item = source as Visual; item is not null; item = VisualTreeHelper.GetParent(item) as Visual)
            if (item is Button button) return button.DataContext == tileControl;
        return false;
    }

    private void AttachIconClose(Button tile, FrameworkElement content, Tab tab, bool middle)
    {
        var host = new Grid { Width = 24, Height = 24 };
        tile.Content = host;
        content.HorizontalAlignment = HorizontalAlignment.Center;
        content.VerticalAlignment = VerticalAlignment.Center;
        host.Children.Add(content);
        var size = middle ? 18 : 13;
        var close = Design.Button(Symbols.Draw("xmark", "Ink", middle ? 9 : 7),
            "Close " + tab.Label, () => CloseTab(tab), "Wash");
        close.DataContext = tileControl;
        close.Focusable = false;
        close.Click += (_, args) => args.Handled = true;
        close.MinHeight = close.Height = close.Width = size;
        close.Padding = new Thickness(0);
        close.Tag = new CornerRadius(size / 2.0);
        close.HorizontalAlignment = middle ? HorizontalAlignment.Center : HorizontalAlignment.Left;
        close.VerticalAlignment = middle ? VerticalAlignment.Center : VerticalAlignment.Top;
        if (!middle) close.Margin = new Thickness(-5, -5, 0, 0);
        close.Visibility = Visibility.Collapsed;
        host.Children.Add(close);
        int ticket = 0;
        tile.MouseEnter += async (_, _) =>
        {
            var current = ++ticket;
            if (!middle) await Task.Delay(500);
            if (closed || ticket != current || !tile.IsLoaded || !CanCloseTab(tab)) return;
            if (middle) content.Opacity = 0;
            close.Visibility = Visibility.Visible;
        };
        void Clear()
        {
            ticket++;
            content.Opacity = 1;
            close.Visibility = Visibility.Collapsed;
        }
        tile.MouseLeave += (_, _) => Clear();
        tile.Unloaded += (_, _) => Clear();
    }

    internal void ToggleMute(Tab tab)
    {
        if (!browser.Space.Tabs.Contains(tab)) return;
        tab.Muted = !tab.Muted;
        if (web.GetValueOrDefault(tab.Id)?.Core is { } core) core.IsMuted = tab.Muted;
        app.Dirty();
    }

    private FrameworkElement WithSpeaker(Tab tab, Border mark, bool tile)
    {
        if (Address.IsInternal(tab.Url)) return mark;
        var size = tile ? 13 : 11;
        var surface = new Canvas { Width = mark.Width, Height = mark.Height, VerticalAlignment = VerticalAlignment.Center };
        surface.Children.Add(mark);
        var button = Design.Button("", "", () => ToggleMute(tab), "Wash");
        button.DataContext = tileControl;
        button.Tag = new CornerRadius(size / 2.0);
        button.Focusable = false;
        button.Padding = new Thickness(0);
        button.MinHeight = button.Height = button.Width = size;
        button.Click += (_, args) => args.Handled = true;
        Canvas.SetLeft(button, mark.Width - size / 2.0 - 1);
        Canvas.SetTop(button, mark.Height - size / 2.0 - 1);
        surface.Children.Add(button);

        void Refresh()
        {
            button.Visibility = tab.ShowsSpeaker && web.GetValueOrDefault(tab.Id)?.Loading != true
                ? Visibility.Visible : Visibility.Collapsed;
            var text = tab.Muted ? "Unmute tab" : "Mute tab";
            button.ToolTip = text;
            AutomationProperties.SetName(button, text + " " + tab.Label);
            button.Content = Symbols.Draw(tab.Muted ? "speaker.slash.fill" : "speaker.wave.2.fill", "Ink", size * .57);
        }
        surface.Loaded += (_, _) => { tab.SoundChanged += Refresh; Refresh(); };
        surface.Unloaded += (_, _) => tab.SoundChanged -= Refresh;
        Refresh();
        return surface;
    }
}
