using System.Windows.Controls.Primitives;
using System.Windows.Markup;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace Search.Windows;

internal static class ChromeScrollbars
{
    private static readonly ComponentResourceKey TemplateKey = new(typeof(ChromeScrollbars), "OverlayScrollViewer");
    private static readonly ComponentResourceKey FadeKey = new(typeof(ChromeScrollbars), "Fade");
    private static readonly DependencyProperty FadeProperty = DependencyProperty.RegisterAttached("Fade", typeof(bool),
        typeof(ChromeScrollbars), new PropertyMetadata(false, (sender, _) => Presentation(sender)?.UpdatePreference()));
    private static readonly DependencyProperty PresentationProperty = DependencyProperty.RegisterAttached("Presentation",
        typeof(RailPresentation), typeof(ChromeScrollbars));
    private static readonly Lazy<ControlTemplate> Overlay = new(CreateTemplate);

    internal static void Install(ResourceDictionary resources, bool fade)
    {
        var type = typeof(ScrollViewer);
        var style = new Style(type, resources[type] as Style);
        style.Setters.Add(new Setter(Control.TemplateProperty, new DynamicResourceExtension(TemplateKey)));
        SetFade(resources, fade);
        UpdateTheme(resources);
        resources[type] = style;
    }

    internal static void UpdateTheme(ResourceDictionary resources)
    {
        if (SystemParameters.HighContrast) resources.Remove(TemplateKey);
        else resources[TemplateKey] = Overlay.Value;
    }

    internal static void SetFade(ResourceDictionary resources, bool fade) => resources[FadeKey] = fade;

    internal static void Use(ScrollViewer viewer)
    {
        // Explicit surfaces may sit inside a popup or use a scoped style. A
        // template supplied by the caller or its containing control takes precedence.
        var source = DependencyPropertyHelper.GetValueSource(viewer, Control.TemplateProperty).BaseValueSource;
        if (source is BaseValueSource.Default or BaseValueSource.DefaultStyle or BaseValueSource.DefaultStyleTrigger)
            viewer.SetResourceReference(Control.TemplateProperty, TemplateKey);
    }

