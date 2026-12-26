using System.Windows.Markup;

namespace Search.Windows;

internal static partial class SearchPicker
{
    internal static void Apply(ComboBox picker)
    {
        picker.SetCurrentValue(ComboBox.IsEditableProperty, false);
        picker.SetCurrentValue(FrameworkElement.MinHeightProperty, 24d);
        picker.SetCurrentValue(FrameworkElement.HeightProperty, 24d);
        picker.SetCurrentValue(Control.FontFamilyProperty, Design.SmallText);
        picker.SetCurrentValue(Control.FontSizeProperty, 12d);
        picker.FocusVisualStyle = null;
        Design.Use(picker, Control.ForegroundProperty, "Ink");
        if (picker.ItemContainerStyle == null && picker.ItemContainerStyleSelector == null)
            picker.ItemContainerStyle = Rows.Value;
        picker.Template = ClosedAndPopup.Value;
    }

    // Keep the popup in the ComboBox template so its child tree resolves dynamic
    // brushes through the same window and responds to resource changes while open.
    private static readonly Lazy<ControlTemplate> ClosedAndPopup = new(() => (ControlTemplate)XamlReader.Parse("""
        <ControlTemplate TargetType="ComboBox"
          xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
          xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
          <Grid KeyboardNavigation.TabNavigation="Once">
            <Border x:Name="Surface" CornerRadius="6" BorderThickness=".5" UseLayoutRounding="False"
              Background="{DynamicResource Wash}" BorderBrush="{DynamicResource Hairline}" />
            <DockPanel x:Name="Label" Margin="8,0" IsHitTestVisible="False" ClipToBounds="True">
              <Path DockPanel.Dock="Right" Width="8" Height="11" Margin="6,0,0,0" VerticalAlignment="Center"
                Data="M 1,3.8 L 4,1 L 7,3.8 M 1,7.2 L 4,10 L 7,7.2" Stroke="{DynamicResource Muted}"
                StrokeThickness="1.1" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" />
              <ContentPresenter x:Name="SelectedContent" VerticalAlignment="Center" ClipToBounds="True"
                Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                ContentTemplateSelector="{TemplateBinding ItemTemplateSelector}"
                ContentStringFormat="{TemplateBinding SelectionBoxItemStringFormat}" />
            </DockPanel>
            <ToggleButton ClickMode="Press" Focusable="False" IsTabStop="False"
              IsChecked="{Binding IsDropDownOpen, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}">
              <ToggleButton.Template>
                <ControlTemplate TargetType="ToggleButton"><Border Background="Transparent" /></ControlTemplate>
              </ToggleButton.Template>
            </ToggleButton>
            <Popup x:Name="PART_Popup" AllowsTransparency="True" Placement="Bottom" HorizontalOffset="-10" VerticalOffset="-4"
              PlacementTarget="{Binding RelativeSource={RelativeSource TemplatedParent}}"
              IsOpen="{Binding IsDropDownOpen, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}">
              <Grid Margin="10,7,10,14">
                <Border CornerRadius="9" Background="{DynamicResource Ground}" IsHitTestVisible="False">
                  <Border.Effect>
                    <DropShadowEffect BlurRadius="14" ShadowDepth="4" Direction="270" Opacity=".28" />
                  </Border.Effect>
                </Border>
                <Border x:Name="MenuSurface" CornerRadius="9" BorderThickness=".5" Padding="5"
                  Background="{DynamicResource Ground}" BorderBrush="{DynamicResource Hairline}"
                  MinWidth="{TemplateBinding ActualWidth}" MaxWidth="440" MaxHeight="{TemplateBinding MaxDropDownHeight}">
                  <AdornerDecorator>
                    <ScrollViewer x:Name="MenuScroll" ClipToBounds="True" Focusable="False" MaxHeight="276"
                      CanContentScroll="{TemplateBinding ScrollViewer.CanContentScroll}"
                      VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                      <ItemsPresenter x:Name="ItemsPresenter" KeyboardNavigation.DirectionalNavigation="Contained" />
                    </ScrollViewer>
                  </AdornerDecorator>
                </Border>
              </Grid>
            </Popup>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True">
              <Setter TargetName="Surface" Property="Background" Value="{DynamicResource Hover}" />
            </Trigger>
            <Trigger Property="IsDropDownOpen" Value="True">
              <Setter TargetName="Surface" Property="Background" Value="{DynamicResource Hover}" />
              <Setter TargetName="Surface" Property="BorderBrush" Value="{DynamicResource Muted}" />
            </Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True">
              <Setter TargetName="Surface" Property="BorderBrush" Value="{DynamicResource Muted}" />
            </Trigger>
            <Trigger Property="IsEnabled" Value="False">
              <Setter TargetName="Surface" Property="Opacity" Value=".55" />
              <Setter TargetName="Label" Property="Opacity" Value=".55" />
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
        """));

    private static readonly Lazy<Style> Rows = new(() => (Style)XamlReader.Parse("""
        <Style TargetType="ComboBoxItem" xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
          xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
          <Setter Property="OverridesDefaultStyle" Value="True" />
          <Setter Property="Foreground" Value="{DynamicResource Ink}" />
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="ComboBoxItem">
                <Border x:Name="Row" Background="Transparent" CornerRadius="5" MinHeight="24" Padding="6,2,7,2">
                  <DockPanel ClipToBounds="True">
                    <Path x:Name="Check" DockPanel.Dock="Left" Width="10" Height="8" Margin="0,0,6,0"
                      Data="M 1,4 L 4,7 L 9,1" Stretch="None" Stroke="{TemplateBinding Foreground}" StrokeThickness="1.25"
                      StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"
                      VerticalAlignment="Center" Visibility="Hidden" />
                    <ContentPresenter VerticalAlignment="Center" />
                  </DockPanel>
                </Border>
                <ControlTemplate.Triggers>
                  <Trigger Property="IsSelected" Value="True">
                    <Setter TargetName="Row" Property="Background" Value="{DynamicResource Hover}" />
                    <Setter TargetName="Check" Property="Visibility" Value="Visible" />
                  </Trigger>
                  <Trigger Property="IsHighlighted" Value="True">
                    <Setter TargetName="Row" Property="Background" Value="{DynamicResource Wash}" />
                  </Trigger>
                  <Trigger Property="IsEnabled" Value="False">
                    <Setter TargetName="Row" Property="Opacity" Value=".55" />
                  </Trigger>
                </ControlTemplate.Triggers>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
        </Style>
        """));
}
