using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Interop;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;
using Interrupt = Microsoft.Web.WebView2.Core.CoreWebView2DownloadInterruptReason;

namespace Search.Windows;

internal sealed partial class TabPage
{
    // DownloadStarting doesn't identify the request method. Only offer a fresh
    // request when we saw the matching, bodyless document request on this view.
    private DownloadRequest? latestDownload;

    private void ObserveDownloadRequest(CoreWebView2WebResourceRequestedEventArgs args)
    {
        if (Tab.Private || args.ResourceContext != CoreWebView2WebResourceContext.Document) return;
        latestDownload = null;
        try
        {
            var request = args.Request;
            latestDownload = DownloadRequest.ForRetry(request.Uri, request.Method, request.Content != null);
        }
        catch (Exception error) when (error is COMException or InvalidOperationException) { }
    }

    internal DownloadRequest? TakeDownloadRequest(string uri)
    {
        var request = latestDownload;
        latestDownload = null;
        return request != null && Uri.TryCreate(uri, UriKind.Absolute, out var address) &&
            address.AbsoluteUri == request.Address.AbsoluteUri ? request : null;
    }
}

internal enum DownloadRepeat { Cancel, Reveal, Again }
internal enum TransferState { Downloading, Pausing, Paused, Resuming, Failed }

internal sealed class Fetches(App app) : IDisposable
{
    private readonly List<Transfer> transfers = [];
    private readonly DownloadFolders folders = new();
    private readonly Dictionary<string, DateTimeOffset> completed = new(StringComparer.OrdinalIgnoreCase);
    private readonly Queue<Transfer> refused = new();
    private bool rowIcons = app.Prefs.DownloadIcons;
    private bool asking;
    private bool disposed;

    internal event Action<string>? Changed;
    internal event Action? RowButtonsChanged;
    internal Func<SaveFileDialog, string?>? ChooseForTest { get; set; }
    internal Func<OpenFolderDialog, string?>? FolderForTest { get; set; }
    internal Func<Download, DownloadRepeat>? ConfirmRepeatForTest { get; set; }
    internal Action<string>? RevealForTest { get; set; }
    internal int ActiveCount => transfers.Count(item => item.IsRunning);
    internal bool JustCompleted(string profile) => completed.GetValueOrDefault(profile) > DateTimeOffset.UtcNow;

    internal IEnumerable<Transfer> Listed(string profile) =>
        transfers.Where(item => item.Profile == profile && !item.Private);

    internal IEnumerable<Transfer> Running(string profile) =>
        transfers.Where(item => item.Profile == profile && item.IsRunning);

    private DownloadScope Scope(string profile, Guid space) =>
        new(profile, app.Prefs.UsesSpaces ? space : null);

    internal string FolderFor(BrowserWindow window) =>
        Scope(window.CurrentProfile, window.ActiveProfileSpace.Id).Folder(app.Prefs, WindowsFolders.Downloads);

    internal bool SetDestination(BrowserWindow owner, bool perSpace, bool reset = false)
    {
        var prefs = app.Prefs;
        if (owner.PrivateWindow || owner.IsClosed || perSpace && !prefs.UsesSpaces) return false;
        var profile = owner.CurrentProfile;
        var id = owner.ActiveProfileSpace.Id;
        var scope = new DownloadScope(profile, perSpace ? id : null);
        string? path = null;
        if (!reset)
        {
            var picker = new OpenFolderDialog
            {
                Title = perSpace ? "Downloads in this space go here" : "Downloads in this profile go here",
                InitialDirectory = scope.Folder(prefs, WindowsFolders.Downloads)
            };
            path = app.IsTest ? FolderForTest?.Invoke(picker) :
                picker.ShowDialog(owner) == true ? picker.FolderName : null;
            if (string.IsNullOrEmpty(path) || owner.IsClosed || !Directory.Exists(path)) return false;
        }
        if (perSpace)
        {
            if (reset) prefs.SpaceDownloadFolders?.Remove(id);
            else (prefs.SpaceDownloadFolders ??= [])[id] = path!;
        }
        else
        {
            if (reset) prefs.ProfileDownloadFolders?.Remove(profile);
            else (prefs.ProfileDownloadFolders ??= [])[profile] = path!;
        }
        app.Dirty();
        return true;
    }

