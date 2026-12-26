using System.Text.Json;
using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseDeveloperLite(App app, string origin, CancellationToken token)
    {
        if (!app.IsTest || !new Uri(origin).IsLoopback)
            throw new InvalidOperationException("Developer Tools Lite tests require local pages.");
        var saved = app.Prefs.EnableDeveloperTools;
        app.Prefs.EnableDeveloperTools = true;
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession { Width = 1080, Height = 720, SpaceId = space.Id, Spaces = [space] });

        T? Element<T>(string id) where T : FrameworkElement => VisualChildren(window).OfType<T>().FirstOrDefault(
            item => item.IsVisible && AutomationProperties.GetAutomationId(item) == id);
        async Task Until(Func<Task<bool>> condition, string message)
        {
            for (var attempt = 0; attempt < 160; attempt++)
            {
                if (await condition()) return;
                await Task.Delay(25, token);
            }
            throw new InvalidOperationException(message);
        }
        Task Expect(TabPage page, string expression, string message) =>
            Until(async () => await page.Execute(expression) == "true", message);
        void Click(Button button) => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, button));

        try
        {
            window.ToggleDeviceToolbar();
            window.ToggleLighthouse();
            Check(!window.CanUseDeveloperLite, "An empty tab cannot open Developer Tools Lite.");
            var tab = window.OpenTab(origin + "/developer-lite");
            var target = window.GetPage(tab);
            await WaitFor(target, "/developer-lite", token);
            await target.Execute("""
                (() => {
                    document.documentElement.lang = 'en';
                    document.title = 'Local fixture';
                    document.head.insertAdjacentHTML('beforeend', '<meta name="viewport" content="width=device-width, initial-scale=1"><meta name="description" content="fixture-description"><meta name="robots" content="noindex">');
                    document.body.innerHTML = '<h1>fixture-heading</h1><h3>fixture-summary</h3><input type="password" value="fixture-secret"><button aria-label="fixture-button"></button>';
                })()
                """);
            var originalAgent = await target.Execute("navigator.userAgent");
            var originalRatio = await target.Execute("devicePixelRatio");
            var originalMotion = await target.Execute("matchMedia('(prefers-reduced-motion: reduce)').matches");

            window.ToggleDeviceToolbar();
            await Until(() => Task.FromResult(Element<ComboBox>("DevicePreset") is not null), "Device Toolbar did not open.");
            Element<ComboBox>("DevicePreset")!.SelectedItem = "iPhone 16";
            await Expect(target,
                "innerWidth === 393 && screen.width === 393 && screen.height === 852 && devicePixelRatio === 3 && navigator.userAgent.includes('iPhone') && navigator.maxTouchPoints > 0",
                "The iPhone preset did not emulate its viewport, pixel ratio, user agent and touch support.");
            Click(Element<Button>("DeviceRotate")!);
            await Expect(target, "innerWidth === 852 && screen.height === 393", "Rotating did not swap the viewport dimensions.");

            var bar = Element<LiteDeviceBar>("DeviceToolbar")!;
            var rendering = VisualChildren(bar).OfType<Button>().Single(button => Equals(button.Content, "Rendering"));
            Click(rendering);
            var motion = rendering.ContextMenu.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Prefer reduced motion"));
            motion.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            rendering.ContextMenu.IsOpen = false;
            await Expect(target, "matchMedia('(prefers-reduced-motion: reduce)').matches", "Reduced motion did not reach the page.");

            await target.Execute("Document.prototype.createTreeWalker = () => { throw new Error('fixture-main-world'); };");
            window.ToggleLighthouse();
            await Until(() => Task.FromResult(Element<Button>("LighthouseRun") is not null), "The Lighthouse panel did not open.");
            Click(Element<Button>("LighthouseRun")!);
            await Until(() => Task.FromResult(Element<LiteAuditPanel>("LighthousePanel")?.Report is not null),
                "The isolated Lighthouse snapshot did not produce a report.");
            var panel = Element<LiteAuditPanel>("LighthousePanel")!;
            var report = panel.Report!;
            LiteAuditCheck Audit(string id) => report.Sections.SelectMany(section => section.Checks).Single(check => check.Id == id);
            Check(report.Sections.Count == 4 && Audit("dom").Score > 0 && Audit("title").Score == 1 && Audit("input-label").Score == 0 &&
                Audit("heading-order").Score == 0 && Audit("crawlable").Score == 0,
                "The report covers the selected document and identifies known accessibility and SEO findings.");
            Check(!JsonSerializer.Serialize(report).Contains("fixture-", StringComparison.Ordinal),
                "The report contains aggregate checks without fixture page text or form values.");

            var privateTab = window.OpenTab(origin + "/developer-lite-private", isPrivate: true);
            var privatePage = window.GetPage(privateTab);
            await WaitFor(privatePage, "/developer-lite-private", token);
            window.ToggleDeviceToolbar();
            window.ToggleLighthouse();
            Check(privatePage.Core?.Profile.IsInPrivateModeEnabled == true && privatePage.DeveloperLite is null &&
                Element<LiteDeviceBar>("DeviceToolbar") is null && Element<LiteAuditPanel>("LighthousePanel") is null,
                "Developer Tools Lite is unavailable in an InPrivate tab.");
            Check(await privatePage.Execute("navigator.userAgent") == originalAgent,
                "The preset user agent never crosses into a private tab.");

            window.Select(tab);
            await Until(() => Task.FromResult(Element<LiteAuditPanel>("LighthousePanel")?.Report == report),
                "Returning to the first tab did not restore its report.");
            await Expect(target, "innerWidth === 852 && devicePixelRatio === 3", "The first tab did not recover its rotated preset.");
            window.ToggleDeviceToolbar();
            await Expect(target, $"navigator.userAgent === {originalAgent} && devicePixelRatio === {originalRatio} && matchMedia('(prefers-reduced-motion: reduce)').matches === {originalMotion}",
                "Closing Device Toolbar did not restore the page's ordinary settings.");

            target.Navigate(new Uri(origin + "/developer-lite-next"));
            await WaitFor(target, "/developer-lite-next", token);
            Check(panel.Report is null, "Navigation clears the previous document's report.");
            window.ToggleDeviceToolbar();
            await Expect(target, "devicePixelRatio === 3", "Reopening Device Toolbar did not restore its preset.");
            await Until(() => Task.FromResult(Element<ComboBox>("DevicePreset") is not null), "The preset selector did not reopen.");
            Element<ComboBox>("DevicePreset")!.SelectedItem = "Responsive";
            Element<TextBox>("DeviceWidth")!.Text = "700";
            Element<TextBox>("DeviceHeight")!.Text = "320";
            var ratio = Element<TextBox>("DevicePixelRatio")!;
            ratio.Text = 1.5.ToString(System.Globalization.CultureInfo.CurrentCulture);
            ratio.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(window)!,
                Environment.TickCount, Key.Enter) { RoutedEvent = Keyboard.KeyDownEvent });
            await Expect(target, "screen.width === 700 && screen.height === 320 && devicePixelRatio === 1.5",
                "Responsive mode did not apply custom dimensions and pixel ratio.");
            app.Prefs.EnableDeveloperTools = false;
            window.RefreshDeveloperLite();
            await Expect(target, $"navigator.userAgent === {originalAgent} && devicePixelRatio === {originalRatio}",
                "Disabling developer tools did not clear the device overrides.");
            Check(Element<LiteDeviceBar>("DeviceToolbar") is null && Element<LiteAuditPanel>("LighthousePanel") is null,
                "Disabling developer tools closes both Lite panels.");
        }
        finally
        {
            window.Close();
            app.Prefs.EnableDeveloperTools = saved;
        }
    }
}
