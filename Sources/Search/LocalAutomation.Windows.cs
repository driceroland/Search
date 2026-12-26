using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private LocalAutomationWindow? automationWindow;

    internal bool CanStartLocalAutomation =>
        !closed && !PrivateWindow && Prefs.EnableLocalAutomation && automationWindow is null;

    internal bool IsLocalAutomationRunning => automationWindow is { IsRunning: true };

    internal void ChooseLocalAutomationPlan()
    {
        if (!CanStartLocalAutomation) return;
        var window = new LocalAutomationWindow(() => !closed && !PrivateWindow && Prefs.EnableLocalAutomation)
        {
            Owner = this
        };
        automationWindow = window;
        window.Closed += (_, _) => automationWindow = null;
        window.Show();
    }

    internal void CancelLocalAutomation() => automationWindow?.Close();
}

internal sealed class LocalAutomationWindow : Window
{
    private readonly Func<bool> enabled;
    private readonly TextBlock outcome = Design.Text("Choose a JSON file to review its steps.", "Muted");
    private readonly ListBox steps = new() { MinHeight = 95, MaxHeight = 175 };
    private readonly TabControl tabs = new() { Visibility = Visibility.Collapsed };
    private readonly Button choose;
    private readonly Button run;
    private readonly Button cancel;
    private LocalAutomationPlan? plan;
    private CancellationTokenSource? runCancellation;
    private LocalAutomationPage? page;
    private bool closed;

    internal bool IsRunning => runCancellation is not null;

    internal LocalAutomationWindow(Func<bool> enabled)
    {
        this.enabled = enabled;
        Title = "Search — Local Automation";
        Width = 650;
        Height = 580;
        MinWidth = 475;
        MinHeight = 460;
        ShowInTaskbar = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        FontFamily = new FontFamily("Segoe UI");
        Design.Use(this, BackgroundProperty, "Ground");
        Design.Use(this, ForegroundProperty, "Ink");

        var layout = new DockPanel { Margin = new Thickness(16) };
        Content = layout;
        var heading = new StackPanel();
        DockPanel.SetDock(heading, Dock.Top);
        layout.Children.Add(heading);
        heading.Children.Add(Design.Text("Isolated browser test", "Ink", 19));
        heading.Children.Add(new TextBlock
        {
            Text = "This run uses a temporary test tab with built-in offline pages. Review the steps before approving the run.",
            TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 6, 0, 8)
        });
        var example = new Expander
        {
            Header = "JSON plan format",
            Margin = new Thickness(0, 0, 0, 8),
            Content = new TextBox
            {
                IsReadOnly = true, TextWrapping = TextWrapping.Wrap,
                Text = """
                    {"steps":[
                      {"op":"open","fixture":"first"},
                      {"op":"assertTitle","title":"First test page"},
                      {"op":"open","fixture":"second"},
                      {"op":"wait","ms":200},
                      {"op":"back"},
                      {"op":"assertUrl","url":"search-test://fixtures/first"},
                      {"op":"forward"},
                      {"op":"assertTitle","title":"Second test page"}
                    ]}
                    """
            }
        };
        heading.Children.Add(example);
        steps.Name = "LocalAutomationSteps";
        heading.Children.Add(steps);

        var footer = new DockPanel { Margin = new Thickness(0, 10, 0, 0) };
        DockPanel.SetDock(footer, Dock.Bottom);
        layout.Children.Add(footer);
        var buttons = new StackPanel { Orientation = Orientation.Horizontal };
        DockPanel.SetDock(buttons, Dock.Right);
        footer.Children.Add(buttons);
        choose = Button("Choose JSON…", "LocalAutomationChoose", PickFile);
        run = Button("Approve and run", "LocalAutomationApprove", async () => await Run());
        run.IsEnabled = false;
        cancel = Button("Close", "LocalAutomationStop", () =>
        {
            if (IsRunning) runCancellation?.Cancel();
            else Close();
        });
        buttons.Children.Add(choose);
        buttons.Children.Add(run);
        buttons.Children.Add(cancel);
        outcome.Name = "LocalAutomationOutcome";
        outcome.TextWrapping = TextWrapping.Wrap;
        outcome.VerticalAlignment = VerticalAlignment.Center;
        footer.Children.Add(outcome);