    internal void PreferencesChanged()
    {
        if (!app.Prefs.AskToSaveDownloads || !app.Prefs.RememberDownloadFolder)
            folders.Clear();
        if (rowIcons == app.Prefs.DownloadIcons) return;
        rowIcons = app.Prefs.DownloadIcons;
        RowButtonsChanged?.Invoke();
    }

    internal void ForgetFolder(Guid space)
    {
        folders.Forget(space);
        foreach (var item in transfers.Where(item => item.Space == space).ToArray()) Dismiss(item);
    }

    internal void Start(BrowserWindow owner, TabPage source, Guid space, CoreWebView2DownloadStartingEventArgs args)
    {
        var deferral = args.GetDeferral();
        var request = source.TakeDownloadRequest(args.DownloadOperation.Uri);
        _ = owner.Dispatcher.BeginInvoke(() =>
        {
            try
            {
                if (disposed || owner.IsClosed || source.IsDisposed)
                {
                    args.Cancel = true;
                    return;
                }
                SelectDestination(owner, source, space, args, request);
            }
            catch (Exception error) when (TransferProblem(error))
            {
                args.Cancel = true;
                owner.Status("Couldn't start the download. " + error.Message);
            }
            finally { deferral.Complete(); }
        });
    }

    private static bool TransferProblem(Exception error) => error is IOException or UnauthorizedAccessException or
        ArgumentException or InvalidOperationException or COMException or NotSupportedException;

    private string? Pick(BrowserWindow owner, string name, string folder)
    {
        var picker = new SaveFileDialog { FileName = name, InitialDirectory = folder, OverwritePrompt = false };
        if (app.IsTest) return ChooseForTest?.Invoke(picker);
        return picker.ShowDialog(owner) == true ? picker.FileName : null;
    }

    private void SelectDestination(BrowserWindow owner, TabPage source, Guid space,
        CoreWebView2DownloadStartingEventArgs args, DownloadRequest? request)
    {
        var operation = args.DownloadOperation;
        var profile = App.ProfileName(source.Profile);
        var isPrivate = source.Tab.Private;
        var ask = app.Prefs.AskToSaveDownloads;
        var address = isPrivate ? "" : Loot.AddressOf(operation.Uri);
        var name = Loot.FileName(args.ResultFilePath);
        if (StopAutomaticRestart(args, profile, isPrivate)) return;

        if (!ask && !isPrivate && app.Prefs.WarnDownloadingTwice &&
            Loot.Duplicate(address, Listed(profile).Where(item => item.IsRunning || item.IsPaused).Select(item => item.Record),
                app.Library(profile).Downloads) is { } duplicate)
        {
            if (Listed(profile).FirstOrDefault(item => ReferenceEquals(item.Record, duplicate)) is { } ongoing)
            {
                args.Cancel = true;
                ongoing.Spotlight();
                owner.ShowDownloads();
                owner.Status("Already downloading " + duplicate.Name);
                Refresh(profile);
                return;
            }

            var answer = app.IsTest ? ConfirmRepeatForTest?.Invoke(duplicate) ?? DownloadRepeat.Cancel :
                owner.AskDownloadAgain(duplicate);
            if (answer != DownloadRepeat.Again || owner.IsClosed)
            {
                args.Cancel = true;
                if (answer == DownloadRepeat.Reveal && File.Exists(duplicate.Path))
                {
                    if (app.IsTest) RevealForTest?.Invoke(duplicate.Path);
                    else DownloadsPanel.Reveal(owner, duplicate.Path);
                }
                return;
            }
        }

        string? path;
        var scope = Scope(profile, space);
        var destination = scope.Folder(app.Prefs, WindowsFolders.Downloads);
        var remember = ask && app.Prefs.RememberDownloadFolder;
        var automatic = !ask && Loot.CanWriteTo(destination);
        if (!automatic)
        {
            var initial = folders.Initial(scope, isPrivate, remember, destination);
            path = Pick(owner, name, initial);
            if (path == null || owner.IsClosed || disposed)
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
            if (!ask && !isPrivate) KeepFolder(scope, destination, path);
            folders.Remember(scope, isPrivate, remember, path, destination);
            name = Path.GetFileName(path);
            path = Loot.AvailablePath(Path.GetDirectoryName(path)!, name, ReservedPath);
        }
        else path = Loot.AvailablePath(destination, name, ReservedPath);

        var transfer = new Transfer(operation, profile, isPrivate, space, owner, request, name, automatic,
            new Download(Path.GetFileName(path), address, path, "Downloading", DateTimeOffset.UtcNow))
            { SourceTab = source.Tab.Id };
        PrepareFile(transfer, args);
        transfers.Insert(0, transfer);
        completed.Remove(profile);
        Attach(transfer, operation);
        owner.Status(isPrivate ? "Downloading privately." : "Downloading " + transfer.Record.Name);
        Refresh(profile);
        app.DownloadBegan(owner, profile, name);
    }

