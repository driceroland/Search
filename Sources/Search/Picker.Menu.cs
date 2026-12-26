using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Markup;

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

    internal static void StylePopup(FrameworkElement anchor, ContextMenu menu)
    {
        menu.FontFamily = Design.SmallText;
        if (SystemParameters.HighContrast || menu.Items.OfType<MenuItem>().Any(item => item.HasItems)) return;
        // The popup is a separate presentation source. Resolve its brushes
        // from the owner, including a space's local appearance overrides.
        foreach (var key in new[] { "Ground", "Ink", "Hairline", "Wash", "Hover", "Muted" })
            if (anchor.TryFindResource(key) is Brush color) menu.Resources[key] = color;
        menu.Template = PopupSurface.Value;
        menu.FontSize = 12;
        menu.HasDropShadow = false;
        // Compensate for the transparent margins around the popup shadow.
        menu.HorizontalOffset = menu.Placement == PlacementMode.Left ? 10 : -10;
        menu.VerticalOffset = menu.Placement == PlacementMode.Bottom ? -4 : -7;
        foreach (var entry in menu.Items)
        {
            if (entry is MenuItem item) item.Template = MenuRow.Value;
            if (entry is Separator separator) separator.Template = Divider.Value;
        }
    }

    private static readonly Lazy<ControlTemplate> PopupSurface = new(() => (ControlTemplate)XamlReader.Parse("""
        <ControlTemplate TargetType="ContextMenu"
          xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
          xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
          <Grid Margin="10,7,10,14">
            <Border CornerRadius="9" Background="{TemplateBinding Background}" IsHitTestVisible="False">
              <Border.Effect>
                <DropShadowEffect BlurRadius="14" ShadowDepth="4" Direction="270" Opacity=".28" />
              </Border.Effect>
            </Border>
            <Border x:Name="MenuSurface" CornerRadius="9" BorderThickness="1" Padding="4"
              Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" MaxWidth="440">
              <ScrollViewer x:Name="MenuScroll" Focusable="False" MaxHeight="276"
                VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                <ItemsPresenter KeyboardNavigation.DirectionalNavigation="Cycle" />
              </ScrollViewer>
            </Border>
          </Grid>
        </ControlTemplate>
        """));

    private static readonly Lazy<ControlTemplate> Divider = new(() => (ControlTemplate)XamlReader.Parse("""
        <ControlTemplate TargetType="Separator" xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
          <Border Height="1" Margin="6,4" Background="{DynamicResource Hairline}" />
        </ControlTemplate>
        """));

    private static readonly Lazy<ControlTemplate> MenuRow = new(() => (ControlTemplate)XamlReader.Parse("""
        <ControlTemplate TargetType="MenuItem"
          xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
          xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
          <Border x:Name="Row" Background="Transparent" CornerRadius="5" MinHeight="24" Padding="6,2,7,2"
            TextElement.Foreground="{DynamicResource Ink}">
            <DockPanel ClipToBounds="True">
              <Grid DockPanel.Dock="Left" Width="16" Margin="0,0,4,0" VerticalAlignment="Center">
                <ContentPresenter x:Name="Icon" ContentSource="Icon" />
                <Path x:Name="Check" Width="10" Height="8" Visibility="Hidden"
                  Data="M 1,4 L 4,7 L 9,1" Stroke="{DynamicResource Ink}" StrokeThickness="1.25"
                  StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" />
              </Grid>
              <TextBlock DockPanel.Dock="Right" Text="{TemplateBinding InputGestureText}" Foreground="{DynamicResource Muted}"
                VerticalAlignment="Center" Margin="8,0,0,0" />
              <ContentPresenter ContentSource="Header" VerticalAlignment="Center" RecognizesAccessKey="False" />
            </DockPanel>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsChecked" Value="True">
              <Setter TargetName="Icon" Property="Visibility" Value="Hidden" />
              <Setter TargetName="Check" Property="Visibility" Value="Visible" />
              <Setter TargetName="Row" Property="Background" Value="{DynamicResource Hover}" />
            </Trigger>
            <Trigger Property="IsHighlighted" Value="True">
              <Setter TargetName="Row" Property="Background" Value="{DynamicResource Wash}" />
            </Trigger>
            <Trigger Property="IsEnabled" Value="False">
              <Setter TargetName="Row" Property="Opacity" Value=".55" />
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
        """));
}
