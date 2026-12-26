using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private HiddenPanelSpot? hiddenPanelSpot;
    private Border? hiddenPanel;

    internal bool CloseHiddenPanel()
    {
        if (hiddenPanel == null || !overlay.Children.Contains(hiddenPanel)) return false;
        DismissOverlay();
        return true;
    }

    private void ShowHidden()
    {
        if (CloseHiddenPanel() || (peek ?? ActivePage) is not { } page || Curtain.Host(page.Source) is not { } host) return;
        page.CancelPicker();
        var panel = new StackPanel();
        var head = new DockPanel { Margin = new Thickness(8, 2, 0, 5) };
        var close = Design.Button("×", "Close hidden elements", DismissOverlay);
        DockPanel.SetDock(close, Dock.Right);
        head.Children.Add(close);
        var title = Design.Text(host, size: 15);
        title.FontWeight = FontWeights.SemiBold;
        head.Children.Add(title);
        panel.Children.Add(head);
        var caption = Design.Text("", "Muted", 12);
        caption.Margin = new Thickness(8, 6, 8, 6);
        panel.Children.Add(caption);
        var rows = new StackPanel();
        panel.Children.Add(new ScrollViewer { Content = rows, MaxHeight = 320, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        var footer = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(4, 8, 4, 4) };
        footer.Children.Add(Design.ActionPill("Hide something…", "Hide something", () =>
        {
            DismissOverlay();
            ExecuteCommand("hide");
        }, filled: true));
        var restoreAll = Design.ActionPill("Restore all", "Restore all hidden elements", () =>
        {
            _ = page.RestoreHidden(host);
            DismissOverlay();
            Status("Everything is back");
        });
        restoreAll.Margin = new Thickness(8, 0, 0, 0);
        footer.Children.Add(restoreAll);
        panel.Children.Add(footer);

        Veil? preview = null;
        void EndPreview()
        {
            if (preview == null) return;
            preview = null;
            _ = page.PreviewHidden(host, null);
        }
        void Draw()
        {
            rows.Children.Clear();
            var items = page.HiddenHere(host);
            caption.Text = items.Count == 0 ? "Nothing is hidden here." : "Hidden on this site — rest on a line to see it";
            restoreAll.Visibility = items.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
            foreach (var veil in items)
            {
                var row = new DockPanel { Margin = new Thickness(8, 6, 8, 6), Background = Brushes.Transparent };
                var restore = Design.Button("Restore", "Restore " + veil.Label, () =>
                {
                    preview = null;
                    _ = page.RestoreHidden(host, veil);
                    Draw();
                });
                DockPanel.SetDock(restore, Dock.Right);
                row.Children.Add(restore);
                var info = new StackPanel();
                info.Children.Add(Design.Text(veil.Label));
                if (!string.IsNullOrEmpty(veil.Note)) info.Children.Add(Design.Text(veil.Note, "Muted", 11.5));
                row.Children.Add(info);
                row.MouseEnter += (_, _) =>
                {
                    preview = veil;
                    _ = page.PreviewHidden(host, veil);
                };
                row.MouseLeave += (_, _) => { if (preview == veil) EndPreview(); };
                rows.Children.Add(row);
            }
        }
        Draw();
        ShowCard(panel, width: HiddenPanelSpot.Width);
        if (panel.Parent is not Border card) return;
        hiddenPanel = card;
        AutomationProperties.SetName(card, "Hidden elements on " + host);
        var spot = hiddenPanelSpot ?? HiddenPanelSpot.Open(page.HiddenHere(host));
        var strip = top && Prefs.NarrowStrip ? 36 : 52;
        void Position(double dx = 0, double dy = 0)
        {
            spot = spot.Kept(dx, dy, ActualWidth, ActualHeight, strip);
            card.HorizontalAlignment = spot.Leading ? HorizontalAlignment.Left : HorizontalAlignment.Right;
            var edge = HiddenPanelSpot.Margin + Math.Abs(spot.X);
            card.Margin = new Thickness(spot.Leading ? edge : 0, strip + 8 + spot.Y, spot.Leading ? 0 : edge, 0);
        }

        Point? start = null;
        card.MouseLeftButtonDown += (_, args) =>
        {
            if (args.OriginalSource is ButtonBase) return;
            start = args.GetPosition(overlay);
            card.CaptureMouse();
        };
        card.MouseMove += (_, args) =>
        {
            if (!card.IsMouseCaptured || start is not { } point) return;
            var now = args.GetPosition(overlay);
            var delta = now - point;
            if (delta.Length < 3) return;
            Position(delta.X, delta.Y);
            hiddenPanelSpot = spot;
            start = now;
        };
        card.MouseLeftButtonUp += (_, _) => { start = null; card.ReleaseMouseCapture(); };
        void Resize(object? sender, SizeChangedEventArgs args) => Position();
        SizeChanged += Resize;
        card.Unloaded += (_, _) =>
        {
            SizeChanged -= Resize;
            EndPreview();
            if (hiddenPanel == card) hiddenPanel = null;
        };
        Position();
    }
}
