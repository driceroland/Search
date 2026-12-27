using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls.Primitives;
using System.Windows.Threading;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExercisePicker(CancellationToken token)
    {
        var choices = Enumerable.Range(1, 24).Select(number => new PickerChoice($"Choice {number}")).ToArray();
        var picker = new ComboBox
        {
            ItemsSource = choices, DisplayMemberPath = nameof(PickerChoice.Title), SelectedIndex = 0,
            MinHeight = 28, Width = 150, MaxDropDownHeight = 115, HorizontalAlignment = HorizontalAlignment.Left
        };
        var selectionChanges = 0;
        picker.SelectionChanged += (_, _) => selectionChanges++;
        AutomationProperties.SetName(picker, "Fixture choice");
        SearchPicker.Apply(picker);

        var window = new Window
        {
            Width = 260, Height = 180, ShowInTaskbar = false,
            Content = new StackPanel { Margin = new Thickness(12), Children = { picker } }
        };
        Design.Apply(window, Look.Dark);
        try
        {
            window.Show();
            await Ready();
            var surface = Part<Border>("Surface");
            Check(!picker.IsEditable && picker.ActualHeight == 24 && picker.FontSize == 12 &&
                picker.FontFamily == Design.SmallText && surface.CornerRadius == new CornerRadius(6) &&
                surface.BorderThickness == new Thickness(.5) && ReferenceEquals(picker.ItemsSource, choices) &&
                ReferenceEquals(picker.SelectedItem, choices[0]) && selectionChanges == 0 && ShowsChoice(choices[0]),
                "A styled ComboBox keeps its source, selection and display member and uses the compact picker geometry.");

            var peer = UIElementAutomationPeer.CreatePeerForElement(picker);
            Check(peer is ComboBoxAutomationPeer && peer.GetName() == "Fixture choice" &&
                peer.GetPattern(PatternInterface.Selection) is ISelectionProvider &&
                peer.GetPattern(PatternInterface.ExpandCollapse) is IExpandCollapseProvider,
                "The picker keeps the native ComboBox name, selection and expand/collapse automation.");

            picker.Focus();
            Check(picker.IsKeyboardFocused && Equals(surface.BorderBrush, window.Resources["Hairline"]),
                "The picker retains keyboard focus without permanently changing the control border.");
            Press(Key.Down);
            Check(ReferenceEquals(picker.SelectedItem, choices[1]) && selectionChanges == 1 && ShowsChoice(choices[1]),
                "The native Down key changes the display member and raises SelectionChanged once.");

            Press(Key.F4);
            await Ready();
            var popup = Part<Popup>("PART_Popup");
            var menu = Part<Border>("MenuSurface");
            var scroll = Part<ScrollViewer>("MenuScroll");
            var selected = (ComboBoxItem)picker.ItemContainerGenerator.ContainerFromIndex(1);
            var unselected = (ComboBoxItem)picker.ItemContainerGenerator.ContainerFromIndex(0);
            var check = (UIElement)selected.Template.FindName("Check", selected);
            Check(picker.IsDropDownOpen && popup.IsOpen && ReferenceEquals(popup.PlacementTarget, picker) &&
                PresentationSource.FromVisual(menu) != null && menu.CornerRadius == new CornerRadius(9) &&
                menu.ActualHeight <= picker.MaxDropDownHeight && menu.ActualWidth >= picker.ActualWidth &&
                scroll.ClipToBounds && scroll.ScrollableHeight > 0 && check.Visibility == Visibility.Visible &&
                ((UIElement)unselected.Template.FindName("Check", unselected)).Visibility == Visibility.Hidden,
                "F4 opens a rounded and scrollable native popup with a check on the selected row.");

            var darkGround = menu.Background;
            Check(Equals(darkGround, window.Resources["Ground"]) && Equals(selected.Foreground, window.Resources["Ink"]),
                "An open picker resolves brushes from its own window.");
            Design.Apply(window, Look.Light);
            await Ready();
            Check(popup.IsOpen && Equals(menu.Background, window.Resources["Ground"]) &&
                Equals(menu.BorderBrush, window.Resources["Hairline"]) && Equals(selected.Foreground, window.Resources["Ink"]) &&
                (SystemParameters.HighContrast || !Equals(darkGround, menu.Background)),
                "Changing the window theme updates menu and item brushes while the popup stays open.");

            Press(Key.Down);
            var highlighted = (ComboBoxItem)picker.ItemContainerGenerator.ContainerFromIndex(2);
            var row = (Border)highlighted.Template.FindName("Row", highlighted);
            Check(highlighted.IsHighlighted && Equals(row.Background, window.Resources["Wash"]) &&
                ReferenceEquals(picker.SelectedItem, choices[1]),
                "Moving through the open menu highlights the next row and keeps the committed choice.");

            scroll.ScrollToEnd();
            await Ready();
            Check(scroll.VerticalOffset > 0, "The native menu scrolls to items below the viewport.");
            Press(Key.Escape);
            await Ready();
            Check(!picker.IsDropDownOpen && !popup.IsOpen && picker.IsKeyboardFocused && selectionChanges == 1,
                "Escape dismisses the menu, restores focus and preserves the selection.");

            picker.IsEnabled = false;
            Check(surface.Opacity < 1 && peer?.IsEnabled() == false,
                "Disabling the native picker dims it and reports it as disabled to automation.");
        }
        finally
        {
            window.Close();
        }

        T Part<T>(string name) where T : DependencyObject => (T)picker.Template.FindName(name, picker);
        bool ShowsChoice(PickerChoice value)
        {
            var content = Part<ContentPresenter>("SelectedContent");
            content.ApplyTemplate();
            return VisualChildren(content).OfType<TextBlock>().Any(label => label.Text == value.Title);
        }
        void Press(Key key) => picker.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,
            PresentationSource.FromVisual(picker)!, Environment.TickCount, key) { RoutedEvent = Keyboard.KeyDownEvent });
        Task Ready() => window.Dispatcher.InvokeAsync(window.UpdateLayout, DispatcherPriority.ApplicationIdle, token).Task;
    }

    private sealed record PickerChoice(string Title);
}
