using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private InspectorDock inspectorDock;
    internal InspectorView? Inspector { get; private set; }
    internal bool WebInspectorOpen => Inspector is not null;
    internal long InspectorDocument { get; private set; }
    internal bool CanInspect => !disposed && app.Prefs.EnableDeveloperTools && Core is { IsSuspended: false } &&
        Source is { Scheme: "http" or "https" or "file" };

    internal bool CanUseInspector => owner.CanInspectPage(this);
    internal void RememberInspectorDock(InspectorDock placement) => inspectorDock = placement;

    internal InspectorView? OpenWebInspector()
    {
        if (!CanInspect || Core is not { } core) return null;
        if (Inspector is not null) return Inspector;
        Inspector = new InspectorView(owner, this, inspectorDock);
        Inspector.StartProtocol(core);
        return Inspector;
    }

    internal void ReleaseWebInspector()
    {
        if (Inspector is not { } inspector) return;
        Inspector = null;
        owner.ForgetWebInspector(inspector);
        inspector.CloseProtocol();
    }

    // WebView2 can give us new managed wrappers on each MenuItems read.
    // Finding by object identity can return -1 and abort later menu handlers.
    internal static int PageMenuIndex(IList<CoreWebView2ContextMenuItem> items, string name)
    {
        for (var index = 0; index < items.Count; index++)
            if (items[index].Name == name) return index;
        return -1;
    }

    internal void HookWebInspector(CoreWebView2 core)
    {
        core.ContextMenuRequested += (_, args) =>
        {
            if (!CanUseInspector || args.Handled) return;
            var items = args.MenuItems;
            var index = PageMenuIndex(items, "inspectElement");
            var entry = core.Environment.CreateContextMenuItem("Inspect Element", null, CoreWebView2ContextMenuItemKind.Command);
            var location = args.Location;
            var document = InspectorDocument;
            var scale = VisualTreeHelper.GetDpi(control);
            var zoom = control.ZoomFactor;
            var x = (int)Math.Round(location.X / (scale.DpiScaleX * zoom));
            var y = (int)Math.Round(location.Y / (scale.DpiScaleY * zoom));
            entry.CustomItemSelected += (_, _) => owner.Dispatcher.BeginInvoke(
                () => owner.InspectWebElement(this, document, x, y));
            if (index >= 0) items.RemoveAt(index);
            items.Insert(index >= 0 ? index : items.Count, entry);
        };
        core.SourceChanged += (_, args) =>
        {
            if (disposed || !args.IsNewDocument) return;
            InspectorDocument++;
            if (CanInspect) Inspector?.ResetDocument();
            else ReleaseWebInspector();
        };
        core.DOMContentLoaded += (_, _) =>
        {
            if (Inspector is { } inspector) _ = inspector.RefreshElements();
        };
        core.ProcessFailed += (_, args) =>
        {
            if (args.ProcessFailedKind is CoreWebView2ProcessFailedKind.RenderProcessExited or CoreWebView2ProcessFailedKind.BrowserProcessExited)
            {
                InspectorDocument++;
                ReleaseWebInspector();
            }
        };
    }

    internal async Task<int?> InspectorNodeAt(int x, int y)
    {
        if (!CanUseInspector || Core is not { } core) return null;
        try
        {
            var node = await InspectorProtocol.Call(core, "DOM.getNodeForLocation", new { x, y });
            return node.TryGetProperty("backendNodeId", out var id) ? id.GetInt32() : null;
        }
        catch (Exception error) when (InspectorProtocol.Unavailable(error)) { return null; }
    }
}

internal static class InspectorProtocol
{
    internal static async Task<JsonElement> Call(CoreWebView2 core, string method, object? arguments = null)
    {
        using var result = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync(method,
            arguments is null ? "{}" : JsonSerializer.Serialize(arguments)));
        return result.RootElement.Clone();
    }

    internal static bool Unavailable(Exception error) =>
        error is InvalidOperationException or ArgumentException or COMException or JsonException or NotImplementedException or KeyNotFoundException;
}

