using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

namespace Search.Windows;

internal sealed class LocalMarkdownView : DockPanel, IDisposable
{
    private readonly BrowserWindow owner;
    private readonly App app;
    private readonly TextBox editor;
    private readonly WebView2CompositionControl preview = new() { AllowExternalDrop = false };
    private readonly Uri address;
    private readonly Uri previewAddress = new($"https://{Guid.NewGuid():N}.search-markdown.invalid/preview");
    private readonly TextBlock notice;
    private readonly Button mode;
    private readonly Button save;
    private LocalText file;
    private Task? start;
    private string? rendered;
    private byte[] renderedHtml = [];
    private bool renderedDark;
    private bool disposed;
    private long revision;

    internal LocalMarkdownView(BrowserWindow owner, App app, LocalText file)
    {
        this.owner = owner;
        this.app = app;
        this.file = file;
        address = new Uri(file.Path);
        Design.Use(this, BackgroundProperty, "Ground");

        var header = new DockPanel { Margin = new Thickness(10, 4, 10, 4) };
        DockPanel.SetDock(header, Dock.Top);
        Children.Add(header);
        save = Design.Button("Save", "Save Markdown (Ctrl+S)", () => Save());
        mode = Design.Button("Edit", "Edit Markdown", ToggleEditor);
        DockPanel.SetDock(save, Dock.Right);
        DockPanel.SetDock(mode, Dock.Right);
        save.Visibility = Visibility.Collapsed;
        header.Children.Add(save);
        header.Children.Add(mode);
        notice = Design.Text(Path.GetFileName(file.Path), "Muted");
        notice.ToolTip = file.Path;
        header.Children.Add(notice);

        var stage = new Grid();
        editor = Design.Entry("Markdown source", file.Text);
        editor.AcceptsReturn = true;
        editor.AcceptsTab = true;
        editor.TextWrapping = TextWrapping.Wrap;
        editor.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        editor.VerticalContentAlignment = VerticalAlignment.Top;
        editor.Padding = new Thickness(13);
        editor.BorderThickness = new Thickness(0);
        editor.FontFamily = new FontFamily("Consolas");
        editor.Visibility = Visibility.Collapsed;
        editor.TextChanged += (_, _) => SaveStateChanged();
        preview.PreviewMouseWheel += (_, args) =>
        {
            if (PreviewCore is null || BrowserWindow.WheelFactor(args.Delta, Keyboard.Modifiers,
                args.StylusDevice is not null, app.Prefs.WheelZoom) is not { } factor) return;
            ZoomBy(factor);
            args.Handled = true;
        };
        stage.Children.Add(preview);
        stage.Children.Add(editor);
        Children.Add(stage);
        Loaded += async (_, _) => await ShowPreview();
    }

    internal CoreWebView2? PreviewCore => disposed ? null : preview.CoreWebView2;
    internal bool IsEditing => editor.Visibility == Visibility.Visible;
    internal bool HasChanges => LocalText.Normalize(editor.Text) != file.Text;

    internal void ZoomBy(double factor)
    {
        if (PreviewCore is not null && !IsEditing) SetPreviewZoom(preview.ZoomFactor * factor);
    }

    internal void ResetZoom()
    {
        if (PreviewCore is not null && !IsEditing) SetPreviewZoom(1);
    }

    private void SetPreviewZoom(double zoom)
    {
        preview.ZoomFactor = Math.Clamp(zoom, .25, 5);
        owner.Status($"Zoom {preview.ZoomFactor:P0}");
    }

    internal bool ConfirmClose()
    {
        if (!HasChanges) return true;
        var answer = MessageBox.Show(owner, $"Save changes to {Path.GetFileName(file.Path)}?", "Search",
            MessageBoxButton.YesNoCancel, MessageBoxImage.Question, MessageBoxResult.Yes);
        return answer == MessageBoxResult.No || answer == MessageBoxResult.Yes && Save();
    }

    internal bool Save()
    {
        try
        {
            file.Save(editor.Text);
            SaveStateChanged();
            owner.Status("Markdown saved.");
            return true;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            notice.Text = error.Message;
            return false;
        }
    }

    internal async Task Reload()
    {
        if (!ConfirmClose()) return;
        try
        {
            file = LocalText.Read(file.Path);
            editor.Text = file.Text;
            SaveStateChanged();
            rendered = null;
            if (!IsEditing) await ShowPreview();
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            notice.Text = error.Message;
        }
    }

