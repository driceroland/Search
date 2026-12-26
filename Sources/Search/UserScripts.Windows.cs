using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class App
{
    private UserScripts? pageScripts;
    internal UserScripts PageScriptsFolder => pageScripts ??= new UserScripts(Path.Combine(DataPath, "Scripts"));

    internal async Task ReloadPageScripts()
    {
        await PageScriptsFolder.Reload(Prefs.UserScripts);
        await Task.WhenAll(windows.SelectMany(window => window.CustomizablePages()).Select(page => page.UpdateUserScripts()));
    }
}

internal sealed partial class BrowserWindow
{
    internal IEnumerable<TabPage> CustomizablePages() => web.Values.Concat(peekStacks.Values.SelectMany(stack => stack))
        .Where(page => !page.IsDisposed && page.Core != null).Distinct();
}

internal sealed partial class TabPage
{
    private readonly SemaphoreSlim customizationLock = new(1, 1);
    private readonly List<string> userScriptIds = [];
    private readonly List<string> pageWorldIds = [];
    private readonly List<string> siteStyleIds = [];
    private bool pageInstrumentation;
    private CoreWebView2DevToolsProtocolEventReceiver? scriptFrames;
    private const string ContentWorld = "Search User Scripts";
    private const string StyleWorld = "Search Site Styles";

    private async Task InstallPageCustomizations()
    {
        await UpdateSiteStyle(null, live: false);
        await UpdateUserScripts();
    }

    internal async Task UpdateUserScripts()
    {
        if (Tab.Private || owner.PrivateWindow) return;
        await customizationLock.WaitAsync();
        try
        {
            if (Core is not { } core) return;
            if (scriptFrames != null)
            {
                scriptFrames.DevToolsProtocolEventReceived -= UserFrameNavigated;
                scriptFrames = null;
            }
            foreach (var id in pageWorldIds) core.RemoveScriptToExecuteOnDocumentCreated(id);
            pageWorldIds.Clear();
            await Unregister(core, userScriptIds);
            if (disposed || !app.Prefs.UserScripts || !app.PageScriptsFolder.On) return;
            foreach (var script in app.PageScriptsFolder.Loaded)
            {
                if (disposed || !app.Prefs.UserScripts) return;
                if (script.Metadata.World == UserScriptWorld.Page)
                    pageWorldIds.Add(await core.AddScriptToExecuteOnDocumentCreatedAsync(script.Wrapped));
                else
                    await Register(core, userScriptIds, "if (window === top) {\n" + script.Wrapped + "\n}", ContentWorld);
            }
            if (!disposed && app.PageScriptsFolder.Loaded.Any(script => !script.MainFrameOnly &&
                script.Metadata.World == UserScriptWorld.Content))
            {
                scriptFrames = core.GetDevToolsProtocolEventReceiver("Page.frameNavigated");
                scriptFrames.DevToolsProtocolEventReceived += UserFrameNavigated;
            }
        }
        catch (Exception error) when (IsRegistrationError(error))
        {
            if (!disposed) owner.Status("Search couldn't update this tab's page scripts.");
        }
        finally { customizationLock.Release(); }
    }

    // Only the local, user-selected script text runs in the document. These
    // registrations have no host objects, Search message channel or bindings.
    // The default isolated world shares the DOM but not the page's JS globals.
    private async Task Register(CoreWebView2 core, List<string> registrations, string source, string world)
    {
        if (source.Length == 0) return;
        if (!pageInstrumentation)
        {
            await core.CallDevToolsProtocolMethodAsync("Page.enable", "{}");
            pageInstrumentation = true;
        }
        var options = JsonSerializer.Serialize(new { source, worldName = world });
        var reply = await core.CallDevToolsProtocolMethodAsync("Page.addScriptToEvaluateOnNewDocument", options);
        using var result = JsonDocument.Parse(reply);
        if (!result.RootElement.TryGetProperty("identifier", out var id) || id.GetString() is not { Length: > 0 } key)
            throw new InvalidOperationException("The page did not return a registration id.");
        registrations.Add(key);
    }

