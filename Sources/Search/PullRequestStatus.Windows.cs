using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed class PullRequestRead(CoreWebView2 core)
{
    private readonly string id = Guid.NewGuid().ToString("N");
    private int? context;
    private bool cancelled;

    internal async Task<PullRequestStatus?> Read(Uri source, string path)
    {
        try
        {
            context = await CreateWorld(core);
            if (cancelled || context is not int world) return null;
            var input = JsonSerializer.Serialize(new { address = source.AbsoluteUri, path, request = id });
            var script = "(async ({address, path, request}) => {\n" + PullRequests.Inspect + "\n})(" + input + ")";
            var value = await Evaluate(core, world, script, awaitPromise: true);
            return !cancelled && value.ValueKind == JsonValueKind.String ? PullRequests.State(value.GetString()) : null;
        }
        catch (Exception error) when (Disconnected(error)) { return null; }
    }

    internal async Task Cancel()
    {
        cancelled = true;
        if (context is not int world) return;
        try
        {
            await Evaluate(core, world, $"if (window.__searchCancelPRRead?.request === '{id}') window.__searchCancelPRRead.cancel()");
        }
        catch (Exception error) when (Disconnected(error)) { }
    }

    internal async Task<bool> IsWaiting()
    {
        if (context is not int world) return false;
        try
        {
            var value = await Evaluate(core, world, $"window.__searchCancelPRRead?.request === '{id}'");
            return value.ValueKind == JsonValueKind.True;
        }
        catch (Exception error) when (Disconnected(error)) { return false; }
    }

    internal static async Task<int?> CreateWorld(CoreWebView2 core)
    {
        using var tree = await Call(core, "Page.getFrameTree", new { });
        if (!tree.RootElement.TryGetProperty("frameTree", out var frames) ||
            !frames.GetProperty("frame").TryGetProperty("id", out var frame)) return null;
        using var world = await Call(core, "Page.createIsolatedWorld", new { frameId = frame.GetString(), worldName = "Search.PullRequests" });
        return world.RootElement.TryGetProperty("executionContextId", out var contextId) ? contextId.GetInt32() : null;
    }

    internal static async Task<JsonElement> Evaluate(CoreWebView2 core, int world, string script, bool awaitPromise = false)
    {
        using var reply = await Call(core, "Runtime.evaluate", new { contextId = world, expression = script, awaitPromise, returnByValue = true });
        return !reply.RootElement.TryGetProperty("exceptionDetails", out _) &&
            reply.RootElement.TryGetProperty("result", out var result) && result.TryGetProperty("value", out var value)
            ? value.Clone() : default;
    }

    private static async Task<JsonDocument> Call(CoreWebView2 core, string method, object arguments) =>
        JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync(method, JsonSerializer.Serialize(arguments)));

    private static bool Disconnected(Exception error) =>
        error is COMException or InvalidOperationException or ArgumentException or JsonException or NotSupportedException;
}

internal sealed partial class TabPage
{
    private ulong? pullRequestNavigation;
    private bool pullRequestDocumentCommitted;
    private string? pullRequestSource;
    private string? pullRequestReadSource;
    internal PullRequestRead? ActivePullRequestRead { get; private set; }

    private void AttachPullRequestStatus()
    {
        if (!IsPeek) Tab.PullRequestAddressChanged += PullRequestAddressChanged;
    }

    private void DetachPullRequestStatus()
    {
        if (IsPeek) return;
        Tab.PullRequestAddressChanged -= PullRequestAddressChanged;
        ResetPullRequestStatus();
    }

    private void PullRequestAddressChanged()
    {
        pullRequestSource = null;
        ClearPullRequestRead();
    }

    private void StartPullRequestNavigation(ulong navigationId)
    {
        if (IsPeek) return;
        InvalidatePullRequestDocument();
        pullRequestNavigation = navigationId;
    }

    private void CompletePullRequestNavigation(ulong navigationId, bool success)
    {
        if (pullRequestNavigation != navigationId) return;
        pullRequestNavigation = null;
        pullRequestDocumentCommitted = success;
        UpdatePullRequestSource();
    }

