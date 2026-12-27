using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Text.Json;

namespace Search.Windows;

internal sealed partial class TabPage
{
    internal ulong MarkdownNavigationId => currentNavigationId;
}

internal sealed partial class BrowserWindow
{
    // WebView2 keeps its own live history. When a native document replaces the page, keep
    // just the URLs beyond that boundary, never the old renderer or a handle to the file.
    private sealed class MarkdownState
    {
        internal readonly Stack<Uri> Back = [];
        internal readonly Stack<Uri> Forward = [];
        internal Uri? Document;
        internal string? Error;
        internal int Generation;
        internal Stack<Uri> Steps(bool back) => back ? Back : Forward;
    }

    private readonly ConditionalWeakTable<Tab, MarkdownState> markdownStates = new();

    private MarkdownState MarkdownFor(Tab tab) => markdownStates.GetValue(tab, static _ => new MarkdownState());

    private bool AcceptsMarkdown(Uri address) =>
        Prefs.PreviewMarkdown && address.IsFile && MarkdownDocument.IsMarkdown(address);

    internal bool OpenDownloadedMarkdown(string path)
    {
        if (!File.Exists(path) || !Uri.TryCreate(path, UriKind.Absolute, out var address) || !AcceptsMarkdown(address))
            return false;
        CloseDownloadsPopup();
        OpenTab(address.AbsoluteUri);
        return true;
    }

    private bool MarkdownOpening => Active is { } tab && !documents.ContainsKey(tab.Id) &&
        markdownStates.TryGetValue(tab, out var state) && state.Document != null && state.Error == null;

    private void StopLoading()
    {
        if (peek != null) { peek.Core?.Stop(); return; }
        if (Active is { } tab && MarkdownOpening)
        {
            var state = MarkdownFor(tab);
            state.Generation++;
            state.Error = "Opening the document was cancelled.";
            Draw();
        }
        else ActivePage?.Core?.Stop();
    }

    private bool StillHere(Tab tab, MarkdownState state, int generation) =>
        !closed && generation == state.Generation && markdownStates.TryGetValue(tab, out var current) && current == state &&
        browser.Session.Spaces.Any(space => space.Tabs.Contains(tab));

    private bool ReviewMarkdownTransition(Tab tab, MarkdownState state)
    {
        var generation = state.Generation;
        return CanCloseDocument(tab) && StillHere(tab, state, generation);
    }

    private FrameworkElement? MarkdownSurface(Tab tab)
    {
        if (documents.TryGetValue(tab.Id, out var current)) return current;
        if (web.ContainsKey(tab.Id) || !Uri.TryCreate(tab.Url, UriKind.Absolute, out var address) || !address.IsFile)
            return null;
        var state = MarkdownFor(tab);
        if (state.Document != address)
        {
            if (!AcceptsMarkdown(address)) return null;
            state.Document = address;
            state.Error = null;
            _ = ReadMarkdown(tab, address, state, ++state.Generation);
        }
        var notice = Design.Text(state.Error ?? "Opening Markdown…", "Muted");
        notice.Margin = new Thickness(30);
        notice.TextWrapping = TextWrapping.Wrap;
        notice.HorizontalAlignment = HorizontalAlignment.Center;
        notice.VerticalAlignment = VerticalAlignment.Center;
        return notice;
    }

    private async Task ReadMarkdown(Tab tab, Uri address, MarkdownState state, int generation)
    {
        try
        {
            await Task.Yield(); // Finish the initial pane layout before committing even a cached read.
            if (!StillHere(tab, state, generation)) return;
            if (Active == tab) DrawChrome();
            var file = await Task.Run(() => LocalText.Read(address.LocalPath));
            if (!StillHere(tab, state, generation) || state.Document != address) return;
            var view = new LocalMarkdownView(this, app, tab, file, address.Fragment);
            view.PreviewMouseDown += (_, _) => FocusPane(tab);
            view.GotKeyboardFocus += (_, _) => FocusPane(tab);
            documents.Add(tab.Id, view);
            tab.Title = Path.GetFileName(file.Path);
            tab.Waiting = tab.PutDown = false;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException or
            ArgumentException or NotSupportedException)
        {
            if (!StillHere(tab, state, generation)) return;
            // Keep a failed open separate from the editor, so Save can never overwrite an unreadable file.
            state.Error = $"Couldn't open {Path.GetFileName(address.LocalPath)}. {error.Message}";
        }
        if (browser.Space.Panes.Contains(tab.Id)) Draw();
        app.Dirty();
    }