    private bool ReservedPath(string path) => ReservedPath(path, except: null);
    private bool ReservedPath(string path, Transfer? except) => transfers.Any(item => item != except &&
        (item.IsRunning || item.CanResume) && item.Record.Path.Equals(path, StringComparison.OrdinalIgnoreCase));

    // WebView2 deletes its destination by name when Cancel is called, even if a
    // different file now occupies that path. Never hand it the user's final path.
    private static void PrepareFile(Transfer item, CoreWebView2DownloadStartingEventArgs args)
    {
        var file = new DownloadFile(item.Record.Path);
        try { args.ResultFilePath = file.Partial; }
        catch { _ = file.RemoveEmptyFolder(); throw; }
        item.File = file;
    }

    private async Task Publish(Transfer item, CoreWebView2DownloadOperation operation)
    {
        if (item.File is not { } file) return;
        var path = item.Record.Path;
        for (var attempt = 0; transfers.Contains(item) && item.Operation == operation; attempt++)
        {
            try
            {
                // This rename stays on the same volume and preserves the browser's
                // security metadata. No file already at the destination is replaced.
                File.Move(file.Partial, path, overwrite: false);
                item.Record = item.Record with { Name = Path.GetFileName(path), Path = path, Status = "Completed" };
                if (!item.Private) Remember(item.Profile, item.Record);
                Detach(item, cancel: false);
                if (!Running(item.Profile).Any()) completed[item.Profile] = DateTimeOffset.UtcNow.AddSeconds(5);
                Refresh(item.Profile);
                return;
            }
            catch (Exception error) when (TransferProblem(error))
            {
                if (attempt < 20 && (File.Exists(path) || Directory.Exists(path)))
                {
                    try
                    {
                        path = Loot.AvailablePath(Path.GetDirectoryName(item.Record.Path)!, item.RetryName, ReservedPath);
                        continue;
                    }
                    catch (IOException) { }
                }
                // Some runtimes issue Completed just before releasing the file handle.
                if (attempt < 20 && (error.HResult & 0xffff) is 32 or 33)
                {
                    await Task.Delay(50);
                    continue;
                }
                if (item.Owner.TryGetTarget(out var owner) && !owner.IsClosed)
                    owner.Status("Couldn't move the download. " + error.Message);
                if (item.Private) Detach(item, cancel: false);
                else
                {
                    item.State = TransferState.Failed;
                    item.Failure = "Couldn't move the downloaded file from " + file.Partial + ". " + error.Message;
                }
                Refresh(item.Profile);
                return;
            }
        }
    }

