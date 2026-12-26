using System.Globalization;
using System.Windows.Automation;
using System.Windows.Automation.Peers;

namespace Search.Windows;

internal sealed class AtRestLabel : Control
{
    private static readonly Geometry OpenLock = Geometry.Parse("M2,5 H10 V11 H2 Z M4,5 V3 A2,2 0 0 1 8,3");
    private static readonly DependencyProperty MutedProperty = DependencyProperty.Register(nameof(Muted), typeof(Brush),
        typeof(AtRestLabel), new FrameworkPropertyMetadata(Brushes.Gray, FrameworkPropertyMetadataOptions.AffectsRender));

    private string words = "";
    private AtRest? rest;
    private bool compact;

    private Brush Muted => (Brush)GetValue(MutedProperty);
    private bool ShowsWarning => rest?.PageKind == AtRest.Kind.NotSecure;
    private bool Segmented => rest != null && words.Length == 0;
    private string Lead => Segmented && !compact ? rest!.Lead : "";
    private string NameText => Segmented ? rest!.Name : words;
    private string Tail => Segmented ? rest!.Tail : "";
    private double LockWidth => FontSize + 2;

    internal AtRestLabel(string automationId)
    {
        Focusable = false;
        FlowDirection = FlowDirection.LeftToRight;
        ClipToBounds = true;
        Design.Use(this, MutedProperty, "Muted");
        AutomationProperties.SetAutomationId(this, automationId);
    }

    protected override AutomationPeer OnCreateAutomationPeer() => new AddressPeer(this);

    private sealed class AddressPeer(AtRestLabel owner) : FrameworkElementAutomationPeer(owner)
    {
        protected override AutomationControlType GetAutomationControlTypeCore() => AutomationControlType.Text;
    }

    internal void SetText(string text, AtRest? site = null, bool compact = false)
    {
        if (text == words && site == rest && this.compact == compact) return;
        words = text;
        rest = site;
        this.compact = compact;
        var spoken = Segmented ? rest!.Text : (ShowsWarning ? AtRest.NotSecure + " — " : "") + words;
        AutomationProperties.SetName(this, spoken);
        ToolTip = ShowsWarning ? spoken : null;
        InvalidateMeasure();
        InvalidateVisual();
    }

    private FormattedText Format(string text, bool main = false) => new(
        text.All(char.IsAscii) ? text : "\u200e" + text,
        CultureInfo.CurrentUICulture, FlowDirection.LeftToRight,
        new Typeface(FontFamily, FontStyle,
            main && Segmented && rest!.PageKind is AtRest.Kind.Secure or AtRest.Kind.NotSecure
                ? FontWeights.Medium : FontWeight, FontStretch), FontSize, main ? Foreground : Muted,
        VisualTreeHelper.GetDpi(this).PixelsPerDip);

    private double TextWidth(string text, bool main = false) => Format(text, main).WidthIncludingTrailingWhitespace;
    private const string Warning = AtRest.NotSecure + "  ";

    protected override Size MeasureOverride(Size availableSize)
    {
        var name = Format(NameText, main: true);
        var warning = ShowsWarning ? compact ? LockWidth : TextWidth(Warning) : 0;
        var width = warning + TextWidth(Lead) + name.WidthIncludingTrailingWhitespace + TextWidth(Tail);
        return new Size(Math.Min(availableSize.Width, width), name.Height);
    }

    internal (bool Lock, string Lead, string Name, string Tail) Fitted(double width)
    {
        var useLock = ShowsWarning && (compact || TextWidth(Warning) + TextWidth("…", main: true) > width);
        var room = Math.Max(0, width - (ShowsWarning ? useLock ? LockWidth : TextWidth(Warning) : 0));
        var nameRoom = TextWidth(NameText, main: true);
        var tail = TextWidth(Tail) + Math.Min(nameRoom, room) <= room ? Tail : "";
        room -= TextWidth(tail);
        var lead = AddressLine.Truncate(Lead, preserveEnd: true, Math.Max(0, room - nameRoom), text => TextWidth(text));
        var name = AddressLine.Truncate(NameText, preserveEnd: false, Math.Max(0, room - TextWidth(lead)),
            text => TextWidth(text, main: true));
        return (useLock, lead, name, tail);
    }

    protected override void OnRender(DrawingContext drawing)
    {
        if (ActualWidth <= 0 || Foreground == null) return;
        drawing.DrawRectangle(Brushes.Transparent, null, new Rect(RenderSize));
        var parts = Fitted(ActualWidth);
        var x = 0d;
        if (parts.Lock)
        {
            var size = FontSize - 2;
            drawing.PushTransform(new TranslateTransform(0, (ActualHeight - size) / 2));
            drawing.PushTransform(new ScaleTransform(size / 12, size / 12));
            drawing.DrawGeometry(null, new Pen(Muted, 1.15), OpenLock);
            drawing.Pop();
            drawing.Pop();
            x = LockWidth;
        }
        else if (ShowsWarning) Draw(Warning);
        Draw(parts.Lead);
        Draw(parts.Name, main: true);
        Draw(parts.Tail);

        void Draw(string value, bool main = false)
        {
            if (value.Length == 0) return;
            var formatted = Format(value, main);
            drawing.DrawText(formatted, new Point(x, (ActualHeight - formatted.Height) / 2));
            x += formatted.WidthIncludingTrailingWhitespace;
        }
    }
}