    private void LeaveMarkdown(Tab tab, MarkdownState state)
    {
        state.Generation++;
        state.Document = null;
        state.Error = null;
        if (documents.Remove(tab.Id, out var document)) document.Dispose();
    }

    private void ReplaceSurface(Tab tab, MarkdownState state, Uri target)
    {
        ReleaseFind();
        LeaveMarkdown(tab, state);
        if (web.Remove(tab.Id, out var previous)) previous.Dispose();
        tab.Url = Address.WithoutCredentials(target).AbsoluteUri;
        tab.Draft = "";
        tab.Title = tab.Url == Address.History ? "History" : MarkdownFileName(tab.Url);
        tab.ScrollX = tab.ScrollY = 0;
        if (Active == tab) DismissOverlay();
        Draw();
        app.Dirty();
    }

    // Called after the web view's file-navigation guard, so remote content cannot open a local document.
    internal bool InterceptMarkdown(TabPage page, Uri address)
    {
        if (page.IsPeek || !AcceptsMarkdown(address) || web.GetValueOrDefault(page.Tab.Id) != page) return false;
        var state = MarkdownFor(page.Tab);
        var generation = ++state.Generation;
        // Leave the WebView2 event callback before querying its history or destroying the controller.
        _ = Dispatcher.BeginInvoke(() =>
        {
            if (StillHere(page.Tab, state, generation) && !page.IsDisposed) _ = OpenFromWeb(page, address);
        });
        return true;
    }

    internal void StartedNewPage(Tab tab)
    {
        if (!markdownStates.TryGetValue(tab, out var state)) return;
        state.Generation++;
        state.Forward.Clear();
    }

    private async Task OpenFromWeb(TabPage page, Uri target)
    {
        var tab = page.Tab;
        var state = MarkdownFor(tab);
        var generation = ++state.Generation;
        var navigation = page.MarkdownNavigationId;
        var history = await Snapshot(page);
        if (!StillHere(tab, state, generation) || page.IsDisposed || page.MarkdownNavigationId != navigation) return;
        foreach (var address in history.Back) state.Back.Push(address);
        if (history.Current == target)
        {
            // Reloading a raw .md file after turning the preview on keeps both directions.
            foreach (var address in history.Forward) state.Forward.Push(address);
        }
        else
        {
            state.Forward.Clear();
            if (history.Current != null) state.Back.Push(history.Current);
        }
        ReplaceSurface(tab, state, target);
    }

    private bool NavigateMarkdown(Tab tab, Uri target)
    {
        if (web.TryGetValue(tab.Id, out var page) && AcceptsMarkdown(target))
        {
            DismissOverlay();
            _ = OpenFromWeb(page, target);
            return true;
        }
        if (!markdownStates.TryGetValue(tab, out var state)) return false;
        if (state.Document is { } previous)
        {
            if (previous == target)
            {
                DismissOverlay();
                return ReloadMarkdown();
            }
            if (!ReviewMarkdownTransition(tab, state)) return true;
            state.Back.Push(state.Document ?? previous);
            LeaveMarkdown(tab, state);
        }
        StartedNewPage(tab);
        return false;
    }

    private bool ReloadMarkdown()
    {
        if (Active is not { } tab || !Uri.TryCreate(tab.Url, UriKind.Absolute, out var address)) return false;
        if (markdownStates.TryGetValue(tab, out var state) && state.Document != null)
        {
            if (ReviewMarkdownTransition(tab, state) && state.Document is { } document)
                ReplaceSurface(tab, state, document);
            return true;
        }
        if (!AcceptsMarkdown(address) || ActivePage is not { } page) return false;
        _ = OpenFromWeb(page, address);
        return true;
    }

    internal bool CanStep(bool back) =>
        (back ? (peek ?? ActivePage)?.Core?.CanGoBack : (peek ?? ActivePage)?.Core?.CanGoForward) == true ||
        peek == null && Active is { } tab && markdownStates.TryGetValue(tab, out var state) && state.Steps(back).Count > 0;