    // On a truncated response WebView2 can raise DownloadStarting again with the
    // same interrupt reason, leaving the first operation "InProgress" forever
    // if this is treated as a duplicate click. Keep one failed row for Retry.
    private bool StopAutomaticRestart(CoreWebView2DownloadStartingEventArgs args, string profile, bool isPrivate)
    {
        var next = args.DownloadOperation;
        var reason = next.InterruptReason;
        if (reason is not (Interrupt.ServerContentLengthMismatch or Interrupt.NetworkFailed or
            Interrupt.NetworkDisconnected or Interrupt.NetworkTimeout or Interrupt.NetworkServerDown or
            Interrupt.ServerFailed or Interrupt.FileTooShort)) return false;
        var previous = Running(profile).FirstOrDefault(item => item.Private == isPrivate &&
            item.State == TransferState.Downloading && item.Operation.InterruptReason == reason &&
            item.Operation.Uri == next.Uri);
        if (previous == null) return false;
        args.Cancel = true;
        if (isPrivate) Detach(previous, cancel: true);
        else
        {
            StopOperation(previous, cancel: true);
            previous.State = TransferState.Failed;
            previous.Failure = Transfer.Reason(reason);
        }
        Refresh(profile);
        return true;
    }

    private void Attach(Transfer item, CoreWebView2DownloadOperation operation)
    {
        item.Operation = operation;
        item.State = TransferState.Downloading;
        item.Failure = null;
        item.ResetMeter();
        item.StateHandler = (_, _) =>
        {
            if (item.Operation == operation && item.StateHandler != null && transfers.Contains(item))
                StateChanged(item);
        };
        operation.StateChanged += item.StateHandler;
        operation.BytesReceivedChanged += item.Progress;
    }

    private void StateChanged(Transfer item)
    {
        var operation = item.Operation;
        if (operation.State == CoreWebView2DownloadState.Completed)
        {
            _ = Publish(item, operation);
            return;
        }
        else if (operation.State == CoreWebView2DownloadState.Interrupted)
        {
            var reason = operation.InterruptReason;
            if (item.Private || reason == Interrupt.UserCanceled)
                Detach(item, cancel: false);
            else if (reason == Interrupt.UserPaused && operation.CanResume)
            {
                item.State = TransferState.Paused;
            }
            else
            {
                item.State = TransferState.Failed;
                item.Failure = Transfer.Reason(reason);
                if (reason == Interrupt.FileAccessDenied && item.InDefaultFolder && item.CanRetry &&
                    operation.BytesReceived == 0)
                {
                    item.InDefaultFolder = false;
                    refused.Enqueue(item);
                    _ = app.Dispatcher.BeginInvoke(MoveRefused);
                }
            }
        }
        else
        {
            item.State = TransferState.Downloading;
            item.Failure = null;
            item.ResetMeter();
        }
        Refresh(item.Profile);
    }

    internal void Saved(BrowserWindow owner, string profile, bool isPrivate, string path, string? address)
    {
        var name = Path.GetFileName(path);
        if (!isPrivate)
        {
            Remember(profile, new Download(name, Loot.AddressOf(address), path, "Completed", DateTimeOffset.UtcNow));
            Refresh(profile);
        }
        owner.Status("Saved " + name);
    }

    private void Remember(string profile, Download record)
    {
        Loot.Add(app.Library(profile).Downloads, record);
        app.Dirty();
    }

    private void KeepFolder(DownloadScope scope, string refusedFolder, string path)
    {
        if (Path.GetDirectoryName(path) is not { } folder || !Loot.CanWriteTo(folder)) return;
        if (scope.ReplaceRefused(app.Prefs, WindowsFolders.Downloads, refusedFolder, folder)) app.Dirty();
    }

