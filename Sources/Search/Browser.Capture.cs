using System.Runtime.InteropServices;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private Action<bool, bool>? permissionAnswer;
    private bool notificationPrompt;
    internal bool PermissionPending => permissionAnswer != null;

    internal bool CancelPermission()
    {
        if (permissionAnswer == null) return false;
        permissionAnswer(false, false);
        return true;
    }

    private bool CanAsk => visible && !disposed && !owner.IsClosed && owner.IsVisible && (IsPeek || owner.Active == Tab);

    private void PermissionRequested(object? sender, CoreWebView2PermissionRequestedEventArgs args)
    {
        if (WebMIDIWindows.DenyNative(args)) return;
        args.Handled = true;
        var notification = args.PermissionKind == CoreWebView2PermissionKind.Notifications;
        if (!CanAsk || PermissionPending || notification && !app.Prefs.SiteNotifications ||
            !Uri.TryCreate(args.Uri, UriKind.Absolute, out var url) || url.Scheme is not ("http" or "https"))
        {
            args.SavesInProfile = false;
            args.State = CoreWebView2PermissionState.Deny;
            return;
        }
        var deferral = args.GetDeferral();
        var reason = args.PermissionKind switch
        {
            CoreWebView2PermissionKind.Notifications => "send notifications",
            CoreWebView2PermissionKind.Geolocation => "use your location",
            CoreWebView2PermissionKind.Microphone => "use your microphone",
            CoreWebView2PermissionKind.Camera => "use your camera",
            CoreWebView2PermissionKind.ClipboardRead => "read your clipboard",
            _ => "use " + args.PermissionKind
        };
        AskPermission(url, reason, notification, (allow, keep) =>
        {
            try
            {
                args.SavesInProfile = keep;
                args.State = allow ? CoreWebView2PermissionState.Allow : CoreWebView2PermissionState.Deny;
            }
            catch (Exception error) when (error is InvalidOperationException or COMException) { }
            finally { deferral.Dispose(); }
        });
    }

    internal void AskPermission(Uri requester, string reason, bool notification, Action<bool, bool> answer)
    {
        if (!CanAsk || PermissionPending || notification && !app.Prefs.SiteNotifications)
        {
            answer(false, false);
            return;
        }

        var panel = new StackPanel();
        var card = new Border
        {
            Child = panel, CornerRadius = new CornerRadius(10), Padding = new Thickness(15),
            BorderThickness = new Thickness(1), Margin = new Thickness(8),
            VerticalAlignment = VerticalAlignment.Top, HorizontalAlignment = HorizontalAlignment.Center,
            MaxWidth = 390
        };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Muted");
        var origin = Address.WithoutCredentials(requester).GetLeftPart(UriPartial.Authority);
        var title = Design.Text(origin, "Ink", 14);
        title.FontWeight = FontWeights.SemiBold;
        title.TextWrapping = TextWrapping.Wrap;
        title.TextTrimming = TextTrimming.None;
        panel.Children.Add(title);
        var question = Design.Text("Allow this site to " + reason + "?");
        question.TextWrapping = TextWrapping.Wrap;
        question.Margin = new Thickness(0, 5, 0, 10);
        panel.Children.Add(question);
        var choices = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right, IsEnabled = false };
        var delay = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        choices.Children.Add(Design.Button("Deny", "Deny", () => Respond(false, true)));
        choices.Children.Add(Design.Button("Allow once", "Allow once", () => Respond(true, false)));
        if (!Tab.Private) choices.Children.Add(Design.Button("Allow", "Allow", () => Respond(true, true), "Tile"));
        panel.Children.Add(choices);
        delay.Tick += (_, _) => { delay.Stop(); choices.IsEnabled = true; };
        notificationPrompt = notification;
        permissionAnswer = Finish;
        container.Children.Add(card);
        delay.Start();

        void Respond(bool allow, bool keep)
        {
            if (choices.IsEnabled && owner.IsActive) Finish(allow, keep);
        }

        void Finish(bool allow, bool keep)
        {
            if (permissionAnswer != Finish) return;
            permissionAnswer = null;
            notificationPrompt = false;
            delay.Stop();
            container.Children.Remove(card);
            var active = CanAsk && (!notification || app.Prefs.SiteNotifications);
            answer(active && allow, active && keep && !Tab.Private);
        }
    }
}