        tabs.Name = "LocalAutomationTabs";
        tabs.Margin = new Thickness(0, 10, 0, 0);
        layout.Children.Add(tabs);
        Closed += (_, _) =>
        {
            closed = true;
            runCancellation?.Cancel();
            _ = ReleasePage();
        };
    }

    private static Button Button(string label, string name, Action action)
    {
        var button = new Button { Content = label, Name = name, Padding = new Thickness(8, 4, 8, 4) };
        button.Margin = new Thickness(4, 0, 0, 0);
        button.Click += (_, _) => action();
        return button;
    }

    private void PickFile()
    {
        if (!enabled() || IsRunning) return;
        var dialog = new OpenFileDialog
        {
            Title = "Choose a local automation plan",
            Filter = "JSON test plans (*.json)|*.json",
            CheckFileExists = true,
            Multiselect = false,
            DereferenceLinks = false
        };
        if (dialog.ShowDialog(this) == true) LoadPlanFile(dialog.FileName);
    }

    internal void LoadPlanFile(string path)
    {
        if (!enabled() || IsRunning || closed) return;
        plan = null;
        run.IsEnabled = false;
        steps.Items.Clear();
        _ = ReleasePage();
        try
        {
            using var stream = File.OpenRead(LocalPlanPath(path));
            var buffer = new byte[LocalAutomationPlan.MaxBytes + 1];
            var length = stream.ReadAtLeast(buffer, buffer.Length, false);
            plan = LocalAutomationPlan.Parse(buffer.AsMemory(0, length));
            foreach (var step in plan.Steps) steps.Items.Add(step.Description);
            outcome.Text = $"{plan.Steps.Count} steps ready for review.";
            run.IsEnabled = true;
        }
        catch (FormatException error) { outcome.Text = error.Message; }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException)
        {
            outcome.Text = "Choose a readable JSON file on a local drive.";
        }
    }

    private static string LocalPlanPath(string path)
    {
        var full = Path.GetFullPath(path);
        var root = Path.GetPathRoot(full);
        if (root is not { Length: 3 } || root[1] != ':' ||
            new DriveInfo(root).DriveType is not (DriveType.Fixed or DriveType.Removable) ||
            !Path.GetExtension(full).Equals(".json", StringComparison.OrdinalIgnoreCase) || full.AsSpan(3).Contains(':'))
            throw new FormatException("Choose a JSON file on a local drive.");

        // A selected shortcut or redirected folder must not fetch a plan from another machine.
        for (string? item = full; item is not null; item = Path.GetDirectoryName(item))
            if ((File.GetAttributes(item) & (FileAttributes.ReparsePoint | FileAttributes.Offline)) != 0)
                throw new FormatException("Choose a JSON file outside redirected folders.");
        return full;
    }

    private async Task Run()
    {
        if (!enabled() || IsRunning || closed || plan is not { } approved) return;
        plan = null;
        using var cancellation = new CancellationTokenSource();
        using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(90));
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(cancellation.Token, deadline.Token);
        var token = linked.Token;
        runCancellation = cancellation;
        choose.IsEnabled = run.IsEnabled = false;
        cancel.Content = "Cancel run";
        outcome.Text = "Starting the isolated test tab…";
        var total = Stopwatch.StartNew();
        int index = 0;
        string? result = null;
        try
        {
            var active = page = new LocalAutomationPage();
            tabs.Items.Add(new TabItem { Header = "Offline test tab", Content = active.View, IsSelected = true });
            tabs.Visibility = Visibility.Visible;
            await active.Start(token).WaitAsync(TimeSpan.FromSeconds(25), token);
            for (; index < approved.Steps.Count; index++)
            {
                token.ThrowIfCancellationRequested();
                if (!enabled()) throw new OperationCanceledException();
                var step = approved.Steps[index];
                var elapsed = Stopwatch.StartNew();
                outcome.Text = $"Running step {index + 1} of {approved.Steps.Count}.";
                await active.Execute(step, token);
                token.ThrowIfCancellationRequested();
                if (!enabled()) throw new OperationCanceledException();
                steps.Items[index] = $"Passed · {elapsed.ElapsedMilliseconds} ms · {step.Description}";
                steps.ScrollIntoView(steps.Items[index]);
            }
            result = $"Passed {index} steps in {total.ElapsedMilliseconds} ms.";
        }
        catch (OperationCanceledException)
        {
            await Finish(deadline.IsCancellationRequested ? "The run reached its time limit." : "Run cancelled.");
        }
        catch (TimeoutException)
        {
            await Finish("The test tab did not respond in time.");
        }
        catch (LocalAutomationFailure error)
        {
            await Finish($"Step {index + 1} failed. {error.Message}");
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidOperationException or
                                      COMException or WebView2RuntimeNotFoundException or ArgumentException)
        {
            await Finish("Search couldn't use the isolated test tab.");
        }
        finally
        {
            runCancellation = null;
            if (!closed)
            {
                choose.IsEnabled = true;
                cancel.Content = "Close";
                if (result != null) outcome.Text = result;
            }
        }

        async Task Finish(string message)
        {
            var cleanup = ReleasePage();
            if (closed) return;
            if (!cleanup.IsCompleted) outcome.Text = "Closing the test tab…";
            try { await cleanup.WaitAsync(TimeSpan.FromSeconds(5)); }
            catch (TimeoutException) { }
            result = message;
        }
    }

    private Task ReleasePage()
    {
        if (page is not { } old) return Task.CompletedTask;
        page = null;
        tabs.Items.Clear();
        tabs.Visibility = Visibility.Collapsed;
        old.Dispose();
        return old.Cleanup;
    }
}