    // Some folders pass Search's own write check but reject the browser process.
    // Ask once for simultaneous refusals. Subsequent attempts follow the new folder.
    private void MoveRefused()
    {
        if (asking || disposed) return;
        asking = true;
        try
        {
            while (refused.TryDequeue(out var item))
            {
                if (!transfers.Contains(item) || !item.CanRetry || !item.Owner.TryGetTarget(out var owner) || owner.IsClosed)
                    continue;
                var scope = Scope(item.Profile, item.Space);
                var destination = scope.Folder(app.Prefs, WindowsFolders.Downloads);
                if (string.Equals(Path.GetDirectoryName(item.Record.Path), destination, StringComparison.OrdinalIgnoreCase) ||
                    !Loot.CanWriteTo(destination))
                {
                    var path = Pick(owner, item.RetryName, destination);
                    if (path == null || ReservedPath(path))
                    {
                        refused.Clear();
                        return;
                    }
                    KeepFolder(scope, destination, path);
                    item.RetryName = Path.GetFileName(path);
                    _ = Retry(owner, item, path);
                }
                else _ = Retry(owner, item, Loot.AvailablePath(destination, item.RetryName, ReservedPath));
            }
        }
        catch (Exception error) when (TransferProblem(error)) { refused.Clear(); }
        finally { asking = false; }
    }

    internal void Pause(Transfer item) => SetPaused(item, true);
    internal void Resume(Transfer item) => SetPaused(item, false);

    private void SetPaused(Transfer item, bool pause)
    {
        if (!transfers.Contains(item) || !(pause ? item.CanPause : item.CanResume)) return;
        if (!pause && (File.Exists(item.Record.Path) || Directory.Exists(item.Record.Path)))
        {
            StopOperation(item, cancel: true);
            item.State = TransferState.Failed;
            item.Failure = "The file changed while the download was stopped.";
            Refresh(item.Profile);
            return;
        }
        var previous = item.State;
        item.State = pause ? TransferState.Pausing : TransferState.Resuming;
        try
        {
            if (pause) item.Operation.Pause(); else item.Operation.Resume();
        }
        catch (Exception error) when (TransferProblem(error))
        {
            item.State = previous;
            item.Failure = error.Message;
        }
        Refresh(item.Profile);
    }