internal sealed record InspectorNode(int BackendId, int ChildCount, string Title, IReadOnlyList<InspectorNode> Children)
{
    internal static InspectorNode Read(JsonElement node)
    {
        var title = node.GetProperty("nodeName").GetString() ?? "";
        var value = node.GetProperty("nodeValue").GetString() ?? "";
        if (node.GetProperty("nodeType").GetInt32() == 1)
        {
            var attributes = node.TryGetProperty("attributes", out var pairs) ? pairs : default;
            var parts = new List<string>();
            if (attributes.ValueKind == JsonValueKind.Array)
                for (var index = 0; index + 1 < Math.Min(8, attributes.GetArrayLength()); index += 2)
                    parts.Add($" {attributes[index].GetString()}=\"{Short(attributes[index + 1].GetString() ?? "")}\"");
            title = "<" + title.ToLowerInvariant() + string.Concat(parts) + ">";
        }
        else if (value.Length != 0) title += " " + Short(value.Trim());
        var children = node.TryGetProperty("children", out var descendants)
            ? descendants.EnumerateArray().Take(250).Select(Read).ToArray() : [];
        return new(node.GetProperty("backendNodeId").GetInt32(),
            node.TryGetProperty("childNodeCount", out var count) ? count.GetInt32() : children.Length,
            title, children);
    }

    private static string Short(string value) => value.Length > 90 ? value[..90] + "…" : value;
}

internal sealed partial class InspectorView
{
    private CoreWebView2? inspectedCore;
    private readonly List<(CoreWebView2DevToolsProtocolEventReceiver Receiver,
        EventHandler<CoreWebView2DevToolsProtocolEventReceivedEventArgs> Handler)> subscriptions = [];
    private bool dead;
    private bool wantsPicker;
    private bool overlayPicking;
    private Task? pickerOperation;
    private int elementsRevision;
    private int revealRevision;
    private int detailsRevision;
    private TreeViewItem? revealed;
    internal bool PickingElement => overlayPicking;

    internal void StartProtocol(CoreWebView2 core)
    {
        inspectedCore = core;
        Subscribe("Runtime.consoleAPICalled", message =>
        {
            var type = message.GetProperty("type").GetString();
            if (type == "clear") { messages.Clear(); return; }
            var arguments = message.GetProperty("args").EnumerateArray().Select(Describe);
            AddMessage($"[{type}] {string.Join(" ", arguments)}");
        });
        Subscribe("Runtime.exceptionThrown", message =>
            AddMessage("Error: " + ExceptionText(message.GetProperty("exceptionDetails"))));
        Subscribe("Overlay.inspectNodeRequested", message =>
        {
            if (!wantsPicker || !Target.CanUseInspector ||
                !message.TryGetProperty("backendNodeId", out var node)) return;
            CancelPick();
            _ = Reveal(node.GetInt32());
        });
        Subscribe("Overlay.inspectModeCanceled", _ => CancelPick());
        _ = EnableConsole();
        _ = RefreshElements();
    }

    private void Subscribe(string name, Action<JsonElement> receive)
    {
        if (inspectedCore is not { } core) return;
        try
        {
            var receiver = core.GetDevToolsProtocolEventReceiver(name);
            void Handler(object? sender, CoreWebView2DevToolsProtocolEventReceivedEventArgs args)
            {
                if (dead) return;
                try
                {
                    using var message = JsonDocument.Parse(args.ParameterObjectAsJson);
                    receive(message.RootElement);
                }
                catch (Exception error) when (InspectorProtocol.Unavailable(error)) { }
            }
            receiver.DevToolsProtocolEventReceived += Handler;
            subscriptions.Add((receiver, Handler));
        }
        catch (Exception error) when (InspectorProtocol.Unavailable(error)) { }
    }

    private async Task EnableConsole()
    {
        if (inspectedCore is not { } core) return;
        try { await InspectorProtocol.Call(core, "Runtime.enable"); }
        catch (Exception error) when (InspectorProtocol.Unavailable(error))
        {
            if (!dead) AddMessage("Console messages are unavailable for this page.");
        }
    }

    internal void CloseProtocol()
    {
        CancelPick();
        dead = true;
        foreach (var (receiver, handler) in subscriptions)
        {
            try { receiver.DevToolsProtocolEventReceived -= handler; }
            catch (Exception error) when (InspectorProtocol.Unavailable(error)) { }
        }
        subscriptions.Clear();
        inspectedCore = null;
    }