    private static ControlTemplate CreateTemplate()
    {
        // Keep the original ScrollViewer parts and their bindings so WPF handles
        // IScrollInfo, offsets, routed commands, panning and automation.
        var template = (ControlTemplate)XamlReader.Parse($$"""
            <ControlTemplate TargetType="ScrollViewer"
              xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
              xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" xmlns:sys="clr-namespace:System;assembly=mscorlib">
              <ControlTemplate.Resources>
                <Style x:Key="Rail" TargetType="ScrollBar">
                  <Setter Property="OverridesDefaultStyle" Value="True" />
                  <Setter Property="Focusable" Value="False" />
                  <Setter Property="IsTabStop" Value="False" />
                  <Setter Property="Template">
                    <Setter.Value>
                      <ControlTemplate TargetType="ScrollBar">
                        <ControlTemplate.Resources>
                          <Style TargetType="RepeatButton">
                            <Setter Property="Focusable" Value="False" />
                            <Setter Property="IsTabStop" Value="False" />
                            <Setter Property="Template">
                              <Setter.Value>
                                <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent" /></ControlTemplate>
                              </Setter.Value>
                            </Setter>
                          </Style>
                        </ControlTemplate.Resources>
                        <Track x:Name="PART_Track" Orientation="{TemplateBinding Orientation}">
                          <Track.Resources>
                            <!-- WPF Track takes half the corresponding button metric as its minimum thumb length. -->
                            <sys:Double x:Key="{x:Static SystemParameters.HorizontalScrollBarButtonWidthKey}">{{Scrollbars.MinimumThumb * 2}}</sys:Double>
                            <sys:Double x:Key="{x:Static SystemParameters.VerticalScrollBarButtonHeightKey}">{{Scrollbars.MinimumThumb * 2}}</sys:Double>
                          </Track.Resources>
                          <Track.DecreaseRepeatButton>
                            <RepeatButton x:Name="Before" Command="ScrollBar.PageLeftCommand" />
                          </Track.DecreaseRepeatButton>
                          <Track.Thumb>
                            <Thumb Focusable="False" IsTabStop="False">
                              <Thumb.Template>
                                <ControlTemplate TargetType="Thumb">
                                  <Border Background="Transparent">
                                    <Border x:Name="Pill" Margin="1" Background="#99626262" BorderBrush="#70FFFFFF"
                                      BorderThickness="1" CornerRadius="4" />
                                  </Border>
                                  <ControlTemplate.Triggers>
                                    <Trigger Property="IsMouseOver" Value="True">
                                      <Setter TargetName="Pill" Property="Background" Value="#DD626262" />
                                      <Setter TargetName="Pill" Property="BorderBrush" Value="#A8FFFFFF" />
                                    </Trigger>
                                    <Trigger Property="IsDragging" Value="True">
                                      <Setter TargetName="Pill" Property="Background" Value="#EE626262" />
                                      <Setter TargetName="Pill" Property="BorderBrush" Value="#BFFFFFFF" />
                                    </Trigger>
                                  </ControlTemplate.Triggers>
                                </ControlTemplate>
                              </Thumb.Template>
                            </Thumb>
                          </Track.Thumb>
                          <Track.IncreaseRepeatButton>
                            <RepeatButton x:Name="After" Command="ScrollBar.PageRightCommand" />
                          </Track.IncreaseRepeatButton>
                        </Track>
                        <ControlTemplate.Triggers>
                          <Trigger Property="Orientation" Value="Vertical">
                            <Setter TargetName="PART_Track" Property="IsDirectionReversed" Value="True" />
                            <Setter TargetName="Before" Property="Command" Value="ScrollBar.PageUpCommand" />
                            <Setter TargetName="After" Property="Command" Value="ScrollBar.PageDownCommand" />
                          </Trigger>
                        </ControlTemplate.Triggers>
                      </ControlTemplate>
                    </Setter.Value>
                  </Setter>
                </Style>
              </ControlTemplate.Resources>
              <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                BorderThickness="{TemplateBinding BorderThickness}" SnapsToDevicePixels="{TemplateBinding SnapsToDevicePixels}">
                <Grid>
                  <ScrollContentPresenter x:Name="PART_ScrollContentPresenter" Margin="{TemplateBinding Padding}"
                    Content="{TemplateBinding Content}" ContentTemplate="{TemplateBinding ContentTemplate}"
                    ContentTemplateSelector="{TemplateBinding ContentTemplateSelector}" ContentStringFormat="{TemplateBinding ContentStringFormat}"
                    CanContentScroll="{TemplateBinding CanContentScroll}" CanHorizontallyScroll="False" CanVerticallyScroll="False" />
                  <ScrollBar x:Name="PART_VerticalScrollBar" Style="{StaticResource Rail}" Orientation="Vertical"
                    HorizontalAlignment="Right" Width="{{Scrollbars.Thickness}}" Minimum="0"
                    Maximum="{TemplateBinding ScrollableHeight}" ViewportSize="{TemplateBinding ViewportHeight}"
                    Value="{TemplateBinding VerticalOffset}" Visibility="{TemplateBinding ComputedVerticalScrollBarVisibility}" />
                  <ScrollBar x:Name="PART_HorizontalScrollBar" Style="{StaticResource Rail}" Orientation="Horizontal"
                    VerticalAlignment="Bottom" Height="{{Scrollbars.Thickness}}" Minimum="0"
                    Maximum="{TemplateBinding ScrollableWidth}" ViewportSize="{TemplateBinding ViewportWidth}"
                    Value="{TemplateBinding HorizontalOffset}" Visibility="{TemplateBinding ComputedHorizontalScrollBarVisibility}" />
                </Grid>
              </Border>
              <ControlTemplate.Triggers>
                <MultiTrigger>
                  <MultiTrigger.Conditions>
                    <Condition Property="ComputedVerticalScrollBarVisibility" Value="Visible" />
                    <Condition Property="ComputedHorizontalScrollBarVisibility" Value="Visible" />
                  </MultiTrigger.Conditions>
                  <Setter TargetName="PART_VerticalScrollBar" Property="Margin" Value="0,0,0,{{Scrollbars.Thickness}}" />
                  <Setter TargetName="PART_HorizontalScrollBar" Property="Margin" Value="0,0,{{Scrollbars.Thickness}},0" />
                </MultiTrigger>
              </ControlTemplate.Triggers>
            </ControlTemplate>
            """);
        var rail = (Style)template.Resources["Rail"];
        rail.Setters.Add(new Setter(FadeProperty, new DynamicResourceExtension(FadeKey)));
        rail.Setters.Add(new EventSetter(FrameworkElement.LoadedEvent, new RoutedEventHandler(RailLoaded)));
        rail.Setters.Add(new EventSetter(FrameworkElement.UnloadedEvent, new RoutedEventHandler(RailUnloaded)));
        return template;
    }

