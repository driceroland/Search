using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Windows.Networking.Connectivity;

namespace Search.Windows;

internal static class CaptivePortalWindowsTests
{
    internal static void Run()
    {
        var status = PortalConnectivity.Constrained;
        var reads = 0;
        NetworkStatusChangedEventHandler? listener = null;
        var monitor = new WindowsCaptivePortal(Dispatcher.CurrentDispatcher, () =>
        {
            reads++;
            return (status, "fixture-network");
        }, handler => listener += handler, handler => listener -= handler);
        var opened = new List<Uri>();
        var bar = new CaptivePortalBar(monitor.State, opened.Add);
        try
        {
            monitor.CheckNow();
            Check(reads == 0 && listener == null && bar.Visibility == Visibility.Collapsed,
                "Disabled detection does not subscribe or read network status.");
            monitor.SetEnabled(true);
            monitor.SetEnabled(true);
            monitor.CheckNow();
            Check(reads == 1 && listener?.GetInvocationList().Length == 1 && bar.Visibility == Visibility.Visible,
                "Enabling detection takes one local reading and shows the bar for a constrained network.");
            bar.Measure(new Size(580, 120));
            bar.Arrange(new Rect(bar.DesiredSize));
            Check(bar is CapsuleBorder && bar.OpenButton.Padding == new Thickness(11, 5, 11, 5) &&
                bar.DismissButton.RenderSize == new Size(18, 18),
                "The Wi-Fi banner wraps the login capsule and its compact dismiss target.");
            Check(opened.Count == 0, "Showing the portal does not open a destination.");
            Click(bar.OpenButton);
            Check(opened.SequenceEqual([CaptivePortal.LoginPage]), "Open Login Page opens the Windows portal URL.");
            Click(bar.DismissButton);
            monitor.State.Apply(status, "fixture-network");
            Click(bar.OpenButton);
            Check(opened.Count == 1 && monitor.State.IsBehindPortal && bar.Visibility == Visibility.Collapsed,
                "Dismissal persists for this portal and the hidden button does not open a URL.");

            status = PortalConnectivity.Internet;
            monitor.SetEnabled(false);
            monitor.CheckNow();
            Check(reads == 1 && listener == null && !monitor.State.IsBehindPortal,
                "Disabling detection unsubscribes and clears the portal state.");
            monitor.SetEnabled(true);
            Check(reads == 2 && bar.Visibility == Visibility.Collapsed, "An online network has no sign-in bar.");
        }
        finally
        {
            monitor.SetEnabled(false);
            bar.Detach();
        }

        var guess = new Uri("https://examplenet.com/a?b=1");
        foreach (var statusCode in Enum.GetValues<CoreWebView2WebErrorStatus>())
        {
            var failure = WindowsCaptivePortal.WebFailure(statusCode);
            Check((HTTPSGuess.Fallback(guess, guess, failure) != null) ==
                (statusCode == CoreWebView2WebErrorStatus.CannotConnect),
                $"Unexpected HTTP fallback classification for {statusCode}.");
        }
        Check(WindowsCaptivePortal.WebFailure(CoreWebView2WebErrorStatus.CertificateIsInvalid) == NavigationFailure.Certificate,
            "An invalid certificate has its own WebView2 failure classification.");
        Check(CaptivePortal.LooksLikeGateway(WindowsCaptivePortal.WebFailure(CoreWebView2WebErrorStatus.Timeout)) &&
            !CaptivePortal.LooksLikeGateway(WindowsCaptivePortal.WebFailure(CoreWebView2WebErrorStatus.ErrorHttpInvalidServerResponse)),
            "A timeout can trigger a local portal check and an ordinary server response cannot.");
    }

    private static void Click(Button button) => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, button));

    private static void Check(bool success, string description)
    {
        if (!success) throw new InvalidOperationException(description);
    }
}