    private void UpdatePullRequestSource()
    {
        if (!pullRequestDocumentCommitted || Source is not { } source || Tab.Url != source.AbsoluteUri) return;
        if (pullRequestSource != source.AbsoluteUri)
        {
            ClearPullRequestRead();
            pullRequestSource = source.AbsoluteUri;
        }
        RefreshPullRequestStatus();
    }

    private void ResetPullRequestStatus()
    {
        if (IsPeek) return;
        pullRequestNavigation = null;
        InvalidatePullRequestDocument();
    }

    private void InvalidatePullRequestDocument()
    {
        if (IsPeek) return;
        pullRequestDocumentCommitted = false;
        pullRequestSource = null;
        ClearPullRequestRead();
    }

    private void ClearPullRequestRead()
    {
        var read = ActivePullRequestRead;
        ActivePullRequestRead = null;
        if (read != null) _ = read.Cancel();
        pullRequestReadSource = null;
        Tab.SetPullRequestStatus(null);
    }

    private void RefreshPullRequestStatus()
    {
        if (IsPeek) return;
        if (!app.Prefs.ShowsPullRequestStatus)
        {
            ClearPullRequestRead();
            return;
        }
        if (pullRequestSource != null && pullRequestReadSource != pullRequestSource)
            _ = ReadPullRequestStatus();
    }

    internal async Task ReadPullRequestStatus()
    {
        if (IsPeek || !app.Prefs.ShowsPullRequestStatus || !pullRequestDocumentCommitted ||
            Core is not { IsSuspended: false } core || Source is not { } source ||
            pullRequestSource != source.AbsoluteUri || Tab.Url != source.AbsoluteUri ||
            PullRequests.Path(source) is not { } path) return;

        ClearPullRequestRead();
        pullRequestReadSource = source.AbsoluteUri;
        var read = new PullRequestRead(core);
        ActivePullRequestRead = read;
        var status = await read.Read(source, path);
        if (ActivePullRequestRead != read) return;
        ActivePullRequestRead = null;
        if (app.Prefs.ShowsPullRequestStatus && Core == core && Source?.AbsoluteUri == source.AbsoluteUri &&
            Tab.Url == source.AbsoluteUri)
            Tab.SetPullRequestStatus(status);
    }
}

internal sealed partial class BrowserWindow
{
    private PullRequestTitlePanel PullRequestTitle(Tab tab, TextBlock label, bool showAddress, DockPanel row)
    {
        var initial = label.Text;
        var title = new PullRequestTitlePanel(label,
            () => showAddress && !row.IsMouseOver || Prefs.ShowsTabMemory && label.Text != initial && label.Text != tab.Label,
            top ? 5 : 8);
        void Refresh() => title.Show(Prefs.ShowsPullRequestStatus ? tab.PullRequestStatus : null, Design.IsDark(Prefs.Look));
        title.Loaded += (_, _) => { tab.PullRequestStatusChanged += Refresh; Refresh(); };
        title.Unloaded += (_, _) => tab.PullRequestStatusChanged -= Refresh;
        row.MouseEnter += (_, _) => title.InvalidateMeasure();
        row.MouseLeave += (_, _) => title.InvalidateMeasure();
        Refresh();
        return title;
    }

    private static void ReservePullRequestShortcut(UIElement element, bool reserve)
    {
        if (element is Button { Content: DockPanel row } &&
            row.Children.OfType<PullRequestTitlePanel>().FirstOrDefault() is { } title)
            title.ReserveShortcut(reserve);
    }
}

/// <summary>Give the tab's existing controls and text priority over the optional mark.</summary>
internal sealed class PullRequestTitlePanel : Panel
{
    private const double TitleRoom = 36;
    private const double ShortcutRoom = 17;
    private readonly TextBlock title;
    private readonly Func<bool> fullTitle;
    private readonly double spacing;
    private readonly Image badge = new()
    {
        Width = PullRequestSign.Size, Height = PullRequestSign.Size,
        VerticalAlignment = VerticalAlignment.Center, Visibility = Visibility.Hidden
    };
    private double shortcutRoom;
    private double naturalTitleWidth;
    private double minimumTitleWidth;
    internal double ContentWidth { get; private set; }
    internal event Action? ContentWidthChanged;