    private static RailPresentation? Presentation(DependencyObject sender) =>
        (RailPresentation?)sender.GetValue(PresentationProperty);

    private static void RailLoaded(object sender, RoutedEventArgs args)
    {
        if (sender is ScrollBar { TemplatedParent: ScrollViewer viewer } bar && Presentation(bar) == null)
            bar.SetValue(PresentationProperty, new RailPresentation(viewer, bar));
    }

    private static void RailUnloaded(object sender, RoutedEventArgs args)
    {
        var bar = (ScrollBar)sender;
        Presentation(bar)?.Dispose();
        bar.ClearValue(PresentationProperty);
    }

    private sealed class RailPresentation : IDisposable
    {
        private readonly ScrollViewer viewer;
        private readonly ScrollBar bar;
        private readonly DispatcherTimer idle;
        private bool Fades => (bool)bar.GetValue(FadeProperty);
        private bool InUse => bar.IsMouseOver || bar.IsMouseCaptureWithin;

        internal RailPresentation(ScrollViewer viewer, ScrollBar bar)
        {
            this.viewer = viewer;
            this.bar = bar;
            idle = new DispatcherTimer(DispatcherPriority.Background, bar.Dispatcher)
            {
                Interval = TimeSpan.FromMilliseconds(Scrollbars.IdleMilliseconds)
            };
            idle.Tick += Idled;
            viewer.ScrollChanged += Scrolled;
            bar.MouseEnter += PointerChanged;
            bar.MouseLeave += PointerChanged;
            bar.IsMouseCaptureWithinChanged += CaptureChanged;
            UpdatePreference();
        }

        internal void UpdatePreference()
        {
            idle.Stop();
            if (Fades && !InUse) Hide(animate: false);
            else Reveal();
        }

        private void Scrolled(object sender, ScrollChangedEventArgs args)
        {
            if (!Fades || !ReferenceEquals(args.OriginalSource, viewer) || !bar.IsVisible) return;
            var change = bar.Orientation == Orientation.Vertical ? args.VerticalChange : args.HorizontalChange;
            if (change == 0) return;
            Reveal();
            ArmIdle();
        }

        private void PointerChanged(object sender, MouseEventArgs args) => ArmIdle();
        private void CaptureChanged(object sender, DependencyPropertyChangedEventArgs args) => ArmIdle();

        private void ArmIdle()
        {
            idle.Stop();
            if (!Fades) return;
            if (InUse) Reveal();
            else idle.Start();
        }

        private void Idled(object? sender, EventArgs args)
        {
            idle.Stop();
            if (Fades && !InUse) Hide(animate: Design.MotionAllowed);
        }

        private void Reveal()
        {
            bar.BeginAnimation(UIElement.OpacityProperty, null);
            bar.Opacity = 1;
            bar.IsHitTestVisible = true;
        }

        private void Hide(bool animate)
        {
            var opacity = bar.Opacity;
            bar.BeginAnimation(UIElement.OpacityProperty, null);
            bar.Opacity = 0;
            bar.IsHitTestVisible = false;
            if (animate && opacity > 0)
                bar.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(opacity, 0,
                    TimeSpan.FromMilliseconds(Scrollbars.FadeMilliseconds)) { FillBehavior = FillBehavior.Stop });
        }

        public void Dispose()
        {
            idle.Stop();
            viewer.ScrollChanged -= Scrolled;
            bar.MouseEnter -= PointerChanged;
            bar.MouseLeave -= PointerChanged;
            bar.IsMouseCaptureWithinChanged -= CaptureChanged;
        }
    }
}
