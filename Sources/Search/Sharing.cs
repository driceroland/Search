using System.Runtime.InteropServices;
using System.Windows.Interop;
using Windows.ApplicationModel.DataTransfer;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    // The Windows picker belongs to the source HWND. Capture the requested
    // addresses before showing it, even when a background tab supplied them.
    private DataTransferManager? shareManager;
    private DataPackage? pendingShare;
    internal Action<DataPackageView>? TestShare { get; set; }

    private static Uri? ShareAddress(Tab? tab) =>
        tab != null && Uri.TryCreate(tab.Url, UriKind.Absolute, out var url) &&
        url.Scheme is "http" or "https" && url.Host.Length != 0 && url.UserInfo.Length == 0 ? url : null;

    internal void ShareTabs(IEnumerable<Tab> tabs)
    {
        var links = tabs.Select(ShareAddress).OfType<Uri>().ToArray();
        if (closed || links.Length == 0) return;
        try
        {
            var owner = new WindowInteropHelper(this).Handle;
            var data = new DataPackage();
            data.Properties.Title = links.Length == 1 ? links[0].IdnHost : $"{links.Length} tabs from Search";
            data.SetText(string.Join(Environment.NewLine, links.Select(link => link.AbsoluteUri)));
            if (links.Length == 1) data.SetWebLink(links[0]);
            if (app.IsTest && TestShare != null)
            {
                TestShare(data.GetView());
                return;
            }
            if (shareManager == null)
            {
                shareManager = DataTransferManagerInterop.GetForWindow(owner);
                shareManager.DataRequested += SendShare;
                Closed += (_, _) =>
                {
                    pendingShare = null;
                    if (shareManager != null) shareManager.DataRequested -= SendShare;
                    shareManager = null;
                };
            }
            pendingShare = data;
            DataTransferManagerInterop.ShowShareUIForWindow(owner);
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or ArgumentException or
            UnauthorizedAccessException or NotSupportedException)
        {
            pendingShare = null;
            Status("Windows couldn’t open Share. Try Copy Address.");
        }
    }

    private void SendShare(DataTransferManager sender, DataRequestedEventArgs args)
    {
        var data = pendingShare;
        pendingShare = null;
        if (data == null || closed) args.Request.FailWithDisplayText("Choose a page to share in Search.");
        else args.Request.Data = data;
    }
}
