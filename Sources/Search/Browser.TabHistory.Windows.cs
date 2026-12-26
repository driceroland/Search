using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    internal sealed record HistoryEntry(int Id, Uri Url, string Title);

    internal bool HasHistory(bool back) => Core is { IsSuspended: false } core &&
        Tab.Url != Address.Blank && !Address.IsInternal(Tab.Url) && (back ? core.CanGoBack : core.CanGoForward);

    internal static async Task<HistoryEntry[]> ReadHistory(CoreWebView2 core, bool back)
    {
        try
        {
            using var history = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.getNavigationHistory", "{}"));
            var root = history.RootElement;
            if (!root.TryGetProperty("currentIndex", out var current) || !current.TryGetInt32(out var index) ||
                !root.TryGetProperty("entries", out var entries) || entries.ValueKind != JsonValueKind.Array ||
                index < 0 || index >= entries.GetArrayLength()) return [];

            var side = back ? entries.EnumerateArray().Take(index).Reverse() : entries.EnumerateArray().Skip(index + 1);
            var result = new List<HistoryEntry>();
            foreach (var entry in side)
            {
                if (!entry.TryGetProperty("id", out var id) || !id.TryGetInt32(out var entryId) ||
                    !entry.TryGetProperty("url", out var address) ||
                    !Uri.TryCreate(address.GetString(), UriKind.Absolute, out var url)) continue;
                url = Address.WithoutCredentials(url);
                var title = entry.TryGetProperty("title", out var label) ? label.GetString()?.Trim() : null;
                result.Add(new(entryId, url, string.IsNullOrEmpty(title)
                    ? (url.Host.Length == 0 ? url.AbsoluteUri : url.IdnHost)
                    : title));
            }
            return result.ToArray();
        }
        catch (Exception error) when (HistoryUnavailable(error)) { return []; }
    }

    internal static async Task GoToHistoryEntry(CoreWebView2 core, int entryId)
    {
        try
        {
            await core.CallDevToolsProtocolMethodAsync("Page.navigateToHistoryEntry", JsonSerializer.Serialize(new { entryId }));
        }
        catch (Exception error) when (HistoryUnavailable(error)) { }
    }

    private static bool HistoryUnavailable(Exception error) =>
        error is InvalidOperationException or ArgumentException or COMException or JsonException or OperationCanceledException;
}

internal sealed partial class BrowserWindow
{
    private readonly List<(Button Button, bool Back)> historyButtons = [];
    private ContextMenu? tabHistoryMenu;
    private int tabHistoryRequest;

    private TabPage? HistoryPage(Tab? pane = null)
    {
        if (closed) return null;
        if (pane == null) return peek ?? ActivePage;
        if (!browser.Space.Panes.Contains(pane.Id)) return null;
        if (peekFrom == pane.Id) return peek;
        if (Prefs.KeepPeeksOpen && PeeksFor(pane).LastOrDefault() is { } preview) return preview;
        return web.GetValueOrDefault(pane.Id);
    }

    private IEnumerable<(string Name, Action? Run)> HistoryMenuCommands()
    {
        var page = HistoryPage();
        if (page?.HasHistory(back: true) == true)
            yield return ("Show Back History", () => ExecuteCommand(AddressCommands.BackHistory));
        if (page?.HasHistory(back: false) == true)
            yield return ("Show Forward History", () => ExecuteCommand(AddressCommands.ForwardHistory));
    }

    private void HookHistoryButton(Button button, bool back, Tab? pane = null)
    {
        var hold = new DispatcherTimer(DispatcherPriority.Input) { Interval = TimeSpan.FromMilliseconds(500) };
        var origin = new Point();
        var held = false;
        if (pane == null) button.Loaded += (_, _) => historyButtons.Add((button, back));
        button.Unloaded += (_, _) =>
        {
            hold.Stop();
            if (pane == null) historyButtons.Remove((button, back));
        };
        button.PreviewMouseLeftButtonDown += (_, args) =>
        {
            held = false;
            origin = args.GetPosition(button);
            if (HistoryPage(pane)?.HasHistory(back) == true) hold.Start();
        };
        button.PreviewMouseMove += (_, args) =>
        {
            var delta = args.GetPosition(button) - origin;
            if (Math.Abs(delta.X) >= SystemParameters.MinimumHorizontalDragDistance ||
                Math.Abs(delta.Y) >= SystemParameters.MinimumVerticalDragDistance) hold.Stop();
        };
        button.PreviewMouseLeftButtonUp += (_, args) =>
        {
            hold.Stop();
            if (held) args.Handled = true;
        };
        button.MouseLeave += (_, _) => hold.Stop();
        button.LostMouseCapture += (_, _) => hold.Stop();
        hold.Tick += (_, _) =>
        {
            hold.Stop();
            if (!button.IsEnabled || !button.IsMouseOver || Mouse.LeftButton != MouseButtonState.Pressed ||
                HistoryPage(pane)?.HasHistory(back) != true) return;
            held = true;
            if (button.IsMouseCaptured) button.ReleaseMouseCapture();
            _ = ShowTabHistory(back, pane, button);
        };
        button.ContextMenuOpening += (_, args) =>
        {
            if (HistoryPage(pane)?.HasHistory(back) != true) return;
            args.Handled = true;
            _ = ShowTabHistory(back, pane, button);
        };
        button.PreviewMouseRightButtonUp += (_, args) =>
        {
            if (HistoryPage(pane)?.HasHistory(back) != true) return;
            args.Handled = true;
            _ = ShowTabHistory(back, pane, button);
        };
    }

