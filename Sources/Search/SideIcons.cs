using System.Windows.Automation;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private static readonly object speakerMarker = new();

    private static bool OnSpeaker(object source)
    {
        for (var item = source as Visual; item is not null; item = VisualTreeHelper.GetParent(item) as Visual)
            if (item is Button button) return button.DataContext == speakerMarker;
        return false;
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
        var surface = new Canvas { Width = 16, Height = 16, VerticalAlignment = VerticalAlignment.Center };
        surface.Children.Add(mark);
        var button = Design.Button("", "", () => ToggleMute(tab), "Wash");
        button.DataContext = speakerMarker;
        button.Tag = new CornerRadius(size / 2.0);
        button.Focusable = false;
        button.Padding = new Thickness(0);
        button.MinHeight = button.Height = button.Width = size;
        button.Click += (_, args) => args.Handled = true;
        Canvas.SetLeft(button, 16 - size / 2.0 - 1);
        Canvas.SetTop(button, 16 - size / 2.0 - 1);
        surface.Children.Add(button);

        void Refresh()
        {
            button.Visibility = tab.ShowsSpeaker && web.GetValueOrDefault(tab.Id)?.Loading != true
                ? Visibility.Visible : Visibility.Collapsed;
            var text = tab.Muted ? "Unmute tab" : "Mute tab";
            button.ToolTip = text;
            AutomationProperties.SetName(button, text + " " + tab.Label);
            button.Content = Design.Icon(tab.Muted ? "\uE74F" : "\uE767", "Ink", size * .57);
        }
        surface.Loaded += (_, _) => { tab.SoundChanged += Refresh; Refresh(); };
        surface.Unloaded += (_, _) => tab.SoundChanged -= Refresh;
        Refresh();
        return surface;
    }
}
