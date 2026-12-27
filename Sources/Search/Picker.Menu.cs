using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SearchPicker
{
    // Swift's menu pickers commit on invocation. In particular, arrowing past
    // a site in the styles menu must never execute its Remove action.
    internal static Button MenuButton(string name, TextBlock value, Func<ContextMenu> choices)
    {
        var line = new DockPanel();
        var arrows = new System.Windows.Shapes.Path
        {
            Data = Geometry.Parse("M 1,3.8 L 4,1 L 7,3.8 M 1,7.2 L 4,10 L 7,7.2"),
            Width = 8, Height = 11, Margin = new Thickness(6, 0, 0, 0),
            StrokeThickness = 1.1, StrokeStartLineCap = PenLineCap.Round,
            StrokeEndLineCap = PenLineCap.Round, StrokeLineJoin = PenLineJoin.Round,
            VerticalAlignment = VerticalAlignment.Center
        };
        Design.Use(arrows, System.Windows.Shapes.Shape.StrokeProperty, "Muted");
        DockPanel.SetDock(arrows, Dock.Right);
        line.Children.Add(arrows);
        line.Children.Add(value);
        Button? button = null;
        button = Design.Button(line, name, Open, "Wash");
        button.FontSize = 12;
        button.Padding = new Thickness(7, 0, 7, 0);
        button.MinHeight = button.Height = 24;
        button.Tag = new CornerRadius(6);
        Design.Use(button, Control.BorderBrushProperty, "Hairline");
        button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        AutomationProperties.SetItemStatus(button, value.Text);
        button.PreviewKeyDown += (_, args) =>
        {
            var key = args.Key == Key.System ? args.SystemKey : args.Key;
            if (key != Key.F4 && !(key == Key.Down && Keyboard.Modifiers.HasFlag(ModifierKeys.Alt))) return;
            args.Handled = true;
            Open();
        };
        return button;

        void Open()
        {
            if (button!.ContextMenu is { IsOpen: true }) return;
            var menu = choices();
            button.ContextMenu = menu;
            menu.MinWidth = button.ActualWidth + 20;
            Design.ShowMenu(button, menu);
            if (menu.Items.OfType<MenuItem>().FirstOrDefault(item => item.IsChecked) is { } current)
            {
                current.Focus();
                current.BringIntoView();
            }
        }
    }
}