    // In WebView2 a new child frame may not inherit a document-start script
    // registered for the isolated world. Give each matching frame its own
    // ordinary, unprivileged world. Check the location again inside that world
    // in case the frame has already navigated by the time the request arrives.
    private async void UserFrameNavigated(object? sender, CoreWebView2DevToolsProtocolEventReceivedEventArgs args)
    {
        if (Core is not { } core || Tab.Private || owner.PrivateWindow || !app.Prefs.UserScripts) return;
        try
        {
            using var data = JsonDocument.Parse(args.ParameterObjectAsJson);
            if (!data.RootElement.TryGetProperty("frame", out var frame) || !frame.TryGetProperty("parentId", out _) ||
                !frame.TryGetProperty("id", out var id) || id.GetString() is not { } frameId ||
                !frame.TryGetProperty("url", out var address) || !Uri.TryCreate(address.GetString(), UriKind.Absolute, out var url))
                return;
            var catalog = app.PageScriptsFolder.Loaded;
            var matching = catalog.Where(script => script.Metadata.World == UserScriptWorld.Content &&
                !script.MainFrameOnly && script.Matches(Source) && script.Matches(url)).ToArray();
            if (matching.Length == 0) return;
            var reply = await core.CallDevToolsProtocolMethodAsync("Page.createIsolatedWorld",
                JsonSerializer.Serialize(new { frameId, worldName = ContentWorld }));
            using var created = JsonDocument.Parse(reply);
            if (!created.RootElement.TryGetProperty("executionContextId", out var context) || !context.TryGetInt32(out var contextId))
                return;
            foreach (var script in matching)
            {
                if (disposed || !app.Prefs.UserScripts || app.PageScriptsFolder.Loaded != catalog || !script.Matches(Source)) return;
                await core.CallDevToolsProtocolMethodAsync("Runtime.evaluate",
                    JsonSerializer.Serialize(new { contextId, expression = script.Wrapped }));
            }
        }
        catch (Exception error) when (IsRegistrationError(error)) { } // Child frame closed or changed renderer.
    }

    private static async Task Unregister(CoreWebView2 core, List<string> registrations)
    {
        while (registrations.Count > 0)
        {
            var identifier = registrations[^1];
            await core.CallDevToolsProtocolMethodAsync("Page.removeScriptToEvaluateOnNewDocument",
                JsonSerializer.Serialize(new { identifier }));
            registrations.RemoveAt(registrations.Count - 1);
        }
    }

    private static bool IsRegistrationError(Exception error) =>
        error is COMException or InvalidOperationException or ArgumentException or JsonException or TaskCanceledException;
}

internal sealed partial class WpfSettings
{
    private void PageCustomizationSettings(Func<string, bool> found)
    {
        if (found("Your own style for a site boost boosts CSS stylesheet customize custom CSS Arc theme"))
            SiteStyleSettings();
        if (!found("Run your own page scripts userscript user script user scripts greasemonkey tampermonkey violentmonkey javascript js match inject custom script"))
            return;

        var folder = app.PageScriptsFolder;
        var controls = new StackPanel { Orientation = Orientation.Horizontal };
        var toggle = Design.Toggle("Run your own page scripts", Prefs.UserScripts);
        toggle.Click += async (_, _) =>
        {
            Prefs.UserScripts = toggle.IsChecked == true;
            app.Dirty();
            await Reload();
        };
        controls.Children.Add(toggle);
        var open = Design.Button("Open Folder", "Open Scripts folder", () =>
        {
            try
            {
                var directory = Directory.CreateDirectory(folder.Folder);
                if (directory.Attributes.HasFlag(FileAttributes.ReparsePoint) || directory.FullName.StartsWith(@"\\", StringComparison.Ordinal))
                    throw new IOException("Scripts must be a local folder.");
                if (!app.IsTest) App.OpenSystem(directory.FullName);
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException or Win32Exception)
            {
                message.Text = "Couldn't open the Scripts folder.";
            }
        }, "Tile");
        open.Margin = new Thickness(10, 0, 0, 0);
        controls.Children.Add(open);
        if (Prefs.UserScripts)
        {
            var reload = Design.Button("Reload", "Reload page scripts", () => _ = Reload(), "Tile");
            reload.Margin = new Thickness(6, 0, 0, 0);
            controls.Children.Add(reload);
        }
        Row("Run your own page scripts", controls);
        Caption("Only enable scripts you trust. They run on matching web pages, never in private tabs.");
        if (!Prefs.UserScripts) return;
        if (folder.Loaded.Count == 0 && folder.Skipped.Count == 0)
            Caption("No scripts found. Put .js files with a // @match header in the Scripts folder, then Reload.");
        foreach (var script in folder.Loaded)
        {
            var matches = script.Metadata.Matches;
            var summary = matches[0].Raw + (matches.Count == 1 ? "" : $" +{matches.Count - 1}");
            if (script.Metadata.World == UserScriptWorld.Page) summary += " · page";
            Caption($"{script.Name}    {summary}", script.Metadata.Description ?? script.Id);
        }
        foreach (var file in folder.Skipped) Caption($"{file.Id}    Skipped · {file.Reason}");

        void Caption(string value, string? help = null)
        {
            var text = Design.Text(value, "Muted", 11.5);
            text.Margin = new Thickness(10, 3, 10, 3);
            text.TextWrapping = TextWrapping.Wrap;
            text.ToolTip = help;
            rows.Children.Add(text);
        }

        async Task Reload()
        {
            controls.IsEnabled = false;
            await app.ReloadPageScripts();
            if (IsLoaded)
            {
                Render();
                message.Text = Prefs.UserScripts ? "Scripts apply on the next page load." : "Page scripts are off.";
            }
        }
    }
}
