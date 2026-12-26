using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static class ExtensionSiteAccessView
{
    internal const string Title = "Site access and compatibility";
    internal const string ProfileControl = "WebView2 manages website permissions. Search can enable or disable this extension for the entire profile.";

    internal static ExtensionSiteAccess? Manifest(Library library, string id)
    {
        if (library.ExtensionPages.GetValueOrDefault(id)?.SiteAccess is { } saved) return saved;
        if (!library.ExtensionFolders.TryGetValue(id, out var folder)) return null;

        try
        {
            var file = new FileInfo(Path.Combine(folder, "manifest.json"));
            if (file is { Exists: true, Length: > 0 and <= 1048576 } && !file.Attributes.HasFlag(FileAttributes.ReparsePoint))
                return ExtensionEntry.Read("", File.ReadAllText(file.FullName)).SiteAccess;
        }
        catch (Exception error) when (error is JsonException or IOException or UnauthorizedAccessException or ArgumentException) { }
        return null;
    }

    internal static StackPanel Details(ExtensionSiteAccess? manifest, bool enabled, Uri? page = null)
    {
        var details = new StackPanel();
        AddText(enabled ? "Enabled in this profile" : "Disabled in this profile", "Ink");
        AddText(ProfileControl);
        if (manifest is null)
        {
            AddText("Manifest details are unavailable for this installation.");
            return details;
        }

        if (Declares("nativeMessaging"))
        {
            AddText("Native messaging", "Ink");
            AddText("The extension requests communication with a companion desktop app. WebView2 handles native messaging, and a connection requires a compatible host registered for the extension.");
        }

        if (page is { IsAbsoluteUri: true, Scheme: "http" or "https" })
        {
            var requests = manifest.RequestsFor(page);
            var matches = new List<string>();
            if (requests.HasFlag(ExtensionSiteRequests.RequiredHost)) matches.Add("requested host access");
            if (requests.HasFlag(ExtensionSiteRequests.OptionalHost)) matches.Add("optional host access");
            if (requests.HasFlag(ExtensionSiteRequests.ContentScript)) matches.Add("a content script declaration");
            AddText(matches.Count == 0 ? "No listed website pattern matches this page."
                : "This page matches " + string.Join(", ", matches) + ".", "Ink");
        }

        if (manifest.RequiredHosts.Count + manifest.OptionalHosts.Count + manifest.ContentScripts.Count == 0)
            AddText("No website patterns are declared in the manifest.");
        else
        {
            AddList("Requested host access", manifest.RequiredHosts);
            AddList("Optional host access", manifest.OptionalHosts);
            if (manifest.RequiredHosts.Count + manifest.OptionalHosts.Count > 0)
                AddText("Host permissions apply to matching origins regardless of the path in the pattern.");
            if (manifest.ContentScripts.Count > 0)
            {
                AddText("Declared content scripts", "Ink");
                foreach (var script in manifest.ContentScripts) AddText(DescribeScript(script), indent: 8);
            }
            AddText("These are manifest declarations. Actual access can vary with WebView2, optional permissions and extension activity.");
        }

        AddList("Requested extension APIs", manifest.RequiredApis);
        AddList("Optional extension APIs", manifest.OptionalApis);
        if (Declares("activeTab"))
            AddText("activeTab requests temporary access to a tab after a qualifying extension action. WebView2 decides when that access is granted.");

        return details;

        bool Declares(string permission) => manifest.RequiredApis.Contains(permission, StringComparer.Ordinal) ||
            manifest.OptionalApis.Contains(permission, StringComparer.Ordinal);

        void AddList(string heading, IReadOnlyList<string> values)
        {
            if (values.Count == 0) return;
            AddText(heading, "Ink");
            AddText(string.Join("\n", values.Select(Address.Clean)), indent: 8);
        }

        void AddText(string content, string tone = "Muted", double indent = 0)
        {
            var label = Design.Text(content, tone, 12);
            label.TextWrapping = TextWrapping.Wrap;
            label.TextTrimming = TextTrimming.None;
            label.Margin = new Thickness(indent, 0, 0, 4);
            details.Children.Add(label);
        }
    }

    private static string DescribeScript(ExtensionSiteScript script)
    {
        var rows = new List<string> { "Matches  " + Patterns(script.Matches) };
        if (script.ExcludeMatches.Count > 0) rows.Add("Excluded patterns  " + Patterns(script.ExcludeMatches));
        if (script.IncludeGlobs.Count > 0) rows.Add("Included URL filters  " + Patterns(script.IncludeGlobs));
        if (script.ExcludeGlobs.Count > 0) rows.Add("Excluded URL filters  " + Patterns(script.ExcludeGlobs));
        return string.Join("\n", rows);

        static string Patterns(IEnumerable<string> values) => string.Join(", ", values.Select(Address.Clean));
    }
}

internal sealed partial class WpfSettings
{
    private static void AddExtensionSiteAccess(StackPanel host, Library library, CoreWebView2BrowserExtension extension)
    {
        var id = extension.Id;
        var expander = new Expander
        {
            Header = Design.Text(ExtensionSiteAccessView.Title, "Muted", 12),
            Margin = new Thickness(0, 0, 0, 9),
            Padding = new Thickness(4)
        };
        AutomationProperties.SetAutomationId(expander, "ExtensionSiteAccess-" + id);
        AutomationProperties.SetName(expander, ExtensionSiteAccessView.Title + " for " + Address.Clean(extension.Name));
        expander.Expanded += (_, _) => expander.Content ??=
            ExtensionSiteAccessView.Details(ExtensionSiteAccessView.Manifest(library, id), extension.IsEnabled);
        host.Children.Add(expander);
    }
}

internal sealed partial class BrowserWindow
{
    internal async void ShowExtensionSiteAccess(string id, FrameworkElement? anchor = null)
    {
        if (!ExtensionButtonsVisible) return;
        var library = Library;
        var tab = Active;
        var url = tab?.Url;
        try
        {
            if (await BrowserProfile() is not { } profile) return;
            var installed = await profile.GetBrowserExtensionsAsync();
            if (closed || !ExtensionButtonsVisible || Library != library || Active != tab || tab?.Url != url) return;
            if (installed.FirstOrDefault(extension => extension.Id == id) is not { } extension) return;

            Uri.TryCreate(url, UriKind.Absolute, out var page);
            var card = new StackPanel();
            AutomationProperties.SetAutomationId(card, "ExtensionSiteAccessCard");
            var title = Design.Text(Address.Clean(extension.Name), "Ink", 15);
            title.Margin = new Thickness(0, 0, 0, 6);
            card.Children.Add(title);
            card.Children.Add(ExtensionSiteAccessView.Details(ExtensionSiteAccessView.Manifest(library, id), extension.IsEnabled, page));
            card.Children.Add(Design.Button("Manage extensions", "Manage extensions", () =>
            {
                DismissOverlay();
                ShowSettingsCategory("Extensions");
            }));
            ShowCard(new ScrollViewer
            {
                Content = card, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                MaxHeight = Math.Min(420, Math.Max(120, ActualHeight - 185))
            }, anchor, width: 365);
        }
        catch (Exception error) when (error is InvalidOperationException or COMException or NotImplementedException)
        {
            Status(error.Message);
        }
    }
}
