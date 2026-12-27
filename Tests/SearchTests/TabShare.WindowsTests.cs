using System.Windows.Automation;
using System.Windows.Interop;
using Windows.ApplicationModel.DataTransfer;

namespace Search.Windows;

internal static partial class SmokeTest
{
    // Match TabShareTests.swift's intercepted presentation with a real Windows
    // data package. Never send test URLs to a user-selected application.
    private static async Task ExerciseTabShare(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Sharing uses a disposable loopback profile.");
        var first = new Tab { Name = "First share", Url = origin + "/share-first" };
        var other = new Tab { Name = "Next share", Url = origin + "/share-second" };
        var blank = new Tab { Url = Address.Blank };
        var settings = new Tab { Url = Address.Settings };
        var space = new Workspace { Tabs = [first, other], ActiveId = other.Id };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        var offers = new List<DataPackageView>();
        try
        {
            window.TestShare = offers.Add;
            await WaitFor(window.GetPage(other), "/share-second", token);
            await Idle(window, token);
            Check(DataTransferManagerInterop.GetForWindow(new WindowInteropHelper(window).Handle) != null,
                "The share provider belongs to this window.");
            window.ExecuteCommand("file.share");
            Check(offers.Count == 1 && (await offers[0].GetWebLinkAsync()).AbsoluteUri == other.Url &&
                await offers[0].GetTextAsync() == other.Url, "Sharing the current address offers both a link and plain text.");
            var row = VisualChildren(window).OfType<Button>().Single(button =>
                button.IsVisible && AutomationProperties.GetName(button) == first.Label);
            var menu = BrowserWindow.PrepareTabMenu(row)!.Items.OfType<MenuItem>().Single(item => item.Header?.ToString() == "Share…");
            menu.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            Check(offers.Count == 2 && (await offers[1].GetWebLinkAsync()).AbsoluteUri == first.Url &&
                window.Active == other, "Sharing a background tab preserves the active tab.");
            window.ShareTabs([blank, settings, new Tab { Url = "https://name:secret@example.test/" }]);
            Check(offers.Count == 2, "Internal and blank tabs and embedded credentials stay out of the picker.");
            window.ShareTabs([first, blank, settings, other]);
            Check(offers.Count == 3 && !offers[2].Contains(StandardDataFormats.WebLink) &&
                await offers[2].GetTextAsync() == first.Url + Environment.NewLine + other.Url,
                "Sharing picked tabs sends every web address in order, without singling out one link.");
            window.ExecuteCommand("site");
            await Idle(window, token);
            var button = VisualChildren(window).OfType<Button>().Single(child =>
                child.IsVisible && AutomationProperties.GetName(child) == "Share…");
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token); // Site commands run after the card closes.
            Check(offers.Count == 4 && (await offers[3].GetWebLinkAsync()).AbsoluteUri == other.Url,
                "The site card shares its displayed page.");
        }
        finally
        {
            window.TestShare = null;
            window.CloseRequested();
        }
    }
}