    private bool CurrentDocument(long document) => !dead && Target.InspectorDocument == document;

    internal void ResetDocument()
    {
        CancelPick();
        elements.Items.Clear();
        revealed = null;
        details.Clear();
        messages.Clear();
    }

    internal async Task RefreshElements()
    {
        if (dead || inspectedCore is not { } core) return;
        var document = Target.InspectorDocument;
        var revision = ++elementsRevision;
        try
        {
            var result = await InspectorProtocol.Call(core, "DOM.getDocument", new { depth = 1 });
            if (!CurrentDocument(document) || revision != elementsRevision) return;
            var root = InspectorNode.Read(result.GetProperty("root"));
            if (revealed is not null) elements.Items.Remove(revealed);
            var selected = revealed;
            detailsRevision++;
            details.Clear();
            elements.Items.Clear();
            var item = ElementItem(root, document);
            elements.Items.Add(item);
            item.IsExpanded = true;
            if (selected is not null)
            {
                elements.Items.Insert(0, selected);
                selected.IsSelected = true;
                if (selected.Tag is InspectorNode picked) ShowDetails(picked);
            }
        }
        catch (Exception error) when (InspectorProtocol.Unavailable(error))
        {
            if (CurrentDocument(document) && revision == elementsRevision)
                details.Text = "Elements are unavailable for this page.";
        }
    }

    private TreeViewItem ElementItem(InspectorNode node, long document)
    {
        var item = new TreeViewItem { Header = node.Title, Tag = node };
        Design.Use(item, Control.ForegroundProperty, "Ink");
        foreach (var child in node.Children) item.Items.Add(ElementItem(child, document));
        if (node.Children.Count <= 0 && node.ChildCount > 0)
        {
            item.Items.Add(new TreeViewItem { IsEnabled = false, Header = "Loading…" });
            item.Expanded += (_, args) =>
            {
                if (args.OriginalSource == item) _ = LoadChildren(item, node, document);
            };
        }
        return item;
    }

    private async Task LoadChildren(TreeViewItem item, InspectorNode node, long document)
    {
        if (!CurrentDocument(document) || inspectedCore is not { } core ||
            item.Items.Count != 1 || item.Items[0] is not TreeViewItem { IsEnabled: false } placeholder) return;
        item.Items.Clear();
        try
        {
            var result = await InspectorProtocol.Call(core, "DOM.describeNode", new { backendNodeId = node.BackendId, depth = 1 });
            if (!CurrentDocument(document)) return;
            var inspected = InspectorNode.Read(result.GetProperty("node"));
            foreach (var child in inspected.Children) item.Items.Add(ElementItem(child, document));
        }
        catch (Exception error) when (InspectorProtocol.Unavailable(error))
        {
            if (!CurrentDocument(document)) return;
            placeholder.Header = "Refresh elements to see changes";
            item.Items.Add(placeholder);
        }
    }

    private async void ShowDetails(InspectorNode node)
    {
        if (dead || inspectedCore is not { } core) return;
        details.Text = node.Title;
        var document = Target.InspectorDocument;
        var revision = ++detailsRevision;
        try
        {
            var response = await InspectorProtocol.Call(core, "DOM.getOuterHTML", new { backendNodeId = node.BackendId });
            if (!CurrentDocument(document) || revision != detailsRevision) return;
            var html = response.GetProperty("outerHTML").GetString() ?? "";
            details.Text = html.Length > 16000 ? html[..16000] + "…" : html;
        }
        catch (Exception error) when (InspectorProtocol.Unavailable(error)) { }
    }

    internal async Task Reveal(int backendNodeId)
    {
        if (dead || !Target.CanUseInspector || inspectedCore is not { } core) return;
        var document = Target.InspectorDocument;
        var revision = ++revealRevision;
        try
        {
            var response = await InspectorProtocol.Call(core, "DOM.describeNode", new { backendNodeId, depth = 1 });
            if (!CurrentDocument(document) || !Target.CanUseInspector || revision != revealRevision) return;
            if (revealed is not null) elements.Items.Remove(revealed);
            revealed = ElementItem(InspectorNode.Read(response.GetProperty("node")), document);
            elements.Items.Insert(0, revealed);
            revealed.IsSelected = true;
            revealed.BringIntoView();
        }
        catch (Exception error) when (InspectorProtocol.Unavailable(error))
        {
            if (CurrentDocument(document) && Target.CanUseInspector && revision == revealRevision)
                details.Text = "The selected element is unavailable.";
        }
    }