    internal async Task<ContextMenu?> ShowTabHistory(bool back, Tab? pane = null, Button? button = null)
    {
        if (HistoryPage(pane) is not { Core: { } core } page || !page.HasHistory(back)) return null;
        var request = ++tabHistoryRequest;
        if (tabHistoryMenu != null) tabHistoryMenu.IsOpen = false;
        var active = Active;
        var entries = await TabPage.ReadHistory(core, back);
        bool IsCurrent() => Active == active && HistoryPage(pane) == page && page.Core == core;
        if (request != tabHistoryRequest || !IsCurrent() || entries.Length == 0) return null;

        var source = page.IsPeek ? pane ?? browser.Space.Tabs.Find(tab => tab.Id == peekFrom) : page.Tab;
        var anchor = HistoryAnchor(pane ?? Active, back, button);
        if (anchor == null && !page.View.IsVisible) return null;
        var menu = new ContextMenu();
        foreach (var entry in entries)
        {
            var label = Design.Text(entry.Title);
            label.MaxWidth = 380;
            label.TextTrimming = TextTrimming.CharacterEllipsis;
            var icon = !page.Tab.Private && Prefs.SiteIcons && Address.IsBookmark(entry.Url.AbsoluteUri)
                ? app.TileIcons.Cached(page.Profile, entry.Url) : null;
            var item = new MenuItem
            {
                Header = label, ToolTip = entry.Url.AbsoluteUri,
                Icon = icon is null ? Symbols.Draw("globe", size: 15) : new Image { Source = icon, Width = 16, Height = 16 }
            };
            AutomationProperties.SetName(item, entry.Title);
            item.Click += async (_, _) =>
            {
                var modifiers = Keyboard.Modifiers;
                if (request != tabHistoryRequest || !IsCurrent()) return;
                // A page can replace the forward branch while the menu is open.
                var latest = await TabPage.ReadHistory(core, back);
                if (request != tabHistoryRequest || !IsCurrent() ||
                    !latest.Any(candidate => candidate.Id == entry.Id && candidate.Url.AbsoluteUri == entry.Url.AbsoluteUri)) return;
                if (modifiers.HasFlag(ModifierKeys.Control) && Address.IsWebContent(entry.Url) &&
                    entry.Url.AbsoluteUri != Address.Blank && source != null && source.Private == page.Tab.Private)
                {
                    OpenPageLink(source, entry.Url, modifiers.HasFlag(ModifierKeys.Shift), controlClick: false);
                    return;
                }
                if (pane != null) FocusPane(pane);
                if (HistoryPage(pane) == page && page.Core == core)
                    await TabPage.GoToHistoryEntry(core, entry.Id);
            };
            menu.Items.Add(item);
        }
        tabHistoryMenu = menu;
        menu.Closed += (_, _) => { if (tabHistoryMenu == menu) tabHistoryMenu = null; };
        if (anchor == null) menu.PlacementRectangle = new Rect(8, 8, 0, 0);
        Design.ShowMenu(anchor ?? page.View, menu);
        return menu;
    }

    private Button? HistoryAnchor(Tab? tab, bool back, Button? requested)
    {
        bool OnScreen(Button? button) => button is { IsVisible: true, ActualWidth: > 0, ActualHeight: > 0 } &&
            root.IsAncestorOf(button) && new Rect(root.RenderSize).Contains(
                button.TransformToAncestor(root).TransformBounds(new Rect(button.RenderSize)));
        if (OnScreen(requested)) return requested;
        if (tab != null && paneToolbars.GetValueOrDefault(tab.Id) is { } strip)
        {
            var button = back ? strip.Back : strip.Forward;
            if (OnScreen(button)) return button;
        }
        if (tab != Active) return null;
        return historyButtons.FirstOrDefault(item => item.Back == back && OnScreen(item.Button)).Button;
    }
}
