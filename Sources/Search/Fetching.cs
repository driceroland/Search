using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed class Fetches(App app) : IDisposable
{
    private readonly List<Transfer> transfers = [];
    private readonly DownloadFolders folders = new();

    internal event Action<string>? Changed;
    internal Func<SaveFileDialog, string?>? ChooseForTest { get; set; }
    internal Func<Download, bool>? ConfirmRepeatForTest { get; set; }
    internal int ActiveCount => transfers.Count(item => item.IsRunning);

    internal IEnumerable<Transfer> Listed(string profile) =>
        transfers.Where(item => item.Profile == profile && !item.Private);

    internal IEnumerable<Transfer> Running(string profile) =>
        transfers.Where(item => item.Profile == profile && item.IsRunning);

    internal string DefaultFolder => string.IsNullOrWhiteSpace(app.Prefs.DownloadFolder)
        ? WindowsFolders.Downloads : app.Prefs.DownloadFolder;

    internal void PreferencesChanged()
    {
        if (!app.Prefs.AskToSaveDownloads || !app.Prefs.RememberDownloadFolder)
            folders.Clear();
    }

    internal void ForgetFolder(Guid space) => folders.Forget(space);

    internal void Start(BrowserWindow owner, TabPage source, Guid space, CoreWebView2DownloadStartingEventArgs args)
    {
        var deferral = args.GetDeferral();
        _ = owner.Dispatcher.BeginInvoke(() =>
        {
            try
            {
                if (owner.IsClosed || source.IsDisposed)
                {
                    args.Cancel = true;
                    return;
                }
                SelectDestination(owner, source, space, args);
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException or
                InvalidOperationException or COMException)
            {
                args.Cancel = true;
                owner.Status("Couldn't start the download. " + error.Message);
            }
            finally
            {
                deferral.Complete();
            }
        });
    }

    private void SelectDestination(BrowserWindow owner, TabPage source, Guid space, CoreWebView2DownloadStartingEventArgs args)
    {
        var operation = args.DownloadOperation;
        var profile = App.ProfileName(source.Profile);
        var isPrivate = source.Tab.Private;
        var ask = app.Prefs.AskToSaveDownloads;
        var address = isPrivate ? "" : Loot.AddressOf(operation.Uri);
        var name = Loot.FileName(args.ResultFilePath);

        if (!ask && !isPrivate && app.Prefs.WarnDownloadingTwice &&
            Loot.Duplicate(address, Listed(profile).Where(item => item.IsRunning || item.IsPaused).Select(item => item.Record),
                app.Library(profile).Downloads) is { } duplicate)
        {
            if (duplicate.Status == "Downloading")
            {
                args.Cancel = true;
                owner.ShowDownloads();
                return;
            }

            var makeAnother = app.IsTest && ConfirmRepeatForTest is { } choose ? choose(duplicate) :
                MessageBox.Show(owner, $"{duplicate.Name} is already in Downloads. Download another copy?",
                    "Download again", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes;
            if (!makeAnother)
            {
                args.Cancel = true;
                return;
            }
        }

        string? path;
        if (ask || !Loot.CanWriteTo(DefaultFolder))
        {
            var initial = folders.Initial(space, isPrivate, ask && app.Prefs.RememberDownloadFolder, DefaultFolder);
            var picker = new SaveFileDialog { FileName = name, InitialDirectory = initial };
            path = app.IsTest && ChooseForTest is { } select ? select(picker) :
                picker.ShowDialog(owner) == true ? picker.FileName : null;
            if (path is null)
            {
                args.Cancel = true;
                return;
            }
            if (ReservedPath(path))
            {
                args.Cancel = true;
                owner.Status("Another download is using that destination.");
                return;
            }
            folders.Remember(space, isPrivate, ask && app.Prefs.RememberDownloadFolder, path);
        }
        else path = Loot.AvailablePath(DefaultFolder, name, ReservedPath);

        args.ResultFilePath = path;
        var transfer = new Transfer(operation, profile, isPrivate,
            new Download(Path.GetFileName(path), address, path, "Downloading", DateTimeOffset.UtcNow));
        transfers.Insert(0, transfer);
        transfer.StateHandler = (_, _) => StateChanged(transfer);
        operation.StateChanged += transfer.StateHandler;
        owner.Status(isPrivate ? "Downloading privately." : "Downloading " + transfer.Record.Name);
        Refresh(profile);
    }

    private bool ReservedPath(string path) => transfers.Any(item =>
        (item.IsRunning || item.CanResume) && item.Record.Path.Equals(path, StringComparison.OrdinalIgnoreCase));

    private void StateChanged(Transfer item)
    {
        if (item.Operation.State == CoreWebView2DownloadState.Completed)
        {
            if (!item.Private)
            {
                Loot.Add(app.Library(item.Profile).Downloads, item.Record with { Status = "Completed" });
                app.Dirty();
            }
            Detach(item);
        }
        else if (item.Operation.State == CoreWebView2DownloadState.Interrupted &&
                 (item.Private || item.Operation.InterruptReason == CoreWebView2DownloadInterruptReason.UserCanceled))
            Detach(item);
        else item.Measure(reset: true);

        Refresh(item.Profile);
    }

    internal void Dismiss(Transfer item)
    {
        if (item.IsRunning || item.CanResume)
        {
            item.Operation.Cancel();
            return;
        }
        Detach(item);
        Refresh(item.Profile);
    }

    internal void ForgetAddresses(string profile)
    {
        foreach (var item in Listed(profile))
            item.Record = item.Record with { Url = "" };
        Refresh(profile);
    }

    internal void Refresh(string profile) => Changed?.Invoke(profile);

    private void Detach(Transfer item)
    {
        if (!transfers.Remove(item)) return;
        if (item.StateHandler is not { } handler) return;
        try { item.Operation.StateChanged -= handler; }
        catch (Exception error) when (error is COMException or InvalidOperationException) { }
    }

    public void Dispose()
    {
        foreach (var item in transfers.ToArray()) Detach(item);
    }
}

internal sealed class Transfer(CoreWebView2DownloadOperation operation, string profile, bool isPrivate, Download record)
{
    private readonly Stopwatch time = Stopwatch.StartNew();
    private double lastTime;
    private long lastBytes;
    private double rate;

    internal CoreWebView2DownloadOperation Operation { get; } = operation;
    internal string Profile { get; } = profile;
    internal bool Private { get; } = isPrivate;
    internal Download Record { get; set; } = record;
    internal EventHandler<object>? StateHandler { get; set; }
    internal bool IsRunning => Operation.State == CoreWebView2DownloadState.InProgress;
    internal bool CanResume => Operation.State == CoreWebView2DownloadState.Interrupted && Operation.CanResume;
    internal bool IsPaused => Operation.State == CoreWebView2DownloadState.Interrupted &&
        Operation.InterruptReason == CoreWebView2DownloadInterruptReason.UserPaused;
    internal double? Fraction => Operation.TotalBytesToReceive is > 0 and var total
        ? Math.Clamp((double)Operation.BytesReceived / total, 0, 1) : null;

    internal string Label(bool speed)
    {
        var status = IsPaused ? "Paused" : IsRunning ? "" : "Interrupted";
        var length = Loot.Size(Operation.BytesReceived);
        if (Operation.TotalBytesToReceive is > 0 and var total) length += " of " + Loot.Size(total);
        if (IsRunning && speed && Measure() > 0) length += " · " + Loot.Size(rate) + "/s";
        return status.Length == 0 ? length : status + " · " + length;
    }

    internal double Measure(bool reset = false)
    {
        var elapsed = time.Elapsed.TotalSeconds;
        var bytes = Operation.BytesReceived;
        var interval = elapsed - lastTime;
        if (reset) rate = 0;
        else if (interval < .5) return rate;
        else rate = Math.Max(0, bytes - lastBytes) / interval;
        lastTime = elapsed;
        lastBytes = bytes;
        return rate;
    }
}

internal static class WindowsFolders
{
    private static readonly Guid DownloadsId = new("374DE290-123F-4565-9164-39C4925E467B");
    private static readonly Guid ScreenshotsId = new("B7BEDE81-DF94-4682-A7D8-57A52620B86F");

    internal static string Downloads => KnownPath(DownloadsId) ??
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");

    internal static string Screenshots => KnownPath(ScreenshotsId) ??
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "Screenshots");

    private static string? KnownPath(Guid id)
    {
        const uint DontVerify = 0x4000;
        var result = SHGetKnownFolderPath(in id, DontVerify, IntPtr.Zero, out var path);
        try { return result >= 0 ? Marshal.PtrToStringUni(path) : null; }
        finally { if (path != IntPtr.Zero) Marshal.FreeCoTaskMem(path); }
    }

    [DllImport("shell32.dll")]
    private static extern int SHGetKnownFolderPath(in Guid id, uint flags, IntPtr token, out IntPtr path);
}