    internal PullRequestTitlePanel(TextBlock title, Func<bool> fullTitle, double spacing)
    {
        this.title = title;
        this.fullTitle = fullTitle;
        this.spacing = spacing;
        Children.Add(title);
        Children.Add(badge);
        ClipToBounds = true;
    }

    internal void Show(PullRequestStatus? status, bool dark)
    {
        badge.Source = status is { } value ? PullRequestSign.Image(value, dark) : null;
        var label = status is { } state ? PullRequests.Label(state) : "";
        AutomationProperties.SetName(badge, label);
        badge.ToolTip = status.HasValue ? label : null;
        InvalidateMeasure();
    }

    internal void ReserveShortcut(bool reserve)
    {
        shortcutRoom = reserve ? ShortcutRoom : 0;
        InvalidateMeasure();
    }

    protected override Size MeasureOverride(Size availableSize)
    {
        title.Measure(new Size(double.PositiveInfinity, availableSize.Height));
        naturalTitleWidth = title.DesiredSize.Width;
        minimumTitleWidth = fullTitle() ? naturalTitleWidth : Math.Min(naturalTitleWidth, TitleRoom + title.Margin.Left + title.Margin.Right);
        badge.Measure(availableSize);
        var fits = Fits(availableSize.Width);
        title.Measure(new Size(fits ? TitleWidth(availableSize.Width) : availableSize.Width, availableSize.Height));
        return fits ? new Size(title.DesiredSize.Width + BadgeRoom, Math.Max(title.DesiredSize.Height, badge.DesiredSize.Height))
            : title.DesiredSize;
    }

    private double BadgeRoom => spacing + PullRequestSign.Size + shortcutRoom;
    private bool Fits(double width) => badge.Source != null && minimumTitleWidth + BadgeRoom <= width;
    private double TitleWidth(double width) => Math.Min(naturalTitleWidth, Math.Max(0, width - BadgeRoom));

    protected override Size ArrangeOverride(Size size)
    {
        var fits = Fits(size.Width);
        var width = fits ? TitleWidth(size.Width) : size.Width;
        title.Arrange(new Rect(0, 0, width, size.Height));
        badge.Visibility = fits ? Visibility.Visible : Visibility.Hidden;
        if (fits) badge.Arrange(new Rect(width + spacing, 0, PullRequestSign.Size, size.Height));
        var contentWidth = fits ? width + spacing + PullRequestSign.Size : Math.Min(naturalTitleWidth, width);
        if (ContentWidth != contentWidth)
        {
            ContentWidth = contentWidth;
            ContentWidthChanged?.Invoke();
        }
        return size;
    }
}

internal static class PullRequestSign
{
    internal const double Size = 12;

