using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseExtensionSiteAccess(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin) is { Scheme: "http", IsLoopback: true },
            "Extension site access tests require an isolated profile and a loopback fixture.");

        const string name = "Search site access fixture";
        const string allowed = "/extension-site-allowed";
        const string excluded = "/extension-site-allowed-excluded";
        const string outside = "/extension-site-outside";
        const string marker = "document.documentElement.dataset.searchExtensionSiteAccess ?? null";
        var host = new Uri(origin).Host;
        var folder = Directory.CreateDirectory(Path.Combine(app.DataPath, "extension-site-access-" + Guid.NewGuid().ToString("N"))).FullName;
        File.WriteAllText(Path.Combine(folder, "manifest.json"), $$"""
            {
              "manifest_version": 3, "name": "{{name}}", "version": "1",
              "permissions": ["nativeMessaging", "activeTab"],
              "host_permissions": ["http://{{host}}{{allowed}}*"],
              "optional_host_permissions": ["http://localhost/*"],
              "content_scripts": [{"matches":["http://{{host}}{{allowed}}*"],
                                   "exclude_matches":["http://{{host}}{{excluded}}*"],
                                   "run_at":"document_start", "js":["site.js"]}]
            }
            """);
        File.WriteAllText(Path.Combine(folder, "site.js"), """
            document.addEventListener('DOMContentLoaded', () => {
                document.documentElement.dataset.searchExtensionSiteAccess = 'loaded';
            });
            """);

        var window = app.OpenWindow(new WindowSession { Width = 1080, Height = 720 });
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(30));
        var testToken = limit.Token;
        try
        {
            var profile = await window.BrowserProfile().WaitAsync(testToken) ?? throw new InvalidOperationException("Missing test profile.");
            var extension = await profile.AddBrowserExtensionAsync(folder).WaitAsync(testToken);
            var id = extension.Id;
            var library = window.Library;
            var accessId = "ExtensionSiteAccess-" + id;
            try
            {
                app.RegisterExtension(library, extension, folder);

                var matching = await Load(allowed);
                Check(await matching.Execute(marker) == "\"loaded\"", "WebView2 runs the declared content script on a matching page.");
                Check(await (await Load(excluded)).Execute(marker) == "null", "WebView2 enforces the content script's exclusion.");
                Check(await (await Load(outside)).Execute(marker) == "null", "WebView2 leaves unrelated pages untouched by the content script.");

                window.Select(matching.Tab);
                window.RunShortcut(Key.E, ModifierKeys.Control | ModifierKeys.Alt);
                Button? action;
                while ((action = VisualChildren(window).OfType<Button>().FirstOrDefault(button =>
                    button.IsVisible && AutomationProperties.GetName(button) == "Run " + name)) is null)
                    await Task.Delay(30, testToken);
                var menuItem = (action.Parent as FrameworkElement)?.ContextMenu?.Items.OfType<MenuItem>()
                    .SingleOrDefault(item => Equals(item.Header, ExtensionSiteAccessView.Title));
                Check(menuItem is not null, "The extension launcher offers site access and compatibility details.");
                menuItem!.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
                var card = await WaitElement<StackPanel>("ExtensionSiteAccessCard");
                Check(Contains(card, "This page matches requested host access, a content script declaration."),
                    "The extension card describes why the current page matches the manifest.");

                window.ShowSettingsCategory("Extensions");
                var details = await WaitElement<Expander>(accessId);
                details.IsExpanded = true;
                await Idle(window, testToken);
                Check(Contains(details, "Enabled in this profile") &&
                    Contains(details, "http://" + host + allowed + "*") && Contains(details, "http://localhost/*") &&
                    Contains(details, "Excluded patterns") && Contains(details, "companion desktop app") &&
                    Contains(details, ExtensionSiteAccessView.ProfileControl),
                    "Extension settings presents requested and optional patterns, script exclusions, API compatibility, and the profile control.");

                Invoke(window, "Toggle " + name);
                while ((await profile.GetBrowserExtensionsAsync().WaitAsync(testToken)).Single(item => item.Id == id).IsEnabled ||
                       ReferenceEquals(Find<Expander>(accessId), details))
                    await Task.Delay(30, testToken);
                details = await WaitElement<Expander>(accessId);
                details.IsExpanded = true;
                await Idle(window, testToken);
                Check(Contains(details, "Disabled in this profile"), "Extension settings reflects the native disable operation.");

                Check(await (await Load(allowed + "-after-disable")).Execute(marker) == "null",
                    "A matching page receives no content script while the extension is disabled in this profile.");

                window.ShowSettingsCategory("Extensions");
                await WaitElement<Expander>(accessId);
                Invoke(window, "Toggle " + name);
                while (!(await profile.GetBrowserExtensionsAsync().WaitAsync(testToken)).Single(item => item.Id == id).IsEnabled)
                    await Task.Delay(30, testToken);
                Check(await (await Load(allowed + "-after-enable")).Execute(marker) == "\"loaded\"",
                    "WebView2 runs the declared content script again after the extension is enabled.");
            }
            finally
            {
                await extension.RemoveAsync();
                library.ForgetExtension(id);
                app.ExtensionsChanged(library);
            }
        }
        finally
        {
            window.CloseRequested();
        }

        async Task<T> WaitElement<T>(string automationId) where T : FrameworkElement
        {
            T? element;
            while ((element = Find<T>(automationId)) is null) await Task.Delay(30, testToken);
            return element;
        }

        T? Find<T>(string automationId) where T : FrameworkElement => VisualChildren(window).OfType<T>()
            .FirstOrDefault(element => element.IsVisible && AutomationProperties.GetAutomationId(element) == automationId);

        static bool Contains(DependencyObject scope, string text) => VisualChildren(scope).OfType<TextBlock>()
            .Any(block => block.Text.Contains(text, StringComparison.Ordinal));

        async Task<TabPage> Load(string path)
        {
            var page = window.GetPage(window.OpenTab(origin + path));
            await WaitFor(page, path, testToken);
            return page;
        }
    }
}
