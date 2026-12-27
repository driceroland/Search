using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Documents;

namespace Search.Windows;

internal sealed partial class App
{
    private DevMode? developerMode;
    internal DevMode DeveloperMode => developerMode ??= new(() => Prefs);

    internal void RefreshDeveloperModeBars()
    {
        foreach (var window in windows) window.RefreshDeveloperModeBars();
    }
}

internal sealed partial class BrowserWindow
{
    internal void RefreshDeveloperModeBars()
    {
        foreach (var page in web.Values) page.RefreshDeveloperMode();
        foreach (var page in peekStacks.Values.SelectMany(stack => stack)) page.RefreshDeveloperMode();
    }

    internal void ToggleDeveloperMode()
    {
        if ((peek ?? ActivePage) is { Source: { } source } page && DevMode.Host(source) is not null)
            page.SetDeveloperMode(!app.DeveloperMode.IsOn(source, page.Tab.Private), source);
    }

    private void AddDeveloperModeChoice(Panel panel, TabPage page, Uri source)
    {
        if (DevMode.Host(source) is null) return;
        SiteCardMenu.AddSwitch(panel, "Developer Mode", app.DeveloperMode.IsOn(source, page.Tab.Private),
            toggle => page.SetDeveloperMode(toggle.IsChecked == true, source),
            SiteCardMenu.Shortcut(SiteCardShortcut("view.developerMode")),
            "The page's whole address and quick tools for inspecting and reloading it.");
    }
}

internal sealed partial class TabPage
{
    private DeveloperModeBar? devBar;

    internal void RefreshDeveloperMode()
    {
        var source = Source;
        if (source is null || !app.DeveloperMode.IsOn(source, Tab.Private))
        {
            if (devBar is not null) devBar.Visibility = Visibility.Collapsed;
            return;
        }

        if (devBar is null)
        {
            devBar = new DeveloperModeBar(this);
            container.Children.Insert(container.Children.IndexOf(notice), devBar);
        }
        devBar.Update(source, app.Prefs.EnableDeveloperTools, app.DeveloperMode.SkipsCache(source));
        devBar.Visibility = Visibility.Visible;
    }

    internal void SetDeveloperMode(bool on, Uri address)
    {
        if (DevMode.Host(address) is not { } host || DevMode.Host(Source) != host) return;
        app.DeveloperMode.Set(on, address, Tab.Private);
        if (!Tab.Private) app.Dirty();
        app.RefreshDeveloperModeBars();
    }

    private void ToggleDeveloperCache(Uri address)
    {
        app.DeveloperMode.SetSkipsCache(!app.DeveloperMode.SkipsCache(address), address);
        app.RefreshDeveloperModeBars();
    }

    private void OpenDeveloperInspector()
    {
        if (!app.Prefs.EnableDeveloperTools) return;
        try { owner.ShowWebInspector(this); }
        catch (Exception error) when (error is InvalidOperationException or COMException)
        {
            owner.Status("Couldn't open developer tools.");
        }
    }

    internal async Task ReloadWithDeveloperMode(bool fromOrigin = false)
    {
        if (Core is not { } core) return;
        try
        {
            var navigation = currentNavigationId;
            var source = core.Source;
            await UpdateDocumentScript();
            if (Core != core || currentNavigationId != navigation || core.Source != source) return;
            if (fromOrigin || app.DeveloperMode.SkipsCache(Source))
                await core.CallDevToolsProtocolMethodAsync("Page.reload", "{\"ignoreCache\":true}");
            else
                core.Reload();
        }
        catch (Exception error) when (error is InvalidOperationException or COMException) { }
    }

    private sealed class DeveloperModeBar : Border
    {
        private readonly TextBlock addressText = Design.Text("", "Muted", 11.5);
        private readonly Button addressButton;
        private readonly Button inspector;
        private readonly Button cache;
        private Uri? shown;
        private string copiedAddress = "";

        internal DeveloperModeBar(TabPage page)
        {
            Name = "DeveloperModeBar";
            HorizontalAlignment = HorizontalAlignment.Right;
            VerticalAlignment = VerticalAlignment.Bottom;
            Margin = new Thickness(8);
            Padding = new Thickness(3);
            CornerRadius = new CornerRadius(10);
            BorderThickness = new Thickness(1);
            Design.Use(this, BackgroundProperty, "Ground");
            Design.Use(this, BorderBrushProperty, "Hairline");
            AutomationProperties.SetName(this, "Developer Mode");

            var tools = new StackPanel { Orientation = Orientation.Horizontal };
            inspector = Tool("\uE943", "Developer tools", () =>
            {
                if (Current() is not null) page.OpenDeveloperInspector();
            });
            tools.Children.Add(inspector);
            tools.Children.Add(Tool("\uE72C", "Reload ignoring cache", async () =>
            {
                if (Current() is not null) await page.ReloadWithDeveloperMode(fromOrigin: true);
            }));
            cache = Tool("\uE7B8", "Keep cache off for this site", () =>
            {
                if (Current() is { } source) page.ToggleDeveloperCache(source);
            });
            tools.Children.Add(cache);
            tools.Children.Add(Tool("\uE711", "Turn off Developer Mode", () =>
            {
                if (Current() is { } source) page.SetDeveloperMode(false, source);
            }));

            addressText.FontFamily = ChromeFonts.Mono;
            addressText.FlowDirection = FlowDirection.LeftToRight;
            addressButton = Design.Button(addressText, "Copy full address", () =>
            {
                if (Current() is null) return;
                try
                {
                    Clipboard.SetText(copiedAddress);
                    page.owner.Status("Address copied.");
                }
                catch (COMException) { page.owner.Status("The clipboard is busy."); }
            });
            addressButton.MaxWidth = 428;
            addressButton.HorizontalContentAlignment = HorizontalAlignment.Stretch;

            var contents = new DockPanel();
            DockPanel.SetDock(tools, Dock.Right);
            contents.Children.Add(tools);
            contents.Children.Add(addressButton);
            Child = contents;

            Uri? Current() => page.Source is { } current && shown?.AbsoluteUri == current.AbsoluteUri &&
                page.app.DeveloperMode.IsOn(current, page.Tab.Private) ? current : null;
        }

        internal void Update(Uri source, bool enableInspector, bool cacheOff)
        {
            if (shown?.AbsoluteUri != source.AbsoluteUri)
            {
                shown = source;
                var (scheme, authority, rest) = DevMode.BarAddress(source);
                copiedAddress = scheme + authority + rest;
                var host = new Run(authority) { FontWeight = FontWeights.SemiBold };
                host.SetResourceReference(TextElement.ForegroundProperty, "Ink");
                addressText.Inlines.Clear();
                addressText.Inlines.Add(new Run(scheme));
                addressText.Inlines.Add(host);
                addressText.Inlines.Add(new Run(rest));
                addressButton.ToolTip = "Copy full address\n" + copiedAddress;
                AutomationProperties.SetHelpText(addressButton, copiedAddress);
            }
            inspector.IsEnabled = enableInspector;
            var cacheLabel = cacheOff ? "Cache off for this site's reloads" : "Keep cache off for this site";
            cache.ToolTip = cacheLabel;
            AutomationProperties.SetName(cache, cacheLabel);
            if (cacheOff) Design.Use(cache, Control.BackgroundProperty, "Hover");
            else cache.Background = Brushes.Transparent;
        }

        private static Button Tool(string glyph, string name, Action action)
        {
            var button = Design.Button(Design.Icon(glyph, "Ink", 12), name, action);
            button.Padding = new Thickness(6, 2, 6, 2);
            return button;
        }
    }
}