    // The frozen release's 16-unit Primer Octicons (MIT, see THIRD_PARTY_NOTICES.md).
    internal static string Outline(PullRequestStatus state) => state switch
    {
        PullRequestStatus.Open => "M1.5 3.25a2.25 2.25 0 1 1 3 2.122v5.256a2.251 2.251 0 1 1-1.5 0V5.372A2.25 2.25 0 0 1 1.5 3.25Zm5.677-.177L9.573.677A.25.25 0 0 1 10 .854V2.5h1A2.5 2.5 0 0 1 13.5 5v5.628a2.251 2.251 0 1 1-1.5 0V5a1 1 0 0 0-1-1h-1v1.646a.25.25 0 0 1-.427.177L7.177 3.427a.25.25 0 0 1 0-.354ZM3.75 2.5a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5Zm0 9.5a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5Zm8.25.75a.75.75 0 1 0 1.5 0 .75.75 0 0 0-1.5 0Z",
        PullRequestStatus.Draft => "M3.25 1A2.25 2.25 0 0 1 4 5.372v5.256a2.251 2.251 0 1 1-1.5 0V5.372A2.251 2.251 0 0 1 3.25 1Zm9.5 14a2.25 2.25 0 1 1 0-4.5 2.25 2.25 0 0 1 0 4.5ZM2.5 3.25a.75.75 0 1 0 1.5 0 .75.75 0 0 0-1.5 0ZM3.25 12a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5Zm9.5 0a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5ZM14 7.5a1.25 1.25 0 1 1-2.5 0 1.25 1.25 0 0 1 2.5 0Zm0-4.25a1.25 1.25 0 1 1-2.5 0 1.25 1.25 0 0 1 2.5 0Z",
        PullRequestStatus.Merged => "M5.45 5.154A4.25 4.25 0 0 0 9.25 7.5h1.378a2.251 2.251 0 1 1 0 1.5H9.25A5.734 5.734 0 0 1 5 7.123v3.505a2.25 2.25 0 1 1-1.5 0V5.372a2.25 2.25 0 1 1 1.95-.218ZM4.25 13.5a.75.75 0 1 0 0-1.5.75.75 0 0 0 0 1.5Zm8.5-4.5a.75.75 0 1 0 0-1.5.75.75 0 0 0 0 1.5ZM5 3.25a.75.75 0 1 0 0 .005V3.25Z",
        PullRequestStatus.Closed => "M3.25 1A2.25 2.25 0 0 1 4 5.372v5.256a2.251 2.251 0 1 1-1.5 0V5.372A2.251 2.251 0 0 1 3.25 1Zm9.5 5.5a.75.75 0 0 1 .75.75v3.378a2.251 2.251 0 1 1-1.5 0V7.25a.75.75 0 0 1 .75-.75Zm-2.03-5.273a.75.75 0 0 1 1.06 0l.97.97.97-.97a.748.748 0 0 1 1.265.332.75.75 0 0 1-.205.729l-.97.97.97.97a.751.751 0 0 1-.018 1.042.751.751 0 0 1-1.042.018l-.97-.97-.97.97a.749.749 0 0 1-1.275-.326.749.749 0 0 1 .215-.734l.97-.97-.97-.97a.75.75 0 0 1 0-1.06ZM2.5 3.25a.75.75 0 1 0 1.5 0 .75.75 0 0 0-1.5 0ZM3.25 12a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5Zm9.5 0a.75.75 0 1 0 0 1.5.75.75 0 0 0 0-1.5Z",
        _ => throw new ArgumentOutOfRangeException(nameof(state))
    };

    private static readonly Dictionary<(PullRequestStatus, bool), DrawingImage> Images =
        (from state in Enum.GetValues<PullRequestStatus>()
         from dark in new[] { false, true }
         select (state, dark)).ToDictionary(key => key, key => Draw(key.state, key.dark));

    internal static ImageSource Image(PullRequestStatus state, bool dark) => Images[(state, dark)];

    private static DrawingImage Draw(PullRequestStatus state, bool dark)
    {
        var colour = (state, dark) switch
        {
            (PullRequestStatus.Open, false) => "#1a7f37",
            (PullRequestStatus.Open, true) => "#3fb950",
            (PullRequestStatus.Draft, false) => "#59636e",
            (PullRequestStatus.Draft, true) => "#9198a1",
            (PullRequestStatus.Merged, false) => "#8250df",
            (PullRequestStatus.Merged, true) => "#ab7df8",
            (PullRequestStatus.Closed, false) => "#d1242f",
            _ => "#f85149"
        };
        var drawing = new DrawingGroup();
        drawing.Children.Add(new GeometryDrawing(Brushes.Transparent, null, new RectangleGeometry(new Rect(0, 0, 16, 16))));
        // WPF's default flattening tolerance is coarse for the small circular cutouts.
        var geometry = Geometry.Parse("F1 " + Outline(state)).GetFlattenedPathGeometry(.01, ToleranceType.Absolute);
        drawing.Children.Add(new GeometryDrawing(new SolidColorBrush((Color)ColorConverter.ConvertFromString(colour)), null, geometry));
        var image = new DrawingImage(drawing);
        image.Freeze();
        return image;
    }
}
