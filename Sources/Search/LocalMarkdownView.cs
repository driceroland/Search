using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed class LocalMarkdownView : DockPanel, IDisposable
{
    private readonly BrowserWindow owner;
    private readonly App app;
    private readonly TextBox editor;
    private readonly WebView2CompositionControl preview = new() { AllowExternalDrop = false };
    private readonly ColumnDefinition sourceColumn = new() { Width = new GridLength(0) };
    private readonly ColumnDefinition previewColumn = new();
    private readonly GridSplitter splitter = new()
    {
        Width = 5, HorizontalAlignment = HorizontalAlignment.Stretch, Visibility = Visibility.Collapsed,
        ResizeDirection = GridResizeDirection.Columns, ResizeBehavior = GridResizeBehavior.PreviousAndNext
    };
    private readonly CheckBox fullWidth = new()
    {
        Content = "Full Width", VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(8, 0, 8, 0)
    };
    private readonly TextBlock notice;
    private readonly Button mode;
    private readonly Button save;
    private string fragment;
    private LocalText file;
    private Task? start;
    private string? rendered;
    private LocalMarkdownPreview? current;
    private CancellationTokenSource? render;
    private readonly SemaphoreSlim renderer = new(1, 1);
    private double restoreOffset;
    private bool renderedDark;
    private bool renderedWide;
    private bool disposed;

    internal LocalMarkdownView(BrowserWindow owner, App app, LocalText file, string fragment = "")
    {
        this.owner = owner;
        this.app = app;
        this.file = file;
        this.fragment = fragment;
        Design.Use(this, BackgroundProperty, "Ground");

        var header = new DockPanel { Margin = new Thickness(10, 4, 10, 4) };
        DockPanel.SetDock(header, Dock.Top);
        Children.Add(header);
        save = Design.Button("Save", "Save Markdown (Ctrl+S)", () => Save());
        var saveAs = Design.Button("Save As…", "Save Markdown As (Ctrl+Shift+S)", () => SaveAs());
        mode = Design.Button("Edit", "Edit Markdown", ToggleEditor);
        Design.Use(fullWidth, Control.ForegroundProperty, "Ink");
        fullWidth.Click += async (_, _) => await ShowPreview();
        DockPanel.SetDock(saveAs, Dock.Right);
        DockPanel.SetDock(save, Dock.Right);
        DockPanel.SetDock(fullWidth, Dock.Right);
        DockPanel.SetDock(mode, Dock.Left);
        save.IsEnabled = false;
        header.Children.Add(saveAs);
        header.Children.Add(save);
        header.Children.Add(fullWidth);
        header.Children.Add(mode);
        notice = Design.Text(Path.GetFileName(file.Path), "Muted");
        notice.Margin = new Thickness(10, 0, 4, 0);
        notice.TextTrimming = TextTrimming.CharacterEllipsis;
        notice.ToolTip = file.Path;
        header.Children.Add(notice);

        var stage = new Grid();
        stage.ColumnDefinitions.Add(sourceColumn);
        stage.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        stage.ColumnDefinitions.Add(previewColumn);
        Grid.SetColumn(splitter, 1);
        Grid.SetColumn(preview, 2);
        Design.Use(splitter, Control.BackgroundProperty, "Hover");
        stage.Children.Add(splitter);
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
        editor.TextChanged += (_, _) =>
        {
            SaveStateChanged();
            if (IsEditing && PreviewVisible) _ = ShowPreview(debounce: true);
        };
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
        SizeChanged += (_, args) =>
        {
            if (IsEditing && (args.NewSize.Width >= 720) != (args.PreviousSize.Width >= 720)) LayoutEditor();
        };
        Loaded += async (_, _) => await ShowPreview();
    }

    internal CoreWebView2? PreviewCore => disposed ? null : preview.CoreWebView2;
    internal WebView2CompositionControl FindView => preview;
    internal bool IsEditing => editor.Visibility == Visibility.Visible;
    private bool PreviewVisible => preview.Visibility == Visibility.Visible;
    internal bool HasChanges => LocalText.Normalize(editor.Text) != file.Text;

    internal void FocusEditor()
    {
        _ = Dispatcher.BeginInvoke(() =>
        {
            if (!disposed && IsEditing && owner.CurrentMarkdown == this && editor.IsVisible)
                editor.Focus();
        });
    }

    internal void ZoomBy(double factor)
    {
        if (PreviewCore is not null && PreviewVisible) SetPreviewZoom(preview.ZoomFactor * factor);
    }

    internal void ResetZoom()
    {
        if (PreviewCore is not null && PreviewVisible) SetPreviewZoom(1);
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

    internal bool SaveAs()
    {
        var dialog = new SaveFileDialog
        {
            Title = "Save Markdown As", FileName = Path.GetFileName(file.Path),
            InitialDirectory = Path.GetDirectoryName(file.Path), DefaultExt = ".md", AddExtension = true,
            Filter = "Markdown files (*.md, *.markdown)|*.md;*.markdown", OverwritePrompt = true
        };
        return dialog.ShowDialog(owner) == true && SaveTo(dialog.FileName);
    }

    internal bool Save() => SaveTo(file.Path);

    internal bool SaveTo(string destination)
    {
        try
        {
            var oldPath = file.Path;
            file.SaveAs(destination, editor.Text);
            if (file.Path != oldPath)
            {
                owner.SavedMarkdownAs(this, file.Path);
                notice.ToolTip = file.Path;
                rendered = null;
                if (PreviewVisible) _ = ShowPreview();
            }
            SaveStateChanged();
            owner.Status("Markdown saved.");
            return true;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException or ArgumentException)
        {
            notice.Text = error.Message;
            return false;
        }
    }

    internal void UpdateAppearance()
    {
        rendered = null;
        if (PreviewVisible && IsLoaded) _ = ShowPreview();
    }

    private void ToggleEditor()
    {
        editor.Visibility = IsEditing ? Visibility.Collapsed : Visibility.Visible;
        mode.Content = IsEditing ? "Preview" : "Edit";
        AutomationProperties.SetName(mode, IsEditing ? "Preview Markdown" : "Edit Markdown");
        mode.ToolTip = AutomationProperties.GetName(mode);
        fullWidth.Visibility = IsEditing ? Visibility.Collapsed : Visibility.Visible;
        LayoutEditor();
        if (IsEditing) editor.Focus();
    }

    private void LayoutEditor()
    {
        var split = IsEditing && ActualWidth >= 720;
        sourceColumn.MinWidth = previewColumn.MinWidth = split ? 220 : 0;
        sourceColumn.Width = IsEditing ? new GridLength(1, GridUnitType.Star) : new GridLength(0);
        previewColumn.Width = split || !IsEditing ? new GridLength(1, GridUnitType.Star) : new GridLength(0);
        splitter.Visibility = split ? Visibility.Visible : Visibility.Collapsed;
        preview.Visibility = split || !IsEditing ? Visibility.Visible : Visibility.Collapsed;
        if (PreviewVisible) _ = ShowPreview();
        else render?.Cancel();
    }

    private void SaveStateChanged()
    {
        save.IsEnabled = HasChanges;
        notice.Text = Path.GetFileName(file.Path) + (save.IsEnabled ? " · Unsaved changes" : "");
    }

    internal async Task ShowPreview(bool debounce = false)
    {
        if (disposed || !PreviewVisible) return;
        render?.Cancel();
        using var request = new CancellationTokenSource();
        render = request;
        var token = request.Token;
        try
        {
            if (debounce) await Task.Delay(140, token);
            await (start ??= InitializePreview());
            token.ThrowIfCancellationRequested();
            if (PreviewCore is not { } core) return;
            var text = editor.Text;
            var dark = Design.IsDark(app.Prefs.Look);
            var wide = fullWidth.IsChecked == true;
            if (text == rendered && dark == renderedDark && wide == renderedWide) return;
            var fileAddress = new Uri(file.Path);
            await renderer.WaitAsync(token);
            LocalMarkdownPreview document;
            try
            {
                document = await Task.Run(() => LocalMarkdownPreview.Render(text, fileAddress, dark, wide, token), token);
            }
            finally { renderer.Release(); }
            token.ThrowIfCancellationRequested();
            if (current != null && restoreOffset == 0)
            {
                var offset = await core.ExecuteScriptAsync("window.scrollY");
                token.ThrowIfCancellationRequested();
                if (double.TryParse(offset, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture,
                    out var position) && double.IsFinite(position) && position > 0) restoreOffset = position;
            }
            current = document;
            core.Navigate(current.Address.AbsoluteUri + fragment);
            fragment = "";
            rendered = text;
            renderedDark = dark;
            renderedWide = wide;
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidDataException or InvalidOperationException or ArgumentException or COMException)
        {
            if (!disposed && !token.IsCancellationRequested) notice.Text = "Couldn't show Markdown preview. " + error.Message;
        }
        finally
        {
            if (render == request) render = null;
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
            if (Uri.TryCreate(args.Request.Uri, UriKind.Absolute, out var url) && current?.Find(url) is { } resource)
                args.Response = app.Runtime.CreateWebResourceResponse(new MemoryStream(resource.Bytes, writable: false),
                    200, "OK", $"Content-Type: {resource.Mime}\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff");
            else if (url?.Scheme is "http" or "https" or "file")
                args.Response = app.Runtime.CreateWebResourceResponse(null, 403, "Blocked in Markdown preview", "");
        };
        core.NavigationStarting += (_, args) =>
        {
            if (Uri.TryCreate(args.Uri, UriKind.Absolute, out var url) && current?.IsDocument(url) == true) return;
            args.Cancel = true;
            if (args.IsUserInitiated) FollowLink(args.Uri);
        };
        core.NavigationCompleted += async (_, args) =>
        {
            if (disposed || !args.IsSuccess || restoreOffset <= 0 || current?.Address.AbsoluteUri != core.Source) return;
            var position = restoreOffset;
            restoreOffset = 0;
            try { await core.ExecuteScriptAsync($"window.scrollTo(0, {JsonSerializer.Serialize(position)})"); }
            catch (Exception error) when (error is InvalidOperationException or COMException) { }
        };
        core.NewWindowRequested += (_, args) =>
        {
            args.Handled = true;
            if (args.IsUserInitiated) FollowLink(args.Uri);
        };
    }

    private void FollowLink(string href)
    {
        if (!Uri.TryCreate(href, UriKind.Absolute, out var target)) return;
        if (target.IsFile) return;
        target = current?.Link(target) ?? target;
        var isPrivate = owner.Active?.Private == true;
        if (target.Scheme == "mailto") _ = Dispatcher.BeginInvoke(() => owner.FollowEmailLink(target, isPrivate));
        else if (MarkdownDocument.IsLink(target))
            _ = Dispatcher.BeginInvoke(() => owner.OpenTab(target.AbsoluteUri, isPrivate: isPrivate));
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        render?.Cancel();
        current = null;
        preview.Dispose();
    }
}
