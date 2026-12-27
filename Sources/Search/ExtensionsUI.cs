using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class App
{
    internal void ExtensionsChanged(Library library)
    {
        foreach (var window in windows.Where(window => !window.IsClosed && window.Library == library).ToArray())
            window.RefreshExtensionViews();
        Dirty();
    }

    internal void RegisterExtension(Library library, CoreWebView2BrowserExtension extension, string folder)
    {
        var path = Path.Combine(folder, "manifest.json");
        var entry = new ExtensionEntry(Address.Clean(extension.Name), null, null, null);
        try
        {
            if (new FileInfo(path) is { Length: > 0 and <= 1048576 } file &&
                !file.Attributes.HasFlag(FileAttributes.ReparsePoint))
                entry = ExtensionEntry.Read(extension.Name, File.ReadAllText(path));
        }
        catch (Exception error) when (error is JsonException or IOException or UnauthorizedAccessException) { }
        var previous = library.ExtensionPages.GetValueOrDefault(extension.Id);
        entry.Pinned = previous?.Pinned ?? false;
        entry.Size = previous?.Size;
        entry.Enabled = extension.IsEnabled;
        library.ExtensionPages[extension.Id] = entry;
        ExtensionsChanged(library);
    }
}

internal sealed partial class BrowserWindow
{
    private bool ExtensionButtonsVisible => !PrivateWindow && !Transient && Active?.Private != true;
    private bool AddressInColumn => !top && !icons && Prefs.AlwaysShowAddress && !Prefs.AddressAbovePage;
    private bool PinnedAtAddress => AddressInColumn && Prefs.ExtensionsAtAddress && ExtensionButtonsVisible;
    private bool buttonsUp;
    private bool puzzleAtTop;

    private void PlaceToolbarButtons(double available, double standalonePuzzleWidth)
    {
        var puzzle = ShowExtensionDoor;
        // Reserve the download button so a new transfer cannot push the controls off the edge.
        buttonsUp = !icons && Prefs.ButtonsAtTop &&
            available >= 35 + (Prefs.HideBookmarksButton ? 0 : 28) + (puzzle ? 28 : 0);
        puzzleAtTop = buttonsUp && puzzle || standalonePuzzleWidth > 0 && available >= standalonePuzzleWidth;
    }

    private Button ExtensionButton() => ToolButton("puzzlepiece.extension", "Extensions (Ctrl+Alt+E)", ShowExtensions);

    private IEnumerable<Button> PinnedExtensions()
    {
        if (!ExtensionButtonsVisible) yield break;
        var library = Library;
        var buttons = new List<(string Id, Button View)>();
        foreach (var id in library.PinnedExtensionIds())
        {
            var entry = library.ExtensionPages[id];
            if (!entry.Enabled) continue;
            var button = ToolButton("puzzlepiece.extension", "Open " + entry.Name, anchor => OpenExtension(id, entry, anchor));
            button.Content = Design.Text(entry.Name.Length == 0 ? "+" : System.Globalization.StringInfo.GetNextTextElement(entry.Name),
                "Ink", 13);
            button.Width = 27;
            button.Padding = new Thickness(3);
            button.ContextMenu = Design.Menu([("Unpin " + entry.Name, () => PinExtension(id, entry, false)),
                ("Site access and compatibility", () => ShowExtensionSiteAccess(id, button)),
                ("Manage extensions", () => ShowSettingsCategory("Extensions"))]);
            buttons.Add((id, button));
            var drag = new ExtensionPinDrag();
            button.PreviewMouseLeftButtonDown += (_, args) =>
            {
                var start = args.GetPosition(this);
                drag.Begin(start.X, start.Y);
            };
            button.PreviewMouseMove += (_, args) =>
            {
                if (!button.IsMouseCaptured || args.LeftButton != MouseButtonState.Pressed) return;
                var at = args.GetPosition(this);
                if (!drag.Travel(at.X, at.Y)) return;
                button.Cursor = Cursors.SizeAll;
                args.Handled = true;
            };
            button.PreviewMouseLeftButtonUp += (_, args) =>
            {
                if (!drag.End()) return;
                args.Handled = true;
                button.ReleaseMouseCapture();
                if (!ExtensionButtonsVisible || library != Library) return;
                var index = buttons.FindIndex(item => new Rect(item.View.RenderSize).Contains(args.GetPosition(item.View)));
                if (index < 0) return;
                library.ExtensionPinOrder = ExtensionPins.Moving(id, index, buttons.Select(item => item.Id).ToArray(),
                    library.PinnedExtensionIds());
                app.ExtensionsChanged(library);
            };
            button.LostMouseCapture += (_, _) => { drag.End(); button.ClearValue(CursorProperty); };
            yield return button;
        }
    }