    internal void UpdateAppearance()
    {
        rendered = null;
        if (!IsEditing && IsLoaded) _ = ShowPreview();
    }

    private async void ToggleEditor()
    {
        if (IsEditing)
        {
            editor.Visibility = Visibility.Collapsed;
            save.Visibility = Visibility.Collapsed;
            preview.Visibility = Visibility.Visible;
            mode.Content = "Edit";
            await ShowPreview();
        }
        else
        {
            preview.Visibility = Visibility.Hidden;
            editor.Visibility = Visibility.Visible;
            save.Visibility = Visibility.Visible;
            mode.Content = "Preview";
            editor.Focus();
        }
    }

    private void SaveStateChanged()
    {
        save.IsEnabled = HasChanges;
        notice.Text = Path.GetFileName(file.Path) + (HasChanges ? " · Unsaved changes" : "");
    }

    internal async Task ShowPreview()
    {
        if (disposed || IsEditing) return;
        try
        {
            await (start ??= InitializePreview());
            if (PreviewCore is not { } core || IsEditing) return;
            var text = editor.Text;
            var dark = Design.IsDark(app.Prefs.Look);
            if (text == rendered && dark == renderedDark) return;
            var reference = ++revision;
            var html = await Task.Run(() => Encoding.UTF8.GetBytes(MarkdownDocument.Render(text, address, dark)));
            if (disposed || IsEditing || revision != reference) return;
            renderedHtml = html;
            core.Navigate(previewAddress.AbsoluteUri);
            rendered = text;
            renderedDark = dark;
            SaveStateChanged();
        }
        catch (Exception error) when (error is IOException or InvalidDataException or InvalidOperationException or ArgumentException or COMException)
        {
            if (!disposed) notice.Text = "Couldn't show Markdown preview. " + error.Message;
        }
    }

    private async Task InitializePreview()
    {
        var options = app.Runtime.CreateCoreWebView2ControllerOptions();
        options.ProfileName = "MarkdownPreview";
        options.IsInPrivateModeEnabled = true;
        await preview.EnsureCoreWebView2Async(app.Runtime, options);
        if (PreviewCore is not { } core) return;
        core.Settings.IsScriptEnabled = false;
        core.Settings.AreHostObjectsAllowed = false;
        core.Settings.IsWebMessageEnabled = false;
        core.Settings.AreDevToolsEnabled = false;
        core.Settings.AreBrowserAcceleratorKeysEnabled = false;
        core.Settings.IsZoomControlEnabled = false;
        core.Settings.AreDefaultContextMenusEnabled = false;
        core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
            CoreWebView2WebResourceRequestSourceKinds.Document);
        core.WebResourceRequested += (_, args) =>
        {
            if (Uri.TryCreate(args.Request.Uri, UriKind.Absolute, out var url) && IsPreviewAddress(url))
                args.Response = app.Runtime.CreateWebResourceResponse(new MemoryStream(renderedHtml, writable: false),
                    200, "OK", "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store");
            else if (url?.Scheme is "http" or "https" or "file")
                args.Response = app.Runtime.CreateWebResourceResponse(null, 403, "Blocked in Markdown preview", "");
        };
        core.NavigationStarting += (_, args) =>
        {
            if (Uri.TryCreate(args.Uri, UriKind.Absolute, out var url) && IsPreviewAddress(url)) return;
            args.Cancel = true;
            if (args.IsUserInitiated) FollowLink(args.Uri);
        };
        core.NewWindowRequested += (_, args) =>
        {
            args.Handled = true;
            if (args.IsUserInitiated) FollowLink(args.Uri);
        };
    }

    private void FollowLink(string href)
    {
        if (Uri.TryCreate(href, UriKind.Absolute, out var target) && MarkdownDocument.IsLink(target))
            _ = Dispatcher.BeginInvoke(() => owner.OpenTab(target.AbsoluteUri, isPrivate: owner.Active?.Private == true));
    }

    private bool IsPreviewAddress(Uri url) => url.GetLeftPart(UriPartial.Path) == previewAddress.AbsoluteUri &&
        url.Query.Length == 0;

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        preview.Dispose();
    }
}