internal sealed class LocalAutomationFailure(string message) : Exception(message);

// This controller has no access to BrowserWindow, TabPage, or the application's WebView2 environment.
internal sealed class LocalAutomationPage : IDisposable
{
    internal WebView2CompositionControl View { get; } = new()
    {
        Focusable = false, IsHitTestVisible = false, AllowExternalDrop = false
    };
    internal Task Cleanup { get; private set; } = Task.CompletedTask;

    private string? profileFolder;
    private Task? initialization;
    private CoreWebView2? core;
    private bool disposed;
    private bool navigating;

    internal Task Start(CancellationToken token) => initialization = Initialize(token);

    private async Task Initialize(CancellationToken token)
    {
        profileFolder = Directory.CreateTempSubdirectory("Search-automation-").FullName;
        var scheme = new CoreWebView2CustomSchemeRegistration(LocalAutomationPlan.Scheme)
        {
            HasAuthorityComponent = true
        };
        var options = new CoreWebView2EnvironmentOptions(
            additionalBrowserArguments: "--disable-background-networking --disable-component-update --disable-sync --no-proxy-server --host-resolver-rules=\"MAP * ~NOTFOUND\"",
            customSchemeRegistrations: [scheme])
        {
            ExclusiveUserDataFolderAccess = true,
            AllowSingleSignOnUsingOSPrimaryAccount = false,
            AreBrowserExtensionsEnabled = false
        };
        var environment = await CoreWebView2Environment.CreateAsync(userDataFolder: profileFolder, options: options);
        token.ThrowIfCancellationRequested();
        if (disposed || !string.Equals(environment.UserDataFolder, profileFolder, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException();

        var controller = environment.CreateCoreWebView2ControllerOptions();
        controller.ProfileName = "LocalAutomation";
        controller.IsInPrivateModeEnabled = true;
        await View.EnsureCoreWebView2Async(environment, controller);
        token.ThrowIfCancellationRequested();
        if (disposed || View.CoreWebView2 is not { Profile.IsInPrivateModeEnabled: true } web ||
            web.Profile.ProfileName != controller.ProfileName)
            throw new InvalidOperationException();

        web.Settings.IsScriptEnabled = false;
        web.Settings.AreHostObjectsAllowed = false;
        web.Settings.IsWebMessageEnabled = false;
        web.Settings.AreDevToolsEnabled = false;
        web.Settings.AreBrowserAcceleratorKeysEnabled = false;
        web.Settings.AreDefaultContextMenusEnabled = false;
        web.Settings.AreDefaultScriptDialogsEnabled = false;
        web.Profile.IsGeneralAutofillEnabled = false;
        web.Profile.IsPasswordAutosaveEnabled = false;
        web.IsMuted = true;
        web.NavigationStarting += (_, args) =>
        {
            if (disposed || !navigating || args.IsRedirected || LocalAutomationPlan.FixtureAt(args.Uri) is null)
                args.Cancel = true;
        };
        web.FrameNavigationStarting += (_, args) => args.Cancel = true;
        web.NewWindowRequested += (_, args) => args.Handled = true;
        web.LaunchingExternalUriScheme += (_, args) => args.Cancel = true;
        web.PermissionRequested += (_, args) =>
        {
            args.SavesInProfile = false;
            args.State = CoreWebView2PermissionState.Deny;
        };
        web.ScreenCaptureStarting += (_, args) => args.Cancel = true;
        web.DownloadStarting += (_, args) => { args.Cancel = true; args.Handled = true; };
        web.BasicAuthenticationRequested += (_, args) => args.Cancel = true;
        web.ClientCertificateRequested += (_, args) => args.Cancel = true;
        web.WebResourceRequested += (_, args) => Respond(environment, args);
        web.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
            CoreWebView2WebResourceRequestSourceKinds.All);
        core = web;
    }

    private static void Respond(CoreWebView2Environment environment, CoreWebView2WebResourceRequestedEventArgs args)
    {
        if (args.ResourceContext == CoreWebView2WebResourceContext.Document && args.Request.Method == "GET" &&
            LocalAutomationPlan.FixtureAt(args.Request.Uri) is { } fixture)
        {
            // Both strings come from built-in fixtures. No plan text enters the document.
            var html = $$"""
                <!doctype html>
                <html lang="en"><meta charset="utf-8"><title>{{fixture.Title}}</title>
                <style>body { font: 16px system-ui; margin: 3em; background: #e8f3fb; color: #17364b; }</style>
                <h1>{{fixture.Title}}</h1>
                <p>Built-in offline fixture: {{fixture.Name}}</p>
                """;
            args.Response = environment.CreateWebResourceResponse(new MemoryStream(Encoding.UTF8.GetBytes(html), writable: false),
                200, "OK", "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\n" +
                "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'");
        }
        else
        {
            args.Response = environment.CreateWebResourceResponse(null, 403, "Forbidden", "");
        }
    }

    internal async Task Execute(LocalAutomationPlan.Step step, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        var web = core ?? throw new InvalidOperationException();
        switch (step.Action)
        {
            case LocalAutomationPlan.Operation.Open:
                await Navigate(web, () => web.Navigate(LocalAutomationPlan.FixtureByName(step.Value)!.Url), token);
                break;
            case LocalAutomationPlan.Operation.Back:
                if (!web.CanGoBack) throw new LocalAutomationFailure("There is no previous test page.");
                await Navigate(web, web.GoBack, token);
                break;
            case LocalAutomationPlan.Operation.Forward:
                if (!web.CanGoForward) throw new LocalAutomationFailure("There is no next test page.");
                await Navigate(web, web.GoForward, token);
                break;
            case LocalAutomationPlan.Operation.AssertTitle:
                if (!string.Equals(web.DocumentTitle, step.Value, StringComparison.Ordinal))
                    throw new LocalAutomationFailure("The title didn't match.");
                break;
            case LocalAutomationPlan.Operation.AssertUrl:
                if (!string.Equals(web.Source, step.Value, StringComparison.Ordinal))
                    throw new LocalAutomationFailure("The URL didn't match.");
                break;
            case LocalAutomationPlan.Operation.Wait:
                await Task.Delay(step.Milliseconds, token);
                break;
        }
    }

    private async Task Navigate(CoreWebView2 web, Action start, CancellationToken token)
    {
        var loaded = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        void Completed(object? sender, CoreWebView2NavigationCompletedEventArgs args) =>
            loaded.TrySetResult(args.IsSuccess && LocalAutomationPlan.FixtureAt(web.Source) is not null);
        web.NavigationCompleted += Completed;
        navigating = true;
        try
        {
            start();
            if (!await loaded.Task.WaitAsync(TimeSpan.FromSeconds(12), token))
                throw new LocalAutomationFailure("The offline fixture couldn't load.");
        }
        finally
        {
            navigating = false;
            if (!disposed) web.NavigationCompleted -= Completed;
        }
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        core = null;
        View.Dispose();
        if (profileFolder is { } folder) Cleanup = Task.Run(() => RemoveProfile(folder, initialization));
    }

    private static async Task RemoveProfile(string folder, Task? initialization)
    {
        // Controller creation can still be returning while the run is being cancelled.
        if (initialization is not null)
        {
            try { await initialization.ConfigureAwait(false); }
            catch (Exception) { }
        }
        for (var attempt = 0; attempt < 20; attempt++)
        {
            try
            {
                if (!Directory.Exists(folder) || (File.GetAttributes(folder) & FileAttributes.ReparsePoint) != 0) return;
                Directory.Delete(folder, recursive: true);
                return;
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException)
            {
                await Task.Delay(250).ConfigureAwait(false);
            }
        }
    }
}
