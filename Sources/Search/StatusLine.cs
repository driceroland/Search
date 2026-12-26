using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private Border? linkCard;
    private readonly DispatcherTimer linkDelay = new() { Interval = TimeSpan.FromMilliseconds(120) };
    internal string? LinkDestination => linkCard is { Visibility: Visibility.Visible, Child: TextBlock text } ? text.Text : null;
    internal bool LinkOnRight => linkCard?.HorizontalAlignment == HorizontalAlignment.Right;

    // WebView2's own status text can be empty in a composition control.
    // Keep the release listener and its one-way binding in a separate world.
    private async Task InstallLinkStatus(CoreWebView2 core)
    {
        const string world = "Search.HoveredLink";
        const string binding = "__searchHoveredLink";
        try
        {
            await core.CallDevToolsProtocolMethodAsync("Runtime.enable", "{}");
            if (disposed) return;
            await core.CallDevToolsProtocolMethodAsync("Runtime.addBinding",
                JsonSerializer.Serialize(new { name = binding, executionContextName = world }));
            if (disposed) return;
            var events = core.GetDevToolsProtocolEventReceiver("Runtime.bindingCalled");
            events.DevToolsProtocolEventReceived += (_, args) =>
            {
                if (disposed || !visible) return;
                using var message = JsonDocument.Parse(args.ParameterObjectAsJson);
                var data = message.RootElement;
                if (data.GetProperty("name").GetString() == binding &&
                    data.GetProperty("payload").GetString() is { Length: <= 600 } url)
                    ShowLinkDestination(url);
            };
            await Register(core, [], StatusLine.Script, world);
            if (!disposed) core.Settings.IsStatusBarEnabled = false;
        }
        catch (Exception error) when (IsRegistrationError(error))
        {
            // Older runtimes can still show their native link destination.
        }
    }

    private void ShowLinkDestination(string raw)
    {
        if (string.IsNullOrWhiteSpace(raw) || !Uri.TryCreate(raw, UriKind.Absolute, out var link) ||
            link.Scheme is "javascript" or "data" or "vbscript")
        {
            if (LinkDestination != null) linkDelay.Start();
            return;
        }
        linkDelay.Stop();
        string address;
        try { address = Address.Displayed(link); }
        catch (UriFormatException) { ClearLinkDestination(); return; }
        if (address.Length > 600)
            address = address[..(char.IsHighSurrogate(address[599]) ? 599 : 600)];
        if (linkCard == null)
        {
            var text = Design.Text("", "Ink", 12);
            text.TextTrimming = TextTrimming.CharacterEllipsis;
            text.VerticalAlignment = VerticalAlignment.Center;
            linkCard = new Border
            {
                IsHitTestVisible = false, CornerRadius = new CornerRadius(13),
                VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(10),
                BorderThickness = new Thickness(1), Padding = new Thickness(10, 0, 10, 0),
                Height = 26, Child = text
            };
            Design.Use(linkCard, Border.BackgroundProperty, "Ground");
            Design.Use(linkCard, Border.BorderBrushProperty, "Hairline");
            container.Children.Add(linkCard);
            linkDelay.Tick += (_, _) => ClearLinkDestination();
            container.SizeChanged += (_, _) => linkCard.MaxWidth = Math.Min(640, container.ActualWidth * .6);
        }
        linkCard.MaxWidth = Math.Min(640, container.ActualWidth * .6);
        var point = Mouse.GetPosition(container);
        linkCard.HorizontalAlignment = LinkCorner(point, container.ActualHeight, linkCard.MaxWidth);
        MakeRoomForDownload();
        ((TextBlock)linkCard.Child).Text = address;
        AutomationProperties.SetName(linkCard, address);
        linkCard.Visibility = Visibility.Visible;
    }

    internal static HorizontalAlignment LinkCorner(Point point, double height, double maxWidth) =>
        height - point.Y < 50 && point.X < maxWidth + 22 ? HorizontalAlignment.Right : HorizontalAlignment.Left;

    private void ClearLinkDestination()
    {
        linkDelay.Stop();
        if (linkCard is not { Child: TextBlock text }) return;
        linkCard.Visibility = Visibility.Collapsed;
        text.Text = "";
        AutomationProperties.SetName(linkCard, "");
    }
}