    internal Task TogglePick()
    {
        if (wantsPicker)
        {
            CancelPick();
            return pickerOperation ?? Task.CompletedTask;
        }
        if (dead || !Target.CanUseInspector || inspectedCore is not { } core) return Task.CompletedTask;
        Target.FocusPage();
        SetPicker(true);
        return pickerOperation ??= SyncPicker(core);
    }

    internal bool CancelPick()
    {
        if (!wantsPicker) return false;
        SetPicker(false);
        if (inspectedCore is { } core) pickerOperation ??= SyncPicker(core);
        return true;
    }

    private void SetPicker(bool active)
    {
        wantsPicker = active;
        if (active) Design.Use(pick, Control.BackgroundProperty, "Wash");
        else pick.Background = Brushes.Transparent;
        pick.ToolTip = active ? "Stop picking elements" : "Pick an element from the page";
        System.Windows.Automation.AutomationProperties.SetName(pick, (string)pick.ToolTip);
    }

    private async Task SyncPicker(CoreWebView2 core)
    {
        await System.Windows.Threading.Dispatcher.Yield();
        try
        {
            while (wantsPicker != overlayPicking)
            {
                var enable = wantsPicker;
                if (enable)
                {
                    await InspectorProtocol.Call(core, "DOM.enable");
                    await InspectorProtocol.Call(core, "Overlay.enable");
                    if (!wantsPicker || !Target.CanUseInspector)
                    {
                        SetPicker(false);
                        continue;
                    }
                    await InspectorProtocol.Call(core, "Overlay.setInspectMode", new
                    {
                        mode = "searchForNode",
                        highlightConfig = new
                        {
                            showInfo = true,
                            contentColor = new { r = 66, g = 133, b = 244, a = .28 },
                            paddingColor = new { r = 52, g = 168, b = 83, a = .24 },
                            borderColor = new { r = 251, g = 188, b = 5, a = .52 }
                        }
                    });
                }
                else await InspectorProtocol.Call(core, "Overlay.disable");
                overlayPicking = enable;
            }
        }
        catch (Exception error) when (InspectorProtocol.Unavailable(error))
        {
            var starting = wantsPicker;
            SetPicker(false);
            overlayPicking = false;
            if (starting && !dead && Target.CanUseInspector) details.Text = "Element picking is unavailable for this page.";
        }
        finally { pickerOperation = null; }
    }

    private async Task Evaluate(string expression)
    {
        if (dead || !Target.CanUseInspector || inspectedCore is not { } core) return;
        var document = Target.InspectorDocument;
        var objectGroup = "search-inspector-" + Guid.NewGuid().ToString("N");
        AddMessage("> " + expression);
        try
        {
            var result = await InspectorProtocol.Call(core, "Runtime.evaluate", new
            {
                expression, objectGroup, awaitPromise = true, userGesture = false, returnByValue = false
            });
            if (!CurrentDocument(document)) return;
            AddMessage(result.TryGetProperty("exceptionDetails", out var exception)
                ? "Error: " + ExceptionText(exception) : Describe(result.GetProperty("result")));
        }
        catch (Exception error) when (InspectorProtocol.Unavailable(error))
        {
            if (CurrentDocument(document)) AddMessage("The expression could not be evaluated.");
        }
        finally
        {
            try { await InspectorProtocol.Call(core, "Runtime.releaseObjectGroup", new { objectGroup }); }
            catch (Exception error) when (InspectorProtocol.Unavailable(error)) { }
        }
    }

    private static string ExceptionText(JsonElement exception) => exception.TryGetProperty("exception", out var value)
        ? Describe(value) : exception.GetProperty("text").GetString() ?? "JavaScript exception";

    private static string Describe(JsonElement value)
    {
        if (value.TryGetProperty("value", out var literal))
            return literal.ValueKind == JsonValueKind.String ? literal.GetString() ?? "" : literal.GetRawText();
        if (value.TryGetProperty("description", out var description)) return description.GetString() ?? "";
        return value.TryGetProperty("type", out var type) ? type.GetString() ?? "" : "";
    }
}