    // Start from zero in a dedicated view of the same regular profile. This keeps
    // authentication in WebView2, even if the initiating tab was closed meanwhile.
    internal async Task Retry(BrowserWindow owner, Transfer item, string? picked = null)
    {
        if (disposed || owner.IsClosed || owner.CurrentProfile != item.Profile || owner.PrivateWindow ||
            !transfers.Contains(item) || !item.CanRetry || item.Request is not { } request) return;

        StopOperation(item, cancel: true);
        using var attempt = new CancellationTokenSource();
        item.Pending = attempt;
        item.State = TransferState.Resuming;
        item.Failure = null;
        item.Owner.SetTarget(owner);
        var started = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        CoreWebView2Controller? controller = null;
        bool Current() => item.Pending == attempt && !attempt.IsCancellationRequested && transfers.Contains(item);
        try
        {
            var folder = Path.GetDirectoryName(item.Record.Path) ??
                Scope(item.Profile, item.Space).Folder(app.Prefs, WindowsFolders.Downloads);
            var path = picked ?? Loot.AvailablePath(folder, item.RetryName, candidate => ReservedPath(candidate, item));
            item.Record = item.Record with { Name = Path.GetFileName(path), Path = path };
            Refresh(item.Profile);
            var options = app.Runtime.CreateCoreWebView2ControllerOptions();
            options.ProfileName = item.Profile;
            controller = await app.Runtime.CreateCoreWebView2ControllerAsync(new WindowInteropHelper(owner).EnsureHandle(), options);
            if (!Current()) return;
            if (owner.IsClosed) throw new InvalidOperationException("The downloads window closed.");
            controller.IsVisible = false;
            var core = controller.CoreWebView2;
            if (core.Profile.IsInPrivateModeEnabled || !core.Profile.ProfileName.Equals(item.Profile, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("The original profile is unavailable.");
            core.Settings.IsScriptEnabled = false;
            core.Settings.IsWebMessageEnabled = false;
            core.Settings.AreHostObjectsAllowed = false;
            core.Settings.AreDefaultScriptDialogsEnabled = false;
            core.BasicAuthenticationRequested += (_, args) => args.Cancel = true;
            core.PermissionRequested += (_, args) => args.State = CoreWebView2PermissionState.Deny;
            core.NewWindowRequested += (_, args) => args.Handled = true;
            core.NavigationStarting += (_, args) =>
            {
                if (!Current() || !Uri.TryCreate(args.Uri, UriKind.Absolute, out var address) ||
                    address.Scheme is not ("http" or "https") || address.UserInfo.Length != 0 ||
                    request.Address.Scheme == "https" && address.Scheme != "https")
                {
                    args.Cancel = true;
                    started.TrySetException(new IOException("The download redirected to an unsupported address."));
                }
            };
            core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
                CoreWebView2WebResourceRequestSourceKinds.Document);
            core.WebResourceRequested += (_, args) =>
            {
                if (Current() && Uri.TryCreate(args.Request.Uri, UriKind.Absolute, out var address) &&
                    address.Scheme is "http" or "https")
                    PrivacyNavigation.ApplySignal(args.Request.Headers, app.Prefs.GlobalPrivacyControl);
            };
            core.NavigationCompleted += (_, args) =>
            {
                // A successful attachment cancels the top-level navigation, often
                // reporting ConnectionAborted before DownloadStarting arrives.
                if (args.IsSuccess || args.WebErrorStatus is not (CoreWebView2WebErrorStatus.OperationCanceled or
                    CoreWebView2WebErrorStatus.ConnectionAborted))
                    started.TrySetException(new IOException(args.IsSuccess
                        ? "The site returned a page instead of a download." : "The server could not be reached."));
            };
            core.DownloadStarting += (_, args) =>
            {
                args.Handled = true;
                if (item.Helper == controller && StopAutomaticRestart(args, item.Profile, isPrivate: false)) return;
                if (!Current() || started.Task.IsCompleted) { args.Cancel = true; return; }
                try
                {
                    PrepareFile(item, args);
                    Attach(item, args.DownloadOperation);
                    item.Pending = null;
                    item.Helper = controller;
                    started.TrySetResult();
                    Refresh(item.Profile);
                }
                catch (Exception error) when (TransferProblem(error))
                {
                    args.Cancel = true;
                    started.TrySetException(error);
                }
            };
            core.NavigateWithWebResourceRequest(app.Runtime.CreateWebResourceRequest(
                request.Address.AbsoluteUri, request.Method, null, ""));
            await started.Task.WaitAsync(TimeSpan.FromSeconds(90), attempt.Token);
        }
        catch (OperationCanceledException) when (attempt.IsCancellationRequested) { }
        catch (Exception error) when (TransferProblem(error) || error is TimeoutException)
        {
            if (Current())
            {
                item.State = TransferState.Failed;
                item.Failure = error.Message;
                Refresh(item.Profile);
            }
        }
        finally
        {
            if (item.Pending == attempt) item.Pending = null;
            if (controller != null && item.Helper != controller) CloseHelper(controller);
        }
    }

    internal void Dismiss(Transfer item)
    {
        if (!transfers.Contains(item)) return;
        Detach(item, cancel: true);
        Refresh(item.Profile);
    }

    internal void ForgetAddresses(string profile)
    {
        foreach (var item in Listed(profile))
            item.Record = item.Record with { Url = "" };
        Refresh(profile);
    }

    internal void Refresh(string profile) => Changed?.Invoke(profile);

    private static void CloseHelper(CoreWebView2Controller controller)
    {
        try { controller.Close(); }
        catch (Exception error) when (TransferProblem(error)) { }
    }

    private void StopOperation(Transfer item, bool cancel)
    {
        if (item.StateHandler is { } handler)
        {
            item.StateHandler = null;
            try
            {
                item.Operation.StateChanged -= handler;
                item.Operation.BytesReceivedChanged -= item.Progress;
                // Only WebView2 owns the partial file. Never delete the chosen path:
                // a user may have put a different file there during a pause.
                if (cancel) item.Operation.Cancel();
            }
            catch (Exception error) when (TransferProblem(error)) { }
        }
        if (item.File is { } file)
        {
            item.File = null;
            _ = file.RemoveEmptyFolder();
        }
        if (item.Helper is not { } controller) return;
        item.Helper = null;
        if (disposed) CloseHelper(controller);
        else _ = app.Dispatcher.BeginInvoke(() => CloseHelper(controller));
    }

    private void Detach(Transfer item, bool cancel)
    {
        if (!transfers.Remove(item)) return;
        item.Pending?.Cancel();
        item.Pending = null;
        StopOperation(item, cancel);
    }

    public void Dispose()
    {
        disposed = true;
        refused.Clear();
        foreach (var item in transfers.ToArray()) Detach(item, cancel: true);
    }
}

internal sealed class DownloadFile
{
    private readonly string folder;
    internal string Partial { get; }