    private FrameworkElement WithExtensionPins(Button field)
    {
        if (!PinnedAtAddress) return field;
        var pins = PinnedExtensions().ToArray();
        if (pins.Length == 0) return field;
        var stack = new DockPanel();
        var run = new WrapPanel();
        foreach (var button in pins) run.Children.Add(button);
        DockPanel.SetDock(run, 27 * pins.Length + 157 <= LiveColumnWidth ? Dock.Right : Dock.Bottom);
        stack.Children.Add(run);
        stack.Children.Add(field);
        return stack;
    }

    private void PinExtension(string id, ExtensionEntry entry, bool pin)
    {
        if (!ReferenceEquals(Library.ExtensionPages.GetValueOrDefault(id), entry)) return;
        Library.PinExtension(id, pin);
        DismissOverlay();
        app.ExtensionsChanged(Library);
    }

    private void OpenExtension(string id, ExtensionEntry entry, FrameworkElement? anchor)
    {
        if (ExtensionEntry.Page(id, entry.Popup) != null) _ = ShowExtension(id, false, anchor);
        else if (ExtensionEntry.Page(id, entry.Panel) != null) _ = ShowExtension(id, true);
        else if (ExtensionEntry.Page(id, entry.Options) != null) _ = ShowExtension(id, true, options: true);
        else ShowSettingsCategory("Extensions");
    }

    private async void ShowExtensions(FrameworkElement? anchor)
    {
        if (!ExtensionButtonsVisible) { ShowSettingsCategory("Extensions"); return; }
        var library = Library;
        try
        {
            if (await BrowserProfile() is not { } profile) return;
            var installed = await profile.GetBrowserExtensionsAsync();
            if (closed || !ExtensionButtonsVisible || library != Library) return;
            DismissOverlay();
            var list = new StackPanel();
            list.Children.Add(Design.Text("Extensions", "Ink", 15));
            foreach (var item in installed.Where(item => item.IsEnabled))
            {
                var id = item.Id;
                if (!library.ExtensionPages.TryGetValue(id, out var entry))
                {
                    if (library.ExtensionFolders.TryGetValue(id, out var folder))
                        app.RegisterExtension(library, item, folder);
                    if (!library.ExtensionPages.TryGetValue(id, out entry))
                        library.ExtensionPages[id] = entry = new ExtensionEntry(Address.Clean(item.Name), null, null, null);
                }
                var row = new DockPanel { Margin = new Thickness(0, 3, 0, 3) };
                row.ContextMenu = Design.Menu([("Site access and compatibility", () => ShowExtensionSiteAccess(id, row))]);
                var pin = Design.Button(Design.Icon(entry.Pinned ? "\uE77A" : "\uE718", "Muted", 12),
                    (entry.Pinned ? "Unpin " : "Pin ") + entry.Name, () => PinExtension(id, entry, !entry.Pinned));
                DockPanel.SetDock(pin, Dock.Right);
                row.Children.Add(pin);
                if (ExtensionEntry.Page(id, entry.Panel) != null)
                {
                    var side = Design.Button(Design.Icon("\uE8A0", "Muted", 12), "Side panel for " + entry.Name,
                        () => _ = ShowExtension(id, true));
                    DockPanel.SetDock(side, Dock.Right);
                    row.Children.Add(side);
                }
                if (ExtensionEntry.Page(id, entry.Options) != null)
                {
                    var options = Design.Button(Design.Icon("\uE713", "Muted", 12), "Options for " + entry.Name,
                        () => _ = ShowExtension(id, true, options: true));
                    DockPanel.SetDock(options, Dock.Right);
                    row.Children.Add(options);
                }
                var action = Design.Button(Design.Text(entry.Name), "Run " + entry.Name, () => OpenExtension(id, entry, anchor));
                action.HorizontalContentAlignment = HorizontalAlignment.Left;
                row.Children.Add(action);
                list.Children.Add(row);
            }
            if (list.Children.Count == 1) list.Children.Add(Design.Text("No enabled extensions in this profile.", "Muted"));
            if (!ProxyWindows.Active)
                list.Children.Add(Design.Button("Add extension…", "Add extension…", () =>
                {
                    DismissOverlay();
                    OpenExtensionStore();
                }));
            list.Children.Add(Design.Button("Manage extensions", "Manage extensions", () => ShowSettingsCategory("Extensions")));
            ShowCard(new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                MaxHeight = Math.Min(420, Math.Max(120, ActualHeight - 80)) }, anchor, 322);
        }
        catch (Exception error) when (error is InvalidOperationException or COMException or NotImplementedException)
        {
            Status(error.Message);
        }
    }
}
