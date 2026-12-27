using System.Windows.Controls.Primitives;
using System.Windows.Markup;
using Drawing = System.Drawing;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal static class SearchMenu
{
    private readonly record struct Palette(byte Ground, byte Ink, byte Edge, byte Selection, byte Muted);

    private static readonly Palette Light = new(0xff, 0x17, 0xe2, 0xeb, 0x68);
    private static readonly Palette Dark = new(Design.DarkGround, Design.DarkInk, 0x39, 0x38, 0xa5);

    private static readonly Lazy<ResourceDictionary> Styles = new(() =>
    {
        var styles = (ResourceDictionary)XamlReader.Parse(MenuStyles);
        ((Style)styles[typeof(ContextMenu)]).Setters.Add(new Setter(Control.FontFamilyProperty, Design.SmallText));
        ((Style)styles["MenuViewportStyle"]).Setters.Add(new EventSetter(FrameworkElement.LoadedEvent,
            new RoutedEventHandler((sender, _) => ChromeScrollbars.Use((ScrollViewer)sender))));
        return styles;
    });

    internal static void Install()
    {
        // This also catches the editing menus WPF supplies for text fields.
        EventManager.RegisterClassHandler(typeof(ContextMenu), ContextMenu.OpenedEvent,
            new RoutedEventHandler((sender, args) =>
            {
                if (ReferenceEquals(sender, args.OriginalSource)) Apply((ContextMenu)sender);
            }));
    }

    internal static ContextMenu Create()
    {
        var menu = new ContextMenu { FontFamily = Design.SmallText };
        Apply(menu);
        return menu;
    }

    internal static void Apply(ContextMenu menu, FrameworkElement? anchor = null)
    {
        var surface = (Style)Styles.Value[typeof(ContextMenu)];
        var row = (Style)Styles.Value[typeof(MenuItem)];
        var divider = (Style)Styles.Value[typeof(Separator)];
        if (SystemParameters.HighContrast)
        {
            if (ReferenceEquals(menu.Style, surface))
            {
                menu.ClearValue(FrameworkElement.StyleProperty);
                menu.Resources.Remove(typeof(MenuItem));
                menu.Resources.Remove(MenuItem.SeparatorStyleKey);
                menu.Resources.Remove(SystemParameters.MenuPopupAnimationKey);
                foreach (var key in ThemeKeys) menu.Resources.Remove(key);
            }
            return;
        }
        if (menu.Style != null && !ReferenceEquals(menu.Style, surface)) return;

        anchor ??= menu.PlacementTarget as FrameworkElement;
        var ground = anchor?.TryFindResource("Ground") as Brush;
        var dark = ground is SolidColorBrush solid
            ? solid.Color.R + solid.Color.G + solid.Color.B < 3 * 128
            : Design.IsDark((Application.Current as App)?.Prefs.Look ?? Look.System);
        var palette = dark ? Dark : Light;
        Set("Ground", palette.Ground);
        Set("Ink", palette.Ink);
        Set("Hairline", palette.Edge);
        Set("Muted", palette.Muted);
        Set("Tile", palette.Selection);
        menu.Resources["MenuSelection"] = BrushFor(palette.Selection);
        menu.Resources["MenuGesture"] = BrushFor(palette.Muted);
        if (!Design.MotionAllowed) menu.Resources[SystemParameters.MenuPopupAnimationKey] = PopupAnimation.None;
        else menu.Resources.Remove(SystemParameters.MenuPopupAnimationKey);

        var cursor = Forms.Cursor.Position;
        if (menu.Placement is not (PlacementMode.Mouse or PlacementMode.MousePoint) &&
            anchor is { IsVisible: true } && PresentationSource.FromVisual(anchor) != null)
        {
            var point = anchor.PointToScreen(new Point(anchor.ActualWidth / 2, anchor.ActualHeight / 2));
            cursor = new Drawing.Point((int)point.X, (int)point.Y);
        }
        var area = Forms.Screen.FromPoint(cursor).WorkingArea;
        var dpi = VisualTreeHelper.GetDpi(anchor ?? menu);
        menu.Resources["MenuWidth"] = Math.Clamp(area.Width / dpi.DpiScaleX - 20, 1, 440);
        menu.Resources["MenuViewport"] = Math.Clamp(area.Height / dpi.DpiScaleY - 24, 1, 408);

        if (ReferenceEquals(menu.Style, surface)) return;
        menu.Resources[typeof(MenuItem)] = row;
        menu.Resources[MenuItem.SeparatorStyleKey] = divider;
        menu.Style = surface;

        void Set(string key, byte fallback) =>
            menu.Resources[key] = anchor?.TryFindResource(key) as Brush ?? BrushFor(fallback);
    }

    private static readonly string[] ThemeKeys =
        ["Ground", "Ink", "Hairline", "Muted", "Tile", "MenuSelection", "MenuGesture", "MenuWidth", "MenuViewport"];

    private static SolidColorBrush BrushFor(byte value)
    {
        var brush = new SolidColorBrush(Color.FromRgb(value, value, value));
        brush.Freeze();
        return brush;
    }

    internal static Forms.ContextMenuStrip CreateTray(Func<Look> look)
    {
        var menu = new Forms.ContextMenuStrip { ShowImageMargin = false };
        var light = new TrayRenderer(Light);
        var dark = new TrayRenderer(Dark);
        Refresh();
        menu.Opening += (_, _) => Refresh();
        return menu;

        void Refresh()
        {
            if (SystemParameters.HighContrast)
            {
                menu.RenderMode = Forms.ToolStripRenderMode.System;
                menu.BackColor = Drawing.SystemColors.Menu;
                menu.ForeColor = Drawing.SystemColors.MenuText;
                return;
            }
            var renderer = Design.IsDark(look()) ? dark : light;
            menu.Renderer = renderer;
            menu.BackColor = renderer.Surface;
            menu.ForeColor = renderer.Ink;
        }
    }

    private sealed class TrayRenderer(Palette palette) : Forms.ToolStripSystemRenderer
    {
        internal Drawing.Color Surface => Gray(palette.Ground);
        internal Drawing.Color Ink => Gray(palette.Ink);

        protected override void OnRenderToolStripBackground(Forms.ToolStripRenderEventArgs args)
        {
            using var brush = new Drawing.SolidBrush(Surface);
            args.Graphics.FillRectangle(brush, args.AffectedBounds);
        }

        protected override void OnRenderToolStripBorder(Forms.ToolStripRenderEventArgs args)
        {
            using var pen = new Drawing.Pen(Gray(palette.Edge));
            args.Graphics.DrawRectangle(pen, 0, 0, args.ToolStrip.Width - 1, args.ToolStrip.Height - 1);
        }

        protected override void OnRenderMenuItemBackground(Forms.ToolStripItemRenderEventArgs args)
        {
            if (!args.Item.Enabled || !(args.Item.Selected || args.Item.Pressed)) return;
            var bounds = args.Item.ContentRectangle;
            bounds.Inflate(0, -1);
            if (bounds.Width < 8 || bounds.Height < 8) return;
            using var path = new Drawing.Drawing2D.GraphicsPath();
            const int diameter = 8;
            path.AddArc(bounds.Left, bounds.Top, diameter, diameter, 180, 90);
            path.AddArc(bounds.Right - diameter, bounds.Top, diameter, diameter, 270, 90);
            path.AddArc(bounds.Right - diameter, bounds.Bottom - diameter, diameter, diameter, 0, 90);
            path.AddArc(bounds.Left, bounds.Bottom - diameter, diameter, diameter, 90, 90);
            path.CloseFigure();
            using var brush = new Drawing.SolidBrush(Gray(palette.Selection));
            var state = args.Graphics.Save();
            args.Graphics.SmoothingMode = Drawing.Drawing2D.SmoothingMode.AntiAlias;
            args.Graphics.FillPath(brush, path);
            args.Graphics.Restore(state);
        }

        protected override void OnRenderSeparator(Forms.ToolStripSeparatorRenderEventArgs args)
        {
            using var pen = new Drawing.Pen(Gray(palette.Edge));
            var y = args.Item.Height / 2;
            args.Graphics.DrawLine(pen, 7, y, args.Item.Width - 7, y);
        }

        protected override void OnRenderItemText(Forms.ToolStripItemTextRenderEventArgs args)
        {
            args.TextColor = args.Item.Enabled ? Ink : Gray(palette.Muted);
            base.OnRenderItemText(args);
        }

        protected override void OnRenderArrow(Forms.ToolStripArrowRenderEventArgs args)
        {
            args.ArrowColor = args.Item?.Enabled == true ? Ink : Gray(palette.Muted);
            base.OnRenderArrow(args);
        }

        private static Drawing.Color Gray(byte value) => Drawing.Color.FromArgb(value, value, value);
    }

    private const string MenuStyles = """
        <ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
          xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
          <Style x:Key="MenuFrame" TargetType="Border">
            <Setter Property="Background" Value="{DynamicResource Ground}" />
            <Setter Property="BorderBrush" Value="{DynamicResource Hairline}" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="CornerRadius" Value="9" />
            <Setter Property="Padding" Value="4" />
            <Setter Property="MinWidth" Value="132" />
            <Setter Property="MaxWidth" Value="{DynamicResource MenuWidth}" />
            <Setter Property="Effect">
              <Setter.Value>
                <DropShadowEffect BlurRadius="10" ShadowDepth="2" Direction="270" Opacity=".24" />
              </Setter.Value>
            </Setter>
          </Style>
          <Style x:Key="MenuViewportStyle" TargetType="ScrollViewer">
            <Setter Property="Focusable" Value="False" />
            <Setter Property="MaxHeight" Value="{DynamicResource MenuViewport}" />
            <Setter Property="VerticalScrollBarVisibility" Value="Auto" />
            <Setter Property="HorizontalScrollBarVisibility" Value="Disabled" />
          </Style>
          <Style TargetType="ContextMenu">
            <Setter Property="Background" Value="{DynamicResource Ground}" />
            <Setter Property="Foreground" Value="{DynamicResource Ink}" />
            <Setter Property="BorderBrush" Value="{DynamicResource Hairline}" />
            <Setter Property="FontSize" Value="12" />
            <Setter Property="HasDropShadow" Value="False" />
            <Setter Property="SnapsToDevicePixels" Value="True" />
            <Setter Property="Template">
              <Setter.Value>
                <ControlTemplate TargetType="ContextMenu">
                  <Border x:Name="MenuSurface" Margin="6,4,6,8" Style="{StaticResource MenuFrame}"
                    Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}">
                    <ScrollViewer x:Name="MenuScroll" Style="{StaticResource MenuViewportStyle}">
                      <ItemsPresenter KeyboardNavigation.DirectionalNavigation="Cycle" KeyboardNavigation.TabNavigation="Cycle" />
                    </ScrollViewer>
                  </Border>
                </ControlTemplate>
              </Setter.Value>
            </Setter>
          </Style>
          <Style TargetType="Separator">
            <Setter Property="Template">
              <Setter.Value>
                <ControlTemplate TargetType="Separator">
                  <Border Height="1" Margin="7,3" Background="{DynamicResource Hairline}" />
                </ControlTemplate>
              </Setter.Value>
            </Setter>
          </Style>
          <Style TargetType="MenuItem">
            <Setter Property="Foreground" Value="{DynamicResource Ink}" />
            <Setter Property="FocusVisualStyle" Value="{x:Null}" />
            <Setter Property="Template">
              <Setter.Value>
                <ControlTemplate TargetType="MenuItem">
                  <Grid>
                    <Border x:Name="Row" Background="Transparent" CornerRadius="5" MinHeight="24" Padding="6,2,7,2">
                      <DockPanel ClipToBounds="True">
                        <Grid DockPanel.Dock="Left" Width="16" Margin="0,0,6,0" VerticalAlignment="Center">
                          <ContentPresenter x:Name="MenuIcon" ContentSource="Icon" />
                          <Path x:Name="Check" Width="11" Height="9" Visibility="Hidden"
                            Data="M 1,4.5 L 4,7.5 L 10,1.5" Stroke="{TemplateBinding Foreground}" StrokeThickness="1.4"
                            StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" />
                        </Grid>
                        <Path x:Name="MenuArrow" DockPanel.Dock="Right" Width="6" Height="10" Margin="12,0,0,0"
                          VerticalAlignment="Center" Visibility="Collapsed" Data="M 1.5,1.5 L 4.5,5 L 1.5,8.5"
                          Stroke="{DynamicResource MenuGesture}" StrokeThickness="1.2"
                          StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" />
                        <TextBlock DockPanel.Dock="Right" Text="{TemplateBinding InputGestureText}" Foreground="{DynamicResource MenuGesture}"
                          VerticalAlignment="Center" Margin="12,0,0,0" x:Name="Gesture" />
                        <ContentPresenter ContentSource="Header" VerticalAlignment="Center" RecognizesAccessKey="True" />
                      </DockPanel>
                    </Border>
                    <Popup x:Name="PART_Popup" AllowsTransparency="True" Focusable="False" Placement="Right"
                      PlacementTarget="{Binding RelativeSource={RelativeSource TemplatedParent}}"
                      PopupAnimation="{DynamicResource {x:Static SystemParameters.MenuPopupAnimationKey}}"
                      IsOpen="{Binding IsSubmenuOpen, RelativeSource={RelativeSource TemplatedParent}}">
                      <Border x:Name="SubmenuSurface" Margin="5,3,5,7" Style="{StaticResource MenuFrame}">
                        <ScrollViewer x:Name="SubmenuScroll" Style="{StaticResource MenuViewportStyle}">
                          <ItemsPresenter KeyboardNavigation.DirectionalNavigation="Cycle" KeyboardNavigation.TabNavigation="Cycle" />
                        </ScrollViewer>
                      </Border>
                    </Popup>
                  </Grid>
                  <ControlTemplate.Triggers>
                    <Trigger Property="InputGestureText" Value="">
                      <Setter TargetName="Gesture" Property="Visibility" Value="Collapsed" />
                    </Trigger>
                    <Trigger Property="HasItems" Value="True">
                      <Setter TargetName="MenuArrow" Property="Visibility" Value="Visible" />
                    </Trigger>
                    <Trigger Property="IsChecked" Value="True">
                      <Setter TargetName="MenuIcon" Property="Visibility" Value="Hidden" />
                      <Setter TargetName="Check" Property="Visibility" Value="Visible" />
                    </Trigger>
                    <Trigger Property="IsHighlighted" Value="True">
                      <Setter TargetName="Row" Property="Background" Value="{DynamicResource MenuSelection}" />
                    </Trigger>
                    <Trigger Property="IsSubmenuOpen" Value="True">
                      <Setter TargetName="Row" Property="Background" Value="{DynamicResource MenuSelection}" />
                    </Trigger>
                    <Trigger Property="IsEnabled" Value="False">
                      <Setter TargetName="Row" Property="Opacity" Value=".55" />
                    </Trigger>
                  </ControlTemplate.Triggers>
                </ControlTemplate>
              </Setter.Value>
            </Setter>
          </Style>
        </ResourceDictionary>
        """;
}