    internal DownloadFile(string destination)
    {
        // Unlike Directory.CreateDirectory, CreateDirectoryW fails if the name
        // already exists. The original leaf and extension stay intact for WebView2.
        folder = Path.Combine(Path.GetDirectoryName(destination)!, ".search-" + Guid.NewGuid().ToString("N"));
        if (!CreateDirectoryW(folder, IntPtr.Zero))
            throw new IOException("Couldn't prepare a temporary download folder.",
                new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error()));
        Partial = Path.Combine(folder, Path.GetFileName(destination));
        try { File.SetAttributes(folder, FileAttributes.Hidden); }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { }
    }

    internal async Task RemoveEmptyFolder()
    {
        for (var attempt = 0; attempt < 8; attempt++)
        {
            try { Directory.Delete(folder, recursive: false); return; }
            catch (DirectoryNotFoundException) { return; }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException)
            {
                // The runtime removes its own partial asynchronously. Never
                // delete a file ourselves, even inside this temporary folder.
                await Task.Delay(100).ConfigureAwait(false);
            }
        }
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CreateDirectoryW(string name, IntPtr security);
}

internal sealed class Transfer(CoreWebView2DownloadOperation operation, string profile, bool isPrivate, Guid space,
    BrowserWindow owner, DownloadRequest? request, string retryName, bool automatic, Download record)
{
    private readonly Stopwatch time = Stopwatch.StartNew();
    private readonly DownloadMeter meter = new();
    private DateTimeOffset spotlightUntil;
    internal Guid SourceTab { get; init; }
    internal DownloadFile? File { get; set; }

    internal CoreWebView2DownloadOperation Operation { get; set; } = operation;
    internal CoreWebView2Controller? Helper { get; set; }
    internal CancellationTokenSource? Pending { get; set; }
    internal WeakReference<BrowserWindow> Owner { get; } = new(owner);
    internal string Profile { get; } = profile;
    internal bool Private { get; } = isPrivate;
    internal Guid Space { get; } = space;
    internal DownloadRequest? Request { get; } = request;
    internal string RetryName { get; set; } = retryName;
    internal bool InDefaultFolder { get; set; } = automatic;
    internal Download Record { get; set; } = record;
    internal EventHandler<object>? StateHandler { get; set; }
    internal TransferState State { get; set; } = TransferState.Downloading;
    internal string? Failure { get; set; }
    internal bool IsRunning => State is TransferState.Downloading or TransferState.Pausing or TransferState.Resuming;
    internal bool IsPaused => State == TransferState.Paused;
    internal bool CanPause => State == TransferState.Downloading && Request != null;
    internal bool CanResume => State is TransferState.Paused or TransferState.Failed && Request != null &&
        StateHandler != null && Operation.CanResume && Operation.InterruptReason is not
            (Interrupt.FileAccessDenied or Interrupt.FileFailed or Interrupt.FileNoSpace or Interrupt.FileTooLarge or
             Interrupt.FileNameTooLong or Interrupt.FileMalicious or Interrupt.FileBlockedByPolicy or
             Interrupt.FileSecurityCheckFailed or Interrupt.ServerCertificateProblem);
    internal bool CanRetry => !Private && State == TransferState.Failed && Request != null &&
        (StateHandler == null || Operation.InterruptReason is not (Interrupt.FileMalicious or Interrupt.FileBlockedByPolicy or
            Interrupt.FileSecurityCheckFailed or Interrupt.ServerCertificateProblem));
    internal long Received => StateHandler == null ? 0 : Operation.BytesReceived;
    internal long? Total => StateHandler != null && Operation.TotalBytesToReceive is { } total && total <= long.MaxValue
        ? (long)total : null;
    internal double? Fraction => Total is > 0 and var total ? Math.Clamp((double)Received / total, 0, 1) : null;
    internal bool Spotlit => DateTimeOffset.UtcNow < spotlightUntil;
    internal void Spotlight() => spotlightUntil = DateTimeOffset.UtcNow.AddSeconds(2);
    internal void ResetMeter() => meter.Reset(Received, time.Elapsed.TotalSeconds);
    internal void Progress(object? sender, object args)
    {
        if (sender == Operation && State == TransferState.Downloading && StateHandler != null)
            meter.Update(Received, time.Elapsed.TotalSeconds);
    }

    internal static string Reason(Interrupt reason) => reason switch
    {
        Interrupt.UserPaused => "The server doesn't let this download pause.",
        Interrupt.FileAccessDenied => "The selected folder denied access.",
        Interrupt.FileNoSpace => "There isn't enough free space.",
        Interrupt.FileNameTooLong => "The file name is too long.",
        Interrupt.FileTooLarge => "The file is too large for the destination.",
        Interrupt.FileMalicious or Interrupt.FileSecurityCheckFailed or Interrupt.FileBlockedByPolicy =>
            "The file was blocked by a security check or policy.",
        Interrupt.NetworkTimeout => "The download timed out.",
        Interrupt.NetworkDisconnected or Interrupt.NetworkFailed => "The connection was interrupted.",
        Interrupt.ServerCertificateProblem => "The server certificate could not be verified.",
        Interrupt.ServerUnauthorized or Interrupt.ServerForbidden => "The site refused access to the file.",
        Interrupt.ServerContentLengthMismatch or Interrupt.FileTooShort => "The server stopped before sending the whole file.",
        Interrupt.ServerFailed or Interrupt.NetworkServerDown => "The server couldn't provide the file.",
        _ => "The download failed (" + reason + ")."
    };

    internal string Label(bool speed)
    {
        var now = time.Elapsed.TotalSeconds;
        if (State == TransferState.Downloading) meter.Update(Received, now);
        var status = State switch
        {
            TransferState.Paused => "Paused",
            TransferState.Pausing => "Pausing…",
            TransferState.Resuming => "Resuming…",
            TransferState.Failed => "Failed",
            _ => meter.Stalled(now) ? "Stalled" : "Downloading"
        };
        var length = Loot.Size(Received);
        if (Total is > 0 and var total) length += " of " + Loot.Size(total);
        if (State == TransferState.Downloading && speed && meter.Speed(now) is { } rate) length += " · " + rate;
        return status + " · " + length;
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
