using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private ExtensionView? extensionPopup;
    private ExtensionView? extensionPanel;
    internal ExtensionView? OpenExtensionPopup => extensionPopup;
    internal ExtensionView? OpenExtensionPanel => extensionPanel;

    private void CloseExtensionPopup()
    {
        var current = extensionPopup;
        extensionPopup = null;
        current?.Dispose();
    }

    private void CloseExtensionPanel()
    {
        if (extensionPanel == null) return;
        var current = extensionPanel;
        extensionPanel = null;
        current.Dispose();
        accessory.Children.Clear();
        accessory.Width = 0;
    }

    internal void RefreshExtensionViews()
    {
        if (extensionPanel is { } side && !side.StillEnabled) CloseExtensionPanel();
        if (extensionPopup is { } card && !card.StillEnabled) DismissOverlay();
        DrawChrome();
    }

    internal async Task ShowExtension(string id, bool side, FrameworkElement? anchor = null, bool options = false)
    {
        if (closed || PrivateWindow || Active?.Private == true || Transient ||
            !Library.ExtensionPages.TryGetValue(id, out var entry) || !entry.Enabled) return;
        var path = options ? entry.Options : side ? entry.Panel : entry.Popup;
        if (ExtensionEntry.Page(id, path) is not { } address) return;
        var profile = CurrentProfile;
        try
        {
            if (await BrowserProfile() is not { } runtime ||
                !(await runtime.GetBrowserExtensionsAsync()).Any(item => item.Id == id && item.IsEnabled) ||
                closed || PrivateWindow || CurrentProfile != profile || Active?.Private == true ||
                Library.ExtensionPages.GetValueOrDefault(id) != entry) return;
            DismissOverlay();
            if (side && extensionPanel?.Id == id && extensionPanel.Address == address)
            {
                CloseExtensionPanel();
                return;
            }
            var view = new ExtensionView(this, profile, id, entry, address, side);
            if (side)
            {
                ClosePeek();
                CloseDownloadsPopup();
                CloseExtensionPanel();
                libraryPanel = null;
                var panel = SidePanel();
                var header = new DockPanel { Margin = new Thickness(9, 6, 8, 4) };
                var close = Design.Button("×", "Close extension panel", CloseExtensionPanel);
                DockPanel.SetDock(close, Dock.Right);
                header.Children.Add(close);
                header.Children.Add(Design.Text(entry.Name, "Ink", 14));
                DockPanel.SetDock(header, Dock.Top);
                panel.Children.Add(header);
                panel.Children.Add(view.Control);
                ShowAccessory(panel, Math.Min(420, Math.Max(280, ActualWidth * .38)));
                extensionPanel = view;
            }
            else
            {
                var size = entry.Size == null ? null : PopupSize.Bounded(entry.Size.Width, entry.Size.Height);
                var stub = new Border { Child = view.Control, Height = size?.Height ?? 240 };
                ShowCard(stub, anchor, size?.Width + 16 ?? 376);
                extensionPopup = view;
                view.OnSize = measured =>
                {
                    if (extensionPopup != view || stub.Parent is not Border card) return;
                    var width = Math.Min(ActualWidth - 24, measured.Width + 16);
                    var height = Math.Min(ActualHeight - 36, measured.Height);
                    if (width <= 0 || height <= 0) return;
                    card.Width = width;
                    stub.Height = height;
                    card.Margin = new Thickness(Math.Min(card.Margin.Left, Math.Max(5, ActualWidth - width - 8)),
                        Math.Min(card.Margin.Top, Math.Max(5, ActualHeight - height - 24)), 0, 0);
                    if (entry.Size != measured) { entry.Size = measured; app.Dirty(); }
                };
            }
            await view.Start(app.Runtime);
        }
        catch (Exception error) when (error is InvalidOperationException or ArgumentException or COMException or NotImplementedException)
        {
            if (closed) return;
            if (side && extensionPanel?.Id == id) CloseExtensionPanel();
            if (!side && extensionPopup?.Id == id) DismissOverlay();
            Status("Could not open this extension. " + error.Message);
        }
    }

    internal sealed class ExtensionView(BrowserWindow owner, string profile, string id, ExtensionEntry entry,
        Uri address, bool side) : IDisposable
    {
        private readonly DispatcherTimer measure = new(DispatcherPriority.Loaded) { Interval = TimeSpan.FromMilliseconds(250) };
        private bool disposed;
        private bool measuring;
        internal string Id => id;
        internal Uri Address => address;
        internal WebView2CompositionControl Control { get; } = new() { AllowExternalDrop = false };
        internal Action<PopupSize>? OnSize { get; set; }
        internal bool StillEnabled => !disposed && !owner.closed && owner.CurrentProfile == profile &&
            owner.Active?.Private != true && entry.Enabled && ReferenceEquals(owner.Library.ExtensionPages.GetValueOrDefault(id), entry);

        internal async Task Start(CoreWebView2Environment environment)
        {
            var options = environment.CreateCoreWebView2ControllerOptions();
            options.ProfileName = profile;
            await Control.EnsureCoreWebView2Async(environment, options);
            if (disposed || Control.CoreWebView2 is not { } core) return;
            await WebMIDIWindows.HideNative(core);
            if (disposed) return;
            core.Settings.AreHostObjectsAllowed = false;
            core.Settings.IsWebMessageEnabled = false;
            core.Settings.AreDevToolsEnabled = owner.Prefs.EnableDeveloperTools;
            core.Settings.IsStatusBarEnabled = false;
            core.Settings.AreBrowserAcceleratorKeysEnabled = false;
            core.NavigationStarting += (_, args) =>
            {
                if (Uri.TryCreate(args.Uri, UriKind.Absolute, out var url) && ExtensionEntry.Owns(id, url)) return;
                args.Cancel = true;
                if (args.IsUserInitiated) Follow(url);
            };
            core.NewWindowRequested += (_, args) =>
            {
                args.Handled = true;
                if (args.IsUserInitiated && Uri.TryCreate(args.Uri, UriKind.Absolute, out var url)) Follow(url);
            };
            core.WindowCloseRequested += (_, _) => owner.Dispatcher.BeginInvoke(Close);
            core.NavigationCompleted += (_, args) =>
            {
                if (disposed) return;
                if (!args.IsSuccess && args.WebErrorStatus != CoreWebView2WebErrorStatus.OperationCanceled)
                {
                    owner.Status("The extension page could not load. " + args.WebErrorStatus);
                    owner.Dispatcher.BeginInvoke(Close);
                }
            };
            if (!side)
            {
                measure.Tick += async (_, _) => await Measure();
                core.DOMContentLoaded += async (_, _) =>
                {
                    if (disposed) return;
                    measure.Start();
                    await Measure();
                };
            }
            core.Navigate(address.AbsoluteUri);
        }

        private async Task Measure()
        {
            if (measuring || !StillEnabled || Control.CoreWebView2 is not { } core) return;
            measuring = true;
            try
            {
                var answer = await core.ExecuteScriptAsync("(" + ExtensionPopup.Script + ")()");
                if (disposed || answer is not { Length: > 0 and < 128 }) return;
                if (JsonSerializer.Deserialize<double[]>(answer) is [var width, var height] &&
                    PopupSize.Bounded(width, height) is { } bounded) OnSize?.Invoke(bounded);
            }
            catch (Exception error) when (error is InvalidOperationException or COMException or JsonException) { }
            finally { measuring = false; }
        }

        private void Follow(Uri? link)
        {
            if (link is not { Scheme: "http" or "https", UserInfo.Length: 0 }) return;
            _ = owner.Dispatcher.BeginInvoke(() =>
            {
                if (!StillEnabled) return;
                if (!side) Close();
                owner.OpenTab(link.AbsoluteUri);
            });
        }

        private void Close()
        {
            if (owner.extensionPanel == this) owner.CloseExtensionPanel();
            if (owner.extensionPopup == this) owner.DismissOverlay();
        }

        public void Dispose()
        {
            if (disposed) return;
            disposed = true;
            measure.Stop();
            OnSize = null;
            Control.Dispose();
        }
    }
}
