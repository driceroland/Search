using System.Windows.Automation;
using System.Windows.Data;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private const int OpenedIconControlWidth = 30;
    private static readonly Lazy<ControlTemplate> OpenedIconButton = new(CreateOpenedIconButtonTemplate);

    private void ConfigureOpenedIconRow(Button button, Tab tab, FrameworkElement mark, bool selected, bool pinTile)
    {
        // The badge was built in the normal row. Move it into the icon's
        // fixed cell so toggling the pill never moves the badge or its title.
        if (mark.Parent is Panel previous) previous.Children.Remove(mark);
        if (ReferenceEquals(button.Content, mark)) button.Content = null;

        var pill = Prefs.OpenedIconPills;
        var right = Prefs.SidebarOnRight;
        var gutter = (Metrics.iconColumn - Metrics.iconTile) / 2;
        button.Template = OpenedIconButton.Value;
        button.Width = double.NaN;
        button.Height = Metrics.iconTile;
        button.Padding = new Thickness(0);
        button.Margin = new Thickness(Math.Max(0, gutter - sidebar.Margin.Left), 0,
            Math.Max(0, gutter - sidebar.Margin.Right), pinTile && tab.SharedPinUrl is not null ? 2 : 4);
        AutomationProperties.SetAutomationId(button, "OpenedIconRow-" + tab.Id);

        var row = new Grid();
        var ground = new Border { CornerRadius = new CornerRadius(9), IsHitTestVisible = false };
        if (pill) row.Children.Add(ground);
        if (pill && browser.Selection.Contains(tab.Id))
        {
            var outline = new Border
            {
                CornerRadius = ground.CornerRadius, BorderThickness = new Thickness(1),
                IsHitTestVisible = false, Opacity = .35
            };
            Design.Use(outline, Border.BorderBrushProperty, "Ink");
            row.Children.Add(outline);
        }

        var line = new DockPanel { LastChildFill = true };
        row.Children.Add(line);
        button.Content = row;
        var tile = new Grid { Width = Metrics.iconTile, Background = Brushes.Transparent };
        DockPanel.SetDock(tile, right ? Dock.Right : Dock.Left);
        if (!pill)
        {
            if (pinTile)
            {
                ground.BorderThickness = new Thickness(Metrics.iconTile * 1.25 / 34);
                ground.SetBinding(Border.BorderBrushProperty, new Binding(nameof(Button.BorderBrush)) { Source = button });
            }
            tile.Children.Add(ground);
        }
        mark.HorizontalAlignment = HorizontalAlignment.Center;
        mark.VerticalAlignment = VerticalAlignment.Center;
        tile.Children.Add(mark);
        line.Children.Add(tile);
        AutomationProperties.SetAutomationId(tile, "OpenedIconTile-" + tab.Id);

        var delete = tab.Pinned && Prefs.PinCrossDeletes;
        var canClose = browser.Space.Tabs.Contains(tab) &&
            PinIconHome.ShowsClose(tab.IsPin, !CanCloseTab(tab), delete);
        if (pill)
        {
            if (canClose)
            {
                var name = (delete ? "Delete pin " : "Close ") + tab.Label;
                var cross = OpenedIconAction(tab.IsPin && !delete ? "\uE738" : "\uE711", name,
                    () => CloseTab(tab, single: delete, deletePin: delete), OpenedIconControlWidth, Metrics.iconTile);
                cross.Visibility = Visibility.Hidden;
                DockPanel.SetDock(cross, right ? Dock.Left : Dock.Right);
                line.Children.Add(cross);
                void ShowCross(bool show) => cross.Visibility = show ? Visibility.Visible : Visibility.Hidden;
                button.MouseEnter += (_, _) => ShowCross(true);
                button.MouseLeave += (_, _) => ShowCross(false);
                button.Loaded += (_, _) => ShowCross(button.IsMouseOver);
            }
            if (!Address.IsInternal(tab.Url))
            {
                var speaker = OpenedIconAction("\uE767", "Mute tab " + tab.Label,
                    () => ToggleMute(tab), OpenedIconControlWidth, Metrics.iconTile);
                DockPanel.SetDock(speaker, right ? Dock.Left : Dock.Right);
                line.Children.Add(speaker);

                void RefreshSpeaker()
                {
                    var text = tab.Muted ? "Unmute tab" : "Mute tab";
                    AutomationProperties.SetName(speaker, text + " " + tab.Label);
                    speaker.ToolTip = text;
                    ((Border)speaker.Content).Child = Symbols.Draw(tab.Muted ? "speaker.slash.fill" : "speaker.wave.2.fill", "Ink", 10);
                    speaker.Visibility = tab.ShowsSpeaker && web.GetValueOrDefault(tab.Id)?.Loading != true
                        ? Visibility.Visible : Visibility.Collapsed;
                }

                speaker.Loaded += (_, _) => { tab.SoundChanged += RefreshSpeaker; RefreshSpeaker(); };
                speaker.Unloaded += (_, _) => tab.SoundChanged -= RefreshSpeaker;
                RefreshSpeaker();
            }
        }
        else if (Prefs.HasIconClose(tab, Active) && canClose)
            AttachOpenedTileCross(tile, mark, tab, right);

        var label = Design.Text(tab.Label, "Muted", Prefs.RoomyTabs ? 14 : 12.5);
        label.Margin = right ? new Thickness(5, 0, 8, 0) : new Thickness(8, 0, 5, 0);
        label.TextAlignment = right ? TextAlignment.Right : TextAlignment.Left;
        ApplyTidyGlint(label, tab);
        line.Children.Add(label);
        AutomationProperties.SetAutomationId(label, "OpenedIconTitle-" + tab.Id);

        void PaintGround(bool hovering)
        {
            if (selected || hovering || !pill && pinTile)
                Design.Use(ground, Border.BackgroundProperty, selected ? "Wash" : hovering ? "Hover" : "Tile");
            else ground.Background = Brushes.Transparent;
        }

        void PaintTitle(bool hovering)
        {
            var sleeping = tab.IsPin ? PinLooksAsleep(tab) : tab.PutDown ||
                web.GetValueOrDefault(tab.Id)?.Core?.IsSuspended == true;
            Design.Use(label, TextBlock.ForegroundProperty, selected || hovering || Prefs.HighContrastTabs ? "Ink" :
                Prefs.DimSleepingTabs && sleeping ? "Faint" : "Muted");
        }

        var hoverSurface = pill ? (FrameworkElement)button : tile;
        var hoverTitle = pill ? (FrameworkElement)button : label;
        hoverSurface.MouseEnter += (_, _) => PaintGround(true);
        hoverSurface.MouseLeave += (_, _) => PaintGround(false);
        hoverTitle.MouseEnter += (_, _) => PaintTitle(true);
        hoverTitle.MouseLeave += (_, _) => PaintTitle(false);
        PaintGround(false);
        PaintTitle(false);
    }

    private void AttachOpenedTileCross(Grid tile, FrameworkElement mark, Tab tab, bool right)
    {
        var middle = Prefs.IconCloseInMiddle && tab == Active;
        var size = middle ? 18 : 13;
        var cross = OpenedIconAction("\uE711", "Close " + tab.Label, () => CloseTab(tab), size, size);
        cross.HorizontalAlignment = middle ? HorizontalAlignment.Center : right ? HorizontalAlignment.Right : HorizontalAlignment.Left;
        cross.VerticalAlignment = middle ? VerticalAlignment.Center : VerticalAlignment.Top;
        cross.Visibility = Visibility.Hidden;
        tile.Children.Add(cross);

        var ticket = 0;
        tile.MouseEnter += async (_, _) =>
        {
            var current = ++ticket;
            if (!middle) await Task.Delay(500);
            if (closed || ticket != current || !tile.IsLoaded || !CanCloseTab(tab)) return;
            cross.Visibility = Visibility.Visible;
            if (middle) mark.Visibility = Visibility.Hidden;
        };
        void Clear()
        {
            ticket++;
            cross.Visibility = Visibility.Hidden;
            mark.Visibility = Visibility.Visible;
        }
        tile.MouseLeave += (_, _) => Clear();
        tile.Unloaded += (_, _) => Clear();
    }

    private static Button OpenedIconAction(string glyph, string name, Action action, double width, double height)
    {
        var face = new Border
        {
            Width = Math.Min(15, width), Height = Math.Min(15, height), CornerRadius = new CornerRadius(8),
            Child = Symbols.Draw(glyph, "Ink", 8), HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center, IsHitTestVisible = false
        };
        Design.Use(face, Border.BackgroundProperty, "Wash");
        var button = Design.Button(face, name, action);
        button.Template = OpenedIconButton.Value;
        button.Padding = new Thickness(0);
        button.DataContext = tileControl;
        button.Click += (_, args) => args.Handled = true;
        button.Focusable = false;
        button.MinHeight = button.Height = height;
        button.Width = width;
        button.MouseEnter += (_, _) => Design.Use(face, Border.BackgroundProperty, "Hover");
        button.MouseLeave += (_, _) => Design.Use(face, Border.BackgroundProperty, "Wash");
        return button;
    }

    private static ControlTemplate CreateOpenedIconButtonTemplate()
    {
        var surface = new FrameworkElementFactory(typeof(Grid));
        surface.SetValue(Panel.BackgroundProperty, Brushes.Transparent);
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetValue(FrameworkElement.MarginProperty, new TemplateBindingExtension(Control.PaddingProperty));
        surface.AppendChild(presenter);
        var focus = new FrameworkElementFactory(typeof(Border), "FocusOutline");
        focus.SetValue(Border.CornerRadiusProperty, new CornerRadius(9));
        focus.SetValue(Border.BorderThicknessProperty, new Thickness(1));
        focus.SetValue(Border.BorderBrushProperty, new TemplateBindingExtension(Control.BorderBrushProperty));
        focus.SetValue(UIElement.IsHitTestVisibleProperty, false);
        surface.AppendChild(focus);
        var template = new ControlTemplate(typeof(Button)) { VisualTree = surface };
        var focused = new Trigger { Property = UIElement.IsKeyboardFocusedProperty, Value = true };
        focused.Setters.Add(new Setter(Border.BorderBrushProperty, new DynamicResourceExtension("Muted"), "FocusOutline"));
        template.Triggers.Add(focused);
        return template;
    }
}
