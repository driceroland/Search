using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Documents;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using GlyphPath = System.Windows.Shapes.Path;

namespace Search.Windows;

internal sealed partial class TabPage
{
    internal WebView2CompositionControl FindView => control;
}

internal sealed partial class BrowserWindow
{
    private FindPill? findPill;
    private TextBox? findBox => findPill?.Field;
    private WebView2CompositionControl? FindTarget => (peek ?? ActivePage)?.FindView ?? CurrentMarkdown?.FindView;
    private CoreWebView2? findCore;
    private PageFindSession? findSession;
    private bool findLoading;
    private ulong? findNavigation;
    private bool showFindIndicator;

    private void OpenFind()
    {
        if (Active?.Url == Address.Settings) { settings?.FocusSearch(); return; }
        if (FindTarget is not { IsVisible: true, CoreWebView2: not null }) return;
        DismissOverlay();
        if (findPill == null)
        {
            findTerm = "";
            findPill = new FindPill(this);
            root.Children.Insert(root.Children.IndexOf(overlay), findPill.Layer);
            findPill.Layer.LayoutUpdated += PositionFind;
            PositionFind(null, EventArgs.Empty);
        }
        var field = findPill.Field;
        void FocusField()
        {
            field.Focus();
            field.SelectAll();
        }
        FocusField();
        if (!field.IsKeyboardFocused)
            _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
            {
                if (findBox == field && !field.IsKeyboardFocused) FocusField();
            });
    }

    private void PositionFind(object? sender, EventArgs args)
    {
        if (closed || findPill == null) return;
        var target = FindTarget;
        if (target?.CoreWebView2 != findCore) _ = FindText();
        if (target == null || !target.IsVisible || !root.IsAncestorOf(target))
        {
            findPill.Indicator.Dismiss();
            findPill.Visibility = Visibility.Hidden;
            return;
        }
        var origin = target.TranslatePoint(new Point(), root);
        findPill.Position(origin, target.ActualWidth, root.ActualWidth);
    }

    private Task FindText() => AskFind(null, showIndicator: false);
    private void FindAgain(bool previous) => _ = AskFind(previous, showIndicator: true);

    private async Task AskFind(bool? previous, bool showIndicator)
    {
        var pill = findPill;
        if (pill == null || closed) return;
        var core = FindTarget?.CoreWebView2;
        if (core != findCore)
        {
            ReleaseFind();
            if (core != null)
            {
                findCore = core;
                findLoading = (peek ?? ActivePage)?.Loading == true;
                core.NavigationStarting += FindStarting;
                core.NavigationCompleted += FindCompleted;
            }
        }
        if (core == null || findLoading) return;

        var empty = string.IsNullOrWhiteSpace(findTerm);
        if (empty && findSession == null) { pill.PendingAnswer(); return; }
        var session = findSession ??= new PageFindSession(core, app.Runtime);
        var queue = session.Requests;
        var changed = queue.Set(empty ? new("") : new(findTerm!, pill.MatchCase, pill.WholeWords));
        if (changed) pill.PendingAnswer();
        if (!empty && previous is { } back) queue.Move(back);
        else if (!changed) return;
        pill.Indicator.Dismiss();
        showFindIndicator = showIndicator;
        if (session.Busy) return;
        session.Busy = true;
        try
        {
            while (findSession == session && queue.Take() is { } request)
            {
                var result = await session.Update(request, Prefs.FindCenters, !FindIndicator.Animates(Prefs));
                if (findSession != session || core != FindTarget?.CoreWebView2) break;
                if (result.Stale || request.Generation != queue.Generation) continue;
                if (request.Search.Query.Length == 0) continue;
                pill.Answer(result);
                if (!queue.Pending && showFindIndicator && Prefs.FindCenters &&
                    result.Mark is { } mark && FindTarget is { } target)
                    _ = pill.Indicator.Show(target, mark);
            }
        }
        finally { session.Busy = false; }
    }

    private void FindStarting(object? sender, CoreWebView2NavigationStartingEventArgs args)
    {
        if (args.Cancel || sender != findCore) return;
        findLoading = true;
        findNavigation = args.NavigationId;
        ResetSearch();
    }

    private void FindCompleted(object? sender, CoreWebView2NavigationCompletedEventArgs args)
    {
        if (sender != findCore || findNavigation is { } pending && pending != args.NavigationId ||
            (peek ?? ActivePage)?.Loading == true) return;
        findLoading = false;
        findNavigation = null;
        _ = FindText();
    }

    private void ResetSearch()
    {
        findPill?.Indicator.Dismiss();
        findPill?.ResetAnswer();
        if (findSession != null) _ = findSession.Clear();
        findSession = null;
    }

    // A changed tab retires the document and its pending replies, retaining the field and switches.
    private void ReleaseFind()
    {
        ResetSearch();
        if (findCore != null)
        {
            try
            {
                findCore.NavigationStarting -= FindStarting;
                findCore.NavigationCompleted -= FindCompleted;
            }
            catch (Exception error) when (error is InvalidOperationException or COMException) { }
        }
        findCore = null;
        findLoading = false;
        findNavigation = null;
    }

    private void CloseFind()
    {
        if (findPill is not { } pill) return;
        pill.Layer.LayoutUpdated -= PositionFind;
        pill.CloseOptions();
        ReleaseFind();
        root.Children.Remove(pill.Layer);
        findPill = null;
        findTerm = null;
        if (closed) return;
        if ((peek ?? ActivePage) is { } target) target.FocusPage();
        else CurrentMarkdown?.FindView.Focus();
    }

    private sealed class FindPill : Border
    {
        private const double ButtonSize = 24;
        private const double Gap = 6;
        private const double RightInset = 14;
        private static readonly Brush MissedInk = Red(204);
        private static readonly Brush MissedEdge = Red(89);
        private static readonly ControlTemplate PlainField = FieldTemplate();
        private readonly Preferences prefs;
        private readonly TextBlock status = Design.Text("", "Muted", 10);
        private readonly TextBlock prompt = Design.Text("Find on page", "Ink", 12.5);
        private readonly Border outline = new() { IsHitTestVisible = false, CornerRadius = new(20), BorderThickness = new(1) };
        private readonly Border missOutline = new()
        {
            IsHitTestVisible = false, CornerRadius = new(20), BorderThickness = new(1), BorderBrush = MissedEdge, Opacity = 0
        };
        private readonly ContextMenu menu = SearchMenu.Create();
        private readonly MenuItem casing = new() { Header = "Match case", IsCheckable = true };
        private readonly MenuItem words = new() { Header = "Whole words", IsCheckable = true };
        private readonly Button previous;
        private readonly Button next;
        private readonly Button options;
        private readonly Button close;
        private readonly StackPanel line = new() { Orientation = Orientation.Horizontal };
        private readonly Grid entry = new() { ClipToBounds = true };
        private double paneWidth = double.NaN;
        private double inset = RightInset;
        private bool presented;
        private bool nativeFallback;
        private bool missed;
        private bool red;

        internal Canvas Layer { get; } = new();
        internal FindIndicator Indicator { get; }
        internal TextBox Field { get; } = Design.Entry("Find on page");
        internal bool MatchCase => casing.IsChecked;
        internal bool WholeWords => words.IsChecked;

        internal FindPill(BrowserWindow browser)
        {
            prefs = browser.Prefs;
            Indicator = new FindIndicator(Layer, prefs);
            Layer.Children.Add(this);
            Height = 40;
            CornerRadius = new CornerRadius(20);
            Design.Use(this, BackgroundProperty, "Ground");
            Design.Use(outline, BorderBrushProperty, "Hairline");
            if (!SystemParameters.HighContrast)
                Effect = new DropShadowEffect { ShadowDepth = 5, Direction = 270, BlurRadius = 18, Opacity = .10 };
            AutomationProperties.SetName(this, "Find bar");

            Child = new Grid { Children = { line, outline, missOutline } };
            line.Children.Add(entry);
            prompt.IsHitTestVisible = false;
            Field.MinHeight = 0;
            Field.VerticalAlignment = VerticalAlignment.Center;
            Field.Padding = Field.BorderThickness = new Thickness(0);
            Field.Background = Brushes.Transparent;
            Field.FontSize = 12.5;
            Field.Template = PlainField;
            AutomationProperties.SetHelpText(Field, "Type text to search this page. Press Enter to find the next match.");
            entry.Children.Add(prompt);
            entry.Children.Add(Field);
            Field.TextChanged += (_, _) =>
            {
                browser.findTerm = Field.Text;
                prompt.Visibility = Field.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
                _ = browser.AskFind(null, showIndicator: true);
            };
            Field.PreviewKeyDown += (_, args) =>
            {
                if (args.Key != Key.Enter) return;
                browser.FindAgain(!FindBar.Forward(Keyboard.Modifiers.HasFlag(ModifierKeys.Shift)));
                args.Handled = true;
            };
            status.Visibility = Visibility.Collapsed;
            status.FontWeight = FontWeights.Medium;
            status.Margin = new Thickness(6, 0, 0, 0);
            Typography.SetNumeralAlignment(status, FontNumeralAlignment.Tabular);
            AutomationProperties.SetAutomationId(status, "Find result status");
            AutomationProperties.SetLiveSetting(status, AutomationLiveSetting.Polite);
            line.Children.Add(status);

            Button Step(Geometry glyph, string title, string help, Action run, bool dots = false)
            {
                var mark = new GlyphPath { Data = glyph, Width = 10, Height = 10, IsHitTestVisible = false };
                if (dots) Design.Use(mark, GlyphPath.FillProperty, "Muted");
                else
                {
                    Design.Use(mark, GlyphPath.StrokeProperty, "Muted");
                    mark.StrokeThickness = 1.25;
                    mark.StrokeStartLineCap = mark.StrokeEndLineCap = PenLineCap.Round;
                    mark.StrokeLineJoin = PenLineJoin.Round;
                }
                var button = Design.Button(mark, title, run);
                button.Padding = new Thickness(0);
                button.Width = button.Height = button.MinHeight = ButtonSize;
                button.ToolTip = help;
                AutomationProperties.SetHelpText(button, help);
                // Pointer activation keeps the field's caret. Tab users can still focus every control.
                button.PreviewGotKeyboardFocus += (_, args) =>
                {
                    if (Field.IsKeyboardFocused && Mouse.LeftButton == MouseButtonState.Pressed)
                        args.Handled = true;
                };
                line.Children.Add(button);
                return button;
            }
            previous = Step(Geometry.Parse("M1.65,6.65 L5,3.35 8.35,6.65"), "Previous match",
                "Previous match (Shift+F3)", () => browser.FindAgain(true));
            next = Step(Geometry.Parse("M1.65,3.35 L5,6.65 8.35,3.35"), "Next match",
                "Next match (F3)", () => browser.FindAgain(false));
            var ellipsis = new GeometryGroup();
            foreach (var x in new[] { 1.2, 5, 8.8 })
                ellipsis.Children.Add(new EllipseGeometry(new Point(x, 5), .95, .95));
            casing.ToolTip = "Match uppercase and lowercase letters exactly.";
            words.ToolTip = "Match complete words. This option is unavailable for PDF pages.";
            menu.SetBinding(Control.BackgroundProperty, new Binding(nameof(Background)) { Source = this });
            menu.SetBinding(Control.ForegroundProperty, new Binding(nameof(Field.Foreground)) { Source = Field });
            menu.SetBinding(Control.BorderBrushProperty, new Binding(nameof(BorderBrush)) { Source = outline });
            foreach (var item in new[] { casing, words })
            {
                item.Click += (_, _) => _ = browser.AskFind(null, showIndicator: true);
                menu.Items.Add(item);
            }
            var returnToField = false;
            options = Step(ellipsis, "Search options", "Search options", () =>
            {
                returnToField = Field.IsKeyboardFocused;
                SearchMenu.Apply(menu, this);
                menu.IsOpen = true;
            }, dots: true);
            AutomationProperties.SetHelpText(options, "Choose whether to match case or whole words.");
            menu.PlacementTarget = options;
            menu.Placement = PlacementMode.Bottom;
            options.ContextMenu = menu;
            menu.Closed += (_, _) =>
            {
                if (!returnToField) return;
                returnToField = false;
                _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
                {
                    if (browser.findPill == this && browser.IsActive && !menu.IsOpen &&
                        (Keyboard.FocusedElement == options || Keyboard.FocusedElement == browser ||
                         Keyboard.FocusedElement == null)) Field.Focus();
                });
            };
            close = Step(Geometry.Parse("M1.9,1.9 L8.1,8.1 M8.1,1.9 L1.9,8.1"), "Close Find on Page",
                "Close the find field and clear its selection.", browser.CloseFind);
        }

        internal void CloseOptions() => menu.IsOpen = false;

        internal void PendingAnswer() => SetAnswer(null, false);

        internal void ResetAnswer()
        {
            nativeFallback = false;
            PendingAnswer();
        }

        internal void Answer(PageFind.Result result)
        {
            nativeFallback = result.NativeFallback;
            SetAnswer(result.Status(Field.Text, WholeWords), result.Missed(WholeWords));
        }

        private void SetAnswer(string? text, bool isMiss)
        {
            var announce = text is not null && text != status.Text;
            status.Text = text ?? "";
            status.ToolTip = text;
            status.Visibility = text == null ? Visibility.Collapsed : Visibility.Visible;
            AutomationProperties.SetName(status, status.Text);
            missed = isMiss;
            ApplyFeedback();
            words.IsEnabled = !nativeFallback || WholeWords;
            Design.Use((GlyphPath)options.Content, GlyphPath.FillProperty, MatchCase || WholeWords ? "Ink" : "Muted");
            if (!double.IsNaN(paneWidth)) Fit();
            if (announce && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
                UIElementAutomationPeer.CreatePeerForElement(status)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
        }

        private void ApplyFeedback()
        {
            var highContrast = SystemParameters.HighContrast;
            prompt.Opacity = highContrast ? 1 : .3;
            var showRed = missed && !highContrast;
            if (showRed == red) return;
            red = showRed;
            if (red) status.Foreground = MissedInk;
            else Design.Use(status, TextBlock.ForegroundProperty, "Muted");
            Fade(outline, red ? 0 : 1);
            Fade(missOutline, red ? 1 : 0);
        }

        private void Fade(UIElement element, double opacity)
        {
            var start = element.Opacity;
            element.BeginAnimation(OpacityProperty, null);
            element.Opacity = opacity;
            if (FindIndicator.Animates(prefs) && !SystemParameters.HighContrast)
                element.BeginAnimation(OpacityProperty, Quick(start, opacity));
        }

        internal void Position(Point origin, double width, double rootWidth)
        {
            ApplyFeedback();
            if (paneWidth != width)
            {
                paneWidth = width;
                Fit();
            }
            var right = Math.Max(0, rootWidth - origin.X - width + inset);
            var top = origin.Y + 12;
            if (Canvas.GetRight(this) != right || Canvas.GetTop(this) != top)
            {
                Indicator.Dismiss();
                Canvas.SetRight(this, right);
                Canvas.SetTop(this, top);
            }
            Visibility = Visibility.Visible;
            if (presented || width <= 0) return;
            presented = true;
            if (!FindIndicator.Animates(prefs)) return;
            var slide = new TranslateTransform();
            RenderTransform = slide;
            slide.BeginAnimation(TranslateTransform.YProperty, Quick(-40, 0));
            BeginAnimation(OpacityProperty, Quick(0, 1));
        }

        private void Fit()
        {
            var narrow = FindBar.Narrow(paneWidth);
            previous.Visibility = next.Visibility = narrow ? Visibility.Collapsed : Visibility.Visible;
            // Windows can drag a divider below the Mac's minimum pane width.
            // Keep the two actions reachable there by giving up the outer gutters first.
            var compact = paneWidth < 116;
            inset = Math.Clamp(paneWidth - 116, 0, RightInset);
            line.Margin = compact ? new(2, 8, 2, 8) : narrow ? new(10, 8, 6, 8) : new(16, 8, 8, 8);
            var gap = compact ? 2 : Gap;
            previous.Margin = next.Margin = options.Margin = close.Margin = new(gap, 0, 0, 0);
            var room = Math.Max(0, paneWidth - inset - line.Margin.Left - line.Margin.Right -
                (narrow ? 2 : 4) * (ButtonSize + gap));
            var minimum = Math.Min(40, room);
            status.Margin = new Thickness(room > minimum + gap ? gap : 0, 0, 0, 0);
            status.MaxWidth = Math.Max(0, room - minimum - gap);
            status.Measure(new Size(room, ButtonSize));
            entry.Width = Math.Clamp(room - status.DesiredSize.Width, minimum, FindBar.FieldWidth(paneWidth));
        }

        private static DoubleAnimation Quick(double from, double to) => new(from, to, TimeSpan.FromMilliseconds(140))
        {
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
            FillBehavior = FillBehavior.Stop
        };

        private static ControlTemplate FieldTemplate()
        {
            var host = new FrameworkElementFactory(typeof(ScrollViewer), "PART_ContentHost");
            host.SetValue(Control.BackgroundProperty, Brushes.Transparent);
            host.SetValue(FocusableProperty, false);
            host.SetValue(ScrollViewer.HorizontalScrollBarVisibilityProperty, ScrollBarVisibility.Hidden);
            host.SetValue(ScrollViewer.VerticalScrollBarVisibilityProperty, ScrollBarVisibility.Hidden);
            return new ControlTemplate(typeof(TextBox)) { VisualTree = host };
        }

        private static Brush Red(byte alpha)
        {
            var brush = new SolidColorBrush(Color.FromArgb(alpha, 255, 0, 0));
            brush.Freeze();
            return brush;
        }
    }
}
