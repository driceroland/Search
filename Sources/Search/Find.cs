using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Media.Effects;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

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

    private void OpenFind()
    {
        if (Active?.Url == Address.Settings) { settings?.FocusSearch(); return; }
        if (FindTarget?.CoreWebView2 == null) return;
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
        field.Focus();
        field.SelectAll();
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
        {
            if (findBox == field && !field.IsKeyboardFocused) field.Focus();
        });
    }

    private void PositionFind(object? sender, EventArgs args)
    {
        if (closed || findPill == null) return;
        var target = FindTarget;
        if (target?.CoreWebView2 != findCore) _ = FindText();
        if (target == null || !target.IsVisible || !root.IsAncestorOf(target))
        {
            findPill.Visibility = Visibility.Hidden;
            return;
        }
        var origin = target.TranslatePoint(new Point(), root);
        findPill.Position(origin, target.ActualWidth, root.ActualWidth);
    }

    private Task FindText() => AskFind(null);
    private void FindAgain(bool previous) => _ = AskFind(previous);

    private async Task AskFind(bool? previous)
    {
        var pill = findPill;
        if (pill == null || closed) return;
        pill.Indicator.Dismiss();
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

        if (string.IsNullOrWhiteSpace(findTerm))
        {
            ResetSearch();
            return;
        }

        var session = findSession ??= new PageFindSession(core, app.Runtime);
        var queue = session.Requests;
        if (queue.Set(new(findTerm, pill.MatchCase, pill.WholeWords))) pill.Answer(null);
        if (previous is { } back) queue.Move(back);
        if (session.Busy) return;
        session.Busy = true;
        try
        {
            while (findSession == session && queue.Take() is { } request)
            {
                var result = await session.Update(request, Prefs.FindCenters);
                if (findSession != session || core != FindTarget?.CoreWebView2) break;
                if (result.Stale || request.Generation != queue.Generation) continue;
                pill.Answer(result);
                if (!queue.Pending && Prefs.FindCenters && result.Mark is { } mark && FindTarget is { } target)
                    _ = pill.Indicator.Show(target, mark);
            }
        }
        finally { session.Busy = false; }
    }

    private void FindStarting(object? sender, CoreWebView2NavigationStartingEventArgs args)
    {
        if (args.Cancel || sender != findCore) return;
        findLoading = true;
        ResetSearch();
    }

    private void FindCompleted(object? sender, CoreWebView2NavigationCompletedEventArgs args)
    {
        if (sender != findCore) return;
        findLoading = false;
        _ = FindText();
    }

    private void ResetSearch()
    {
        findPill?.Indicator.Dismiss();
        findPill?.Answer(null);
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
    }

    private void CloseFind()
    {
        if (findPill == null) return;
        findPill.Layer.LayoutUpdated -= PositionFind;
        ReleaseFind();
        root.Children.Remove(findPill.Layer);
        findPill = null;
        findTerm = null;
        if (closed) return;
        if ((peek ?? ActivePage) is { } target) target.FocusPage();
        else CurrentMarkdown?.FindView.Focus();
    }

    private sealed class FindPill : Border
    {
        private readonly TextBlock status = Design.Text("", "Muted", 10);
        private readonly MenuItem casing = new() { Header = "Match case", IsCheckable = true };
        private readonly MenuItem words = new() { Header = "Whole words", IsCheckable = true };
        private readonly Button previous;
        private readonly Button next;
        private readonly Button options;
        private readonly Grid entry = new();
        private double width = double.NaN;

        internal Canvas Layer { get; } = new();
        internal FindIndicator Indicator { get; }
        internal TextBox Field { get; } = Design.Entry("Find on page");
        internal bool MatchCase => casing.IsChecked;
        internal bool WholeWords => words.IsChecked;

        internal FindPill(BrowserWindow browser)
        {
            Indicator = new FindIndicator(Layer, browser.Prefs);
            Layer.Children.Add(this);
            CornerRadius = new CornerRadius(24);
            BorderThickness = new Thickness(1);
            Design.Use(this, BackgroundProperty, "Ground");
            Design.Use(this, BorderBrushProperty, "Hairline");
            Effect = new DropShadowEffect { ShadowDepth = 5, Direction = 270, BlurRadius = 18, Opacity = .10 };
            AutomationProperties.SetName(this, "Find bar");

            var line = new StackPanel { Orientation = Orientation.Horizontal };
            Child = line;
            line.Children.Add(entry);
            var prompt = Design.Text("Find on page", "Faint", 12.5);
            prompt.IsHitTestVisible = false;
            prompt.Margin = new Thickness(2, 0, 0, 0);
            Field.MinHeight = 24;
            Field.Padding = Field.BorderThickness = new Thickness(0);
            Field.Background = Brushes.Transparent;
            Field.FontSize = 12.5;
            AutomationProperties.SetHelpText(Field, "Type text to search this page. Press Enter to find the next match.");
            entry.Children.Add(prompt);
            entry.Children.Add(Field);
            Field.TextChanged += (_, _) =>
            {
                browser.findTerm = Field.Text;
                prompt.Visibility = Field.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
                _ = browser.FindText();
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

            Button Step(string glyph, string title, Action run)
            {
                var button = Design.Button(Design.Icon(glyph, "Muted", 10), title, run);
                button.Padding = new Thickness(0);
                button.Width = button.Height = button.MinHeight = 24;
                button.Margin = new Thickness(6, 0, 0, 0);
                line.Children.Add(button);
                return button;
            }
            previous = Step("\uE70E", "Previous match", () => browser.FindAgain(true));
            previous.ToolTip = "Previous match (Shift+F3)";
            next = Step("\uE70D", "Next match", () => browser.FindAgain(false));
            next.ToolTip = "Next match (F3)";
            var menu = new ContextMenu { Placement = PlacementMode.Bottom };
            casing.ToolTip = "Match uppercase and lowercase letters exactly.";
            words.ToolTip = "Match complete words. This option is unavailable for PDF pages.";
            foreach (var item in new[] { casing, words })
            {
                item.Click += (_, _) => _ = browser.FindText();
                menu.Items.Add(item);
            }
            options = Step("\uE712", "Search options", () => menu.IsOpen = true);
            AutomationProperties.SetHelpText(options, "Choose whether to match case or whole words.");
            menu.PlacementTarget = options;
            options.ContextMenu = menu;
            var close = Step("\uE711", "Close Find on Page", browser.CloseFind);
            close.ToolTip = "Close the find field and clear its selection.";
        }

        internal void Answer(PageFind.Result? result)
        {
            var text = result?.Status(Field.Text, WholeWords);
            status.Text = text ?? "";
            status.ToolTip = text;
            status.Visibility = text == null ? Visibility.Collapsed : Visibility.Visible;
            AutomationProperties.SetName(status, status.Text);
            if (result?.Missed(WholeWords) == true && !SystemParameters.HighContrast)
            {
                status.Foreground = Brushes.IndianRed;
                BorderBrush = new SolidColorBrush(Color.FromArgb(90, 255, 0, 0));
            }
            else
            {
                Design.Use(status, TextBlock.ForegroundProperty, "Muted");
                Design.Use(this, BorderBrushProperty, "Hairline");
            }
            words.IsEnabled = result?.NativeFallback != true || WholeWords;
            Design.Use((TextBlock)options.Content, TextBlock.ForegroundProperty, MatchCase || WholeWords ? "Ink" : "Muted");
            width = double.NaN;
        }

        internal void Position(Point origin, double paneWidth, double rootWidth)
        {
            Visibility = Visibility.Visible;
            var right = Math.Max(0, rootWidth - origin.X - paneWidth + 14);
            if (Canvas.GetRight(this) != right) Canvas.SetRight(this, right);
            if (Canvas.GetTop(this) != origin.Y + 12) Canvas.SetTop(this, origin.Y + 12);
            if (width == paneWidth) return;
            width = paneWidth;
            var narrow = FindBar.Narrow(width);
            previous.Visibility = next.Visibility = narrow ? Visibility.Collapsed : Visibility.Visible;
            Padding = narrow ? new Thickness(10, 7, 6, 7) : new Thickness(16, 7, 8, 7);
            var room = Math.Max(40, paneWidth - (narrow ? 96 : 164));
            status.MaxWidth = Math.Max(0, room - 46);
            status.Measure(new Size(room, 24));
            entry.Width = Math.Clamp(room - status.DesiredSize.Width, 40, FindBar.FieldWidth(width));
        }
    }
}