    internal async Task StepPage(bool back, TabPage? page)
    {
        var native = back ? page?.Core?.CanGoBack : page?.Core?.CanGoForward;
        if (native == true)
        {
            if (back) page!.Back(); else page!.Forward();
            return;
        }
        if (page?.IsPeek == true || (page?.Tab ?? Active) is not { } tab ||
            !markdownStates.TryGetValue(tab, out var state) || !state.Steps(back).TryPeek(out var destination) ||
            !ReviewMarkdownTransition(tab, state)) return;

        var generation = ++state.Generation;
        var away = state.Steps(!back);
        if (page != null)
        {
            var navigation = page.MarkdownNavigationId;
            var history = await Snapshot(page);
            if (!StillHere(tab, state, generation) || page.IsDisposed || page.MarkdownNavigationId != navigation) return;
            foreach (var address in back ? history.Forward : history.Back) away.Push(address);
            if (history.Current != null) away.Push(history.Current);
        }
        else if (state.Document is { } document) away.Push(document);
        else if (tab.Url == Address.History) away.Push(new Uri(Address.History));
        state.Steps(back).Pop();
        ReplaceSurface(tab, state, destination);
    }

    private sealed record WebHistory(IEnumerable<Uri> Back, Uri? Current, IEnumerable<Uri> Forward);

    private static async Task<WebHistory> Snapshot(TabPage page)
    {
        static Uri? Entry(string? url) => Uri.TryCreate(url, UriKind.Absolute, out var address) &&
            address.Scheme is "http" or "https" or "file" ? Address.WithoutCredentials(address) : null;

        var current = Entry(page.Source?.AbsoluteUri ?? page.Tab.Url);
        if (page.Core is { } core && (core.CanGoBack || core.CanGoForward))
        {
            try
            {
                using var result = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.getNavigationHistory", "{}"));
                var root = result.RootElement;
                if (root.TryGetProperty("currentIndex", out var selected) && selected.TryGetInt32(out var index) &&
                    root.TryGetProperty("entries", out var items) && items.ValueKind == JsonValueKind.Array &&
                    index >= 0 && index < items.GetArrayLength())
                {
                    var entries = items.EnumerateArray().Select(item => item.TryGetProperty("url", out var url)
                        ? Entry(url.GetString()) : null).ToArray();
                    return new(entries.Take(index).OfType<Uri>(), entries[index] ?? current,
                        entries.Skip(index + 1).Reverse().OfType<Uri>());
                }
            }
            catch (Exception error) when (error is InvalidOperationException or COMException or JsonException or OperationCanceledException)
            {
                // A renderer exit may leave just the tab's current URL available.
            }
        }
        return new([], current, []);
    }

    private void EnableMarkdownDrop()
    {
        stage.PreviewDragOver += (_, args) =>
        {
            if ((args.AllowedEffects & DragDropEffects.Copy) == 0 || DroppedNotes(args.Data).Length == 0) return;
            args.Effects = DragDropEffects.Copy;
            args.Handled = true;
        };
        stage.PreviewDrop += (_, args) =>
        {
            if ((args.AllowedEffects & DragDropEffects.Copy) == 0 || !DropMarkdown(args.Data)) return;
            args.Effects = DragDropEffects.Copy;
            args.Handled = true;
        };
    }

    private static string[] DroppedNotes(IDataObject data)
    {
        if (!data.GetDataPresent(DataFormats.FileDrop) || data.GetData(DataFormats.FileDrop) is not string[] paths ||
            paths.Length == 0 || paths.Any(path => !Path.IsPathFullyQualified(path) ||
                !Uri.TryCreate(path, UriKind.Absolute, out var uri) || !uri.IsFile || !MarkdownDocument.IsMarkdown(uri)))
            return [];
        return paths;
    }

    internal bool DropMarkdown(IDataObject data)
    {
        var paths = DroppedNotes(data);
        if (paths.Length == 0 || paths.Any(path => !File.Exists(path))) return false;
        var isPrivate = Active?.Private == true;
        foreach (var path in paths) OpenTab(new Uri(path).AbsoluteUri, isPrivate);
        return true;
    }
}
