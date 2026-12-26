using System.Globalization;
using System.Text.Json;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private DeveloperLiteSession? dockedDeveloperLite;

    private TabPage? DeveloperLiteTarget => !closed && !PrivateWindow && Prefs.EnableDeveloperTools &&
        fullScreenPage is null && CurrentMarkdown is null && Active?.Private == false &&
        (peek ?? ActivePage) is { SupportsDeveloperLite: true } target ? target : null;

    internal bool CanUseDeveloperLite => DeveloperLiteTarget is not null;
    internal bool DeveloperLiteTargets(TabPage target) => DeveloperLiteTarget == target;

    internal void ToggleDeviceToolbar()
    {
        if (DeveloperLiteTarget?.OpenDeveloperLite() is not { } session) return;
        session.ToggleDevice();
        RedockDeveloperLite();
    }

    internal void ToggleLighthouse()
    {
        if (DeveloperLiteTarget?.OpenDeveloperLite() is not { } session) return;
        session.ToggleAudit();
        RedockDeveloperLite();
    }

    internal void ArrangeDeveloperLite()
    {
        var next = DeveloperLiteTarget?.DeveloperLite;
        if (dockedDeveloperLite != next) dockedDeveloperLite?.Attach(false);
        dockedDeveloperLite = next;
        if (next is null) return;

        next.Attach(true);
        if (next.Toolbar is { } toolbar)
        {
            DockPanel.SetDock(toolbar, Dock.Top);
            page.Children.Add(toolbar);
        }
        if (next.Audit is { } audit)
        {
            DockPanel.SetDock(audit, Dock.Bottom);
            page.Children.Add(audit);
        }
    }

    private void RedockDeveloperLite()
    {
        foreach (var child in page.Children.OfType<FrameworkElement>()
            .Where(item => item is LiteDeviceBar or LiteAuditPanel).ToArray())
            page.Children.Remove(child);

        var hasStage = page.Children.Contains(stageCard);
        if (hasStage) page.Children.Remove(stageCard);
        ArrangeDeveloperLite();
        if (hasStage) page.Children.Add(stageCard);
    }

    internal void RefreshDeveloperLite()
    {
        if (!Prefs.EnableDeveloperTools)
        {
            foreach (var target in web.Values) target.DeveloperLite?.Disable();
            foreach (var target in peekStacks.Values.SelectMany(stack => stack)) target.DeveloperLite?.Disable();
        }
        RedockDeveloperLite();
    }

    internal void ForgetDeveloperLite(DeveloperLiteSession session)
    {
        if (dockedDeveloperLite != session) return;
        dockedDeveloperLite = null;
        if (session.Toolbar is { } toolbar) page.Children.Remove(toolbar);
        if (session.Audit is { } audit) page.Children.Remove(audit);
    }

    internal void UpdateDeveloperLiteTarget(DeveloperLiteSession session)
    {
        if (dockedDeveloperLite == session && DeveloperLiteTarget?.DeveloperLite != session)
            RedockDeveloperLite();
    }
}

internal sealed partial class TabPage
{
    private Task developerLiteReset = Task.CompletedTask;
    internal DeveloperLiteSession? DeveloperLite { get; private set; }
    internal bool SupportsDeveloperLite => !disposed && !Tab.Private &&
        Core is { IsSuspended: false, Profile.IsInPrivateModeEnabled: false } &&
        Source is { Scheme: "http" or "https" };

    internal bool IsDeveloperLiteTarget => owner.DeveloperLiteTargets(this);
    internal FrameworkElement DeveloperLiteSurface => container;
    internal void DeveloperLiteSourceChanged(DeveloperLiteSession session) => owner.UpdateDeveloperLiteTarget(session);

    internal DeveloperLiteSession? OpenDeveloperLite() =>
        IsDeveloperLiteTarget && Core is { } core
            ? DeveloperLite ??= new(this, core, developerLiteReset, owner.ToggleDeviceToolbar, owner.ToggleLighthouse) : null;

    internal void ReleaseDeveloperLite()
    {
        if (DeveloperLite is not { } session) return;
        DeveloperLite = null;
        owner.ForgetDeveloperLite(session);
        session.Dispose();
        developerLiteReset = session.PreviewIdle;
    }

    internal void SizeDeveloperLiteViewport(LiteEmulation? device, double scale)
    {
        if (device is null)
        {
            control.ClearValue(FrameworkElement.WidthProperty);
            control.ClearValue(FrameworkElement.HeightProperty);
            control.ClearValue(FrameworkElement.HorizontalAlignmentProperty);
            control.ClearValue(FrameworkElement.VerticalAlignmentProperty);
            return;
        }
        var (width, height) = device.Viewport;
        control.Width = Math.Max(1, width * scale);
        control.Height = Math.Max(1, height * scale);
        control.HorizontalAlignment = HorizontalAlignment.Center;
        control.VerticalAlignment = VerticalAlignment.Center;
    }
}

internal sealed class DeveloperLiteSession : IDisposable
{
    private sealed record Preview(LiteEmulation Device, double Scale);

    private readonly CoreWebView2 core;
    private readonly Task previousReset;
    private readonly Action toggleDevice, toggleAudit;
    private readonly HashSet<string> unavailableOptions = new(StringComparer.Ordinal);
    private LiteEmulation device = new();
    private Preview? requested, applied;
    private bool attached, applying, disposed;
    private long auditVersion;
    private const string AuditReady = "Run local checks on the current document.";

    internal TabPage Target { get; }
    internal Task PreviewIdle { get; private set; }
    internal LiteDeviceBar? Toolbar { get; private set; }
    internal LiteAuditPanel? Audit { get; private set; }

    internal DeveloperLiteSession(TabPage target, CoreWebView2 core, Task previousReset, Action toggleDevice, Action toggleAudit)
    {
        Target = target;
        this.core = core;
        this.previousReset = previousReset;
        PreviewIdle = previousReset;
        this.toggleDevice = toggleDevice;
        this.toggleAudit = toggleAudit;
        target.DeveloperLiteSurface.SizeChanged += Resize;
        core.NavigationStarting += NavigationStarting;
        core.SourceChanged += SourceChanged;
        core.ProcessFailed += ProcessFailed;
    }

    internal void ToggleDevice()
    {
        Toolbar = Toolbar is null ? new LiteDeviceBar(device, ChangeDevice, toggleDevice) : null;
        UpdatePreview();
    }

    internal void ToggleAudit()
    {
        auditVersion++;
        Audit = Audit is null ? new LiteAuditPanel(RunAudit, toggleAudit) : null;
    }

    internal void Attach(bool value)
    {
        if (attached != value && !value) CancelRunningAudit();
        attached = value;
        UpdatePreview();
    }

    internal void Disable()
    {
        CancelRunningAudit();
        Toolbar = null;
        Audit = null;
        Attach(false);
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        Target.DeveloperLiteSurface.SizeChanged -= Resize;
        core.NavigationStarting -= NavigationStarting;
        core.SourceChanged -= SourceChanged;
        core.ProcessFailed -= ProcessFailed;
        Disable();
    }

    private void Resize(object sender, SizeChangedEventArgs args) => UpdatePreview();
    private void ChangeDevice(LiteEmulation value)
    {
        device = value;
        Toolbar?.Present(value);
        UpdatePreview();
    }

    private void NavigationStarting(object? sender, CoreWebView2NavigationStartingEventArgs args) => ResetReport();

    private void SourceChanged(object? sender, CoreWebView2SourceChangedEventArgs args)
    {
        ResetReport();
        UpdatePreview();
        Target.DeveloperLiteSourceChanged(this);
    }

    private void ProcessFailed(object? sender, CoreWebView2ProcessFailedEventArgs args)
    {
        if (args.ProcessFailedKind is CoreWebView2ProcessFailedKind.RenderProcessExited or CoreWebView2ProcessFailedKind.BrowserProcessExited)
            Target.ReleaseDeveloperLite();
    }

    private void ResetReport()
    {
        auditVersion++;
        Audit?.ResetReport();
    }

    private void CancelRunningAudit()
    {
        auditVersion++;
        if (Audit?.Running == true) Audit.End(AuditReady);
    }

    private void UpdatePreview()
    {
        Preview? next = null;
        if (attached && !disposed && Toolbar is not null && Target.IsDeveloperLiteTarget)
        {
            var surface = Target.DeveloperLiteSurface;
            var scale = device.Fit(Math.Max(1, surface.ActualWidth - 16), Math.Max(1, surface.ActualHeight - 16));
            next = new(device, scale);
        }
        if (next == requested) return;
        requested = next;
        Target.SizeDeveloperLiteViewport(next?.Device, next?.Scale ?? 1);
        if (!applying) PreviewIdle = ApplyPreview();
    }

    private async Task ApplyPreview()
    {
        applying = true;
        try
        {
            await previousReset;
            while (requested != applied)
            {
                var previous = applied;
                var next = requested;
                applied = next;
                var before = previous?.Device;
                var after = next?.Device;
                async Task Command(string name, object? arguments = null)
                {
                    if (next is not null && disposed) return;
                    try
                    {
                        await Call(name, arguments);
                        unavailableOptions.Remove(name);
                    }
                    catch (Exception error) when (InspectorProtocol.Unavailable(error) || error is OperationCanceledException)
                    {
                        unavailableOptions.Add(name);
                    }
                }

                if (next is { Device: var current } && (previous?.Scale != next.Scale ||
                    before?.Viewport != current.Viewport || before?.EffectivePixelRatio != current.EffectivePixelRatio ||
                    before?.MobileTouch != current.MobileTouch || before?.Landscape != current.Landscape))
                {
                    var (width, height) = current.Viewport;
                    await Command("Emulation.setDeviceMetricsOverride", new
                    {
                        width, height, deviceScaleFactor = current.EffectivePixelRatio, mobile = current.MobileTouch,
                        scale = next.Scale, screenWidth = width, screenHeight = height,
                        screenOrientation = new { type = current.Landscape ? "landscapePrimary" : "portraitPrimary", angle = current.Landscape ? 90 : 0 }
                    });
                }
                else if (next is null) await Command("Emulation.clearDeviceMetricsOverride");

                if ((before?.MobileTouch == true) != (after?.MobileTouch == true))
                {
                    var enabled = after?.MobileTouch == true;
                    await Command("Emulation.setTouchEmulationEnabled", new { enabled, maxTouchPoints = enabled ? 5 : 1 });
                    await Command("Emulation.setEmitTouchEventsForMouse", new { enabled, configuration = "mobile" });
                }
                if (before?.Device?.UserAgent != after?.Device?.UserAgent)
                    await Command("Emulation.setUserAgentOverride", new { userAgent = after?.Device?.UserAgent ?? "" });

                if (before?.ColorScheme != after?.ColorScheme || before?.ReducedMotion != after?.ReducedMotion)
                {
                    var features = new List<object>();
                    if (after?.ColorScheme is LiteColorScheme.Light or LiteColorScheme.Dark)
                        features.Add(new { name = "prefers-color-scheme", value = after.ColorScheme == LiteColorScheme.Dark ? "dark" : "light" });
                    if (after?.ReducedMotion == true) features.Add(new { name = "prefers-reduced-motion", value = "reduce" });
                    await Command("Emulation.setEmulatedMedia", new { features });
                }
                if ((before?.AutoDark == true) != (after?.AutoDark == true))
                    await Command("Emulation.setAutoDarkModeOverride", after?.AutoDark == true ? new { enabled = true } : null);
                if ((before?.NoLocalFonts == true) != (after?.NoLocalFonts == true))
                    await Command("CSS.setLocalFontsEnabled", new { enabled = after?.NoLocalFonts != true });
                if ((before?.Vision ?? LiteVision.Default) != (after?.Vision ?? LiteVision.Default))
                    await Command("Emulation.setEmulatedVisionDeficiency", new
                    {
                        type = after?.Vision switch
                        {
                            LiteVision.Blurred => "blurredVision",
                            LiteVision.Protanopia => "protanopia",
                            LiteVision.Deuteranopia => "deuteranopia",
                            LiteVision.Tritanopia => "tritanopia",
                            LiteVision.Achromatopsia => "achromatopsia",
                            _ => "none"
                        }
                    });
                if (before?.Location != after?.Location)
                {
                    if (after?.Location is not { } location) await Command("Emulation.clearGeolocationOverride");
                    else await Command("Emulation.setGeolocationOverride", location.Latitude is { } latitude &&
                        location.Longitude is { } longitude ? new { latitude, longitude, accuracy = 150 } : null);
                }
                if (before?.Orientation != after?.Orientation)
                {
                    if (after?.Orientation is not { } orientation) await Command("DeviceOrientation.clearDeviceOrientationOverride");
                    else await Command("DeviceOrientation.setDeviceOrientationOverride",
                        new { alpha = orientation.Alpha, beta = orientation.Beta, gamma = orientation.Gamma });
                }
                if (next is null) unavailableOptions.Clear();
                if (requested == next) Toolbar?.PreviewStatus(next?.Scale ?? 1, unavailableOptions.Count > 0);
            }
        }
        finally { applying = false; }
    }

    private async Task RunAudit(IReadOnlySet<LiteAuditCategory> categories)
    {
        if (Audit is not { } panel || !Target.IsDeveloperLiteTarget || categories.Count == 0) return;
        if (Target.Loading) { panel.End("Wait for the page to finish loading."); return; }
        var version = ++auditVersion;
        panel.Begin();
        bool Current() => version == auditVersion && Audit == panel && Target.IsDeveloperLiteTarget;
        try
        {
            await PreviewIdle.WaitAsync(TimeSpan.FromSeconds(4));
            if (!Current()) return;
            var mobile = applied?.Device.MobileTouch == true;
            var tree = await Call("Page.getFrameTree").WaitAsync(TimeSpan.FromSeconds(4));
            if (!Current()) return;
            var frame = tree.GetProperty("frameTree").GetProperty("frame").GetProperty("id").GetString();
            var world = await Call("Page.createIsolatedWorld", new { frameId = frame, worldName = "Search Developer Lite" })
                .WaitAsync(TimeSpan.FromSeconds(4));
            if (!Current()) return;
            var value = await Call("Runtime.evaluate", new
            {
                expression = LiteLighthouseScript.Collect,
                contextId = world.GetProperty("executionContextId").GetInt32(),
                awaitPromise = true, returnByValue = true, silent = true
            }).WaitAsync(TimeSpan.FromSeconds(4));
            if (!Current()) return;
            var result = !value.TryGetProperty("exceptionDetails", out _) &&
                value.GetProperty("result").TryGetProperty("value", out var data)
                ? LiteLighthouse.Read(data, categories, mobile) : null;
            if (result is null) panel.End("Local checks could not read this document.");
            else panel.ShowReport(result);
        }
        catch (Exception error) when (InspectorProtocol.Unavailable(error) || error is TimeoutException or OperationCanceledException)
        {
            if (Current()) panel.End("Local checks could not read this document.");
        }
    }

    private Task<JsonElement> Call(string method, object? arguments = null) => InspectorProtocol.Call(core, method, arguments);
}

internal sealed class LiteDeviceBar : Border
{
    private readonly TextBox width = Dimension("Viewport width", "DeviceWidth");
    private readonly TextBox height = Dimension("Viewport height", "DeviceHeight");
    private readonly TextBox ratio = Dimension("Device pixel ratio", "DevicePixelRatio");
    private readonly ComboBox presets = new() { MinWidth = 120, MaxWidth = 170 };
    private readonly CheckBox touch = new() { Content = "Mobile touch", VerticalContentAlignment = VerticalAlignment.Center };
    private readonly TextBlock preview = Design.Text("");
    private readonly Action<LiteEmulation> change;
    private LiteEmulation state;
    private bool presenting;

    internal LiteDeviceBar(LiteEmulation initial, Action<LiteEmulation> apply, Action close)
    {
        state = initial;
        change = apply;
        AutomationProperties.SetAutomationId(this, "DeviceToolbar");
        AutomationProperties.SetName(this, "Device Toolbar");
        Padding = new Thickness(8, 4, 8, 4);
        BorderThickness = new Thickness(0, 0, 0, 1);
        Design.Use(this, BackgroundProperty, "Ground");
        Design.Use(this, BorderBrushProperty, "Hairline");

        var bar = new WrapPanel { VerticalAlignment = VerticalAlignment.Center };
        Child = bar;
        presets.ItemsSource = new[] { "Responsive" }.Concat(LiteDevice.Presets.Select(device => device.Name));
        AutomationProperties.SetName(presets, "Device preset");
        AutomationProperties.SetAutomationId(presets, "DevicePreset");
        presets.SelectionChanged += (_, _) =>
        {
            if (presenting || presets.SelectedIndex < 0) return;
            var device = presets.SelectedIndex == 0 ? null : LiteDevice.Presets[presets.SelectedIndex - 1];
            change(state with { Device = device, MobileTouch = device is not null || state.MobileTouch });
        };
        Add(presets);
        CommitOnEdit(width);
        CommitOnEdit(height);
        CommitOnEdit(ratio);
        Add(width);
        Add(Design.Text("×"));
        Add(height);
        Add(Design.Text("DPR"));
        Add(ratio);

        var rotate = Design.Button("Rotate", "Rotate viewport", () => change(state with { Landscape = !state.Landscape }));
        AutomationProperties.SetAutomationId(rotate, "DeviceRotate");
        Add(rotate);
        touch.Checked += (_, _) => { if (!presenting) change(state with { MobileTouch = true }); };
        touch.Unchecked += (_, _) => { if (!presenting) change(state with { MobileTouch = false }); };
        Design.Use(touch, Control.ForegroundProperty, "Ink");
        Add(touch);
        Add(Menu("Rendering", Rendering));
        Add(Menu("Sensors", Sensors));
        Add(preview);
        Add(Design.Button("Close", "Close Device Toolbar", close));
        Present(initial);

        void Add(FrameworkElement element)
        {
            element.Margin = new Thickness(2, 1, 2, 1);
            element.VerticalAlignment = VerticalAlignment.Center;
            bar.Children.Add(element);
        }
    }

    internal void Present(LiteEmulation value)
    {
        presenting = true;
        state = value;
        presets.SelectedItem = value.Device?.Name ?? "Responsive";
        var (w, h) = value.Viewport;
        width.Text = w.ToString(CultureInfo.CurrentCulture);
        height.Text = h.ToString(CultureInfo.CurrentCulture);
        ratio.Text = value.EffectivePixelRatio.ToString("0.###", CultureInfo.CurrentCulture);
        width.IsReadOnly = height.IsReadOnly = ratio.IsReadOnly = value.Device is not null;
        touch.IsChecked = value.MobileTouch;
        presenting = false;
    }

    internal void PreviewStatus(double scale, bool failed) =>
        preview.Text = failed ? "Some overrides are unavailable" : $"Preview {scale:P0}";

    private static TextBox Dimension(string name, string id)
    {
        var field = Design.Entry(name);
        field.Width = 58;
        field.MaxLength = 6;
        AutomationProperties.SetAutomationId(field, id);
        return field;
    }

    private void CommitOnEdit(TextBox field)
    {
        field.LostKeyboardFocus += (_, _) => Commit();
        field.KeyDown += (_, args) =>
        {
            if (args.Key != Key.Enter) return;
            Commit();
            args.Handled = true;
        };
    }

    private void Commit()
    {
        if (presenting || state.Device is not null) return;
        var (oldWidth, oldHeight) = state.Viewport;
        var w = int.TryParse(width.Text, out var parsedWidth) ? LiteEmulation.ClampSize(parsedWidth) : oldWidth;
        var h = int.TryParse(height.Text, out var parsedHeight) ? LiteEmulation.ClampSize(parsedHeight) : oldHeight;
        var dpr = double.TryParse(ratio.Text, NumberStyles.Float, CultureInfo.CurrentCulture, out var parsedRatio) &&
            double.IsFinite(parsedRatio) ? Math.Clamp(parsedRatio, 1, 4) : state.EffectivePixelRatio;
        change(state with { Width = state.Landscape ? h : w, Height = state.Landscape ? w : h, PixelRatio = dpr });
    }

    private static Button Menu(string title, Func<ContextMenu> build)
    {
        Button? button = null;
        button = Design.Button(title, title, () =>
        {
            if (button is null) return;
            var menu = build();
            button.ContextMenu = menu;
            menu.PlacementTarget = button;
            menu.Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom;
            menu.IsOpen = true;
        });
        return button;
    }

    private ContextMenu Rendering()
    {
        var menu = new ContextMenu();
        foreach (var scheme in Enum.GetValues<LiteColorScheme>())
            Item(menu, scheme == LiteColorScheme.Default ? "Default color scheme" : $"Prefer {scheme.ToString().ToLowerInvariant()} colors",
                state.ColorScheme == scheme, () => change(state with { ColorScheme = scheme }));
        menu.Items.Add(new Separator());
        Item(menu, "Prefer reduced motion", state.ReducedMotion, () => change(state with { ReducedMotion = !state.ReducedMotion }));
        Item(menu, "Auto dark mode", state.AutoDark, () => change(state with { AutoDark = !state.AutoDark }));
        Item(menu, "Disable local fonts", state.NoLocalFonts, () => change(state with { NoLocalFonts = !state.NoLocalFonts }));
        menu.Items.Add(new Separator());
        foreach (var vision in Enum.GetValues<LiteVision>())
            Item(menu, vision switch { LiteVision.Default => "Default vision", LiteVision.Blurred => "Blurred vision", _ => vision.ToString() },
                state.Vision == vision, () => change(state with { Vision = vision }));
        return menu;
    }

    private ContextMenu Sensors()
    {
        var menu = new ContextMenu();
        var location = new MenuItem { Header = "Location" };
        menu.Items.Add(location);
        Item(location, "Default location", state.Location is null, () => change(state with { Location = null }));
        foreach (var preset in LiteLocation.Presets)
            Item(location, preset.Name, state.Location == preset, () => change(state with { Location = preset }));

        var orientation = new MenuItem { Header = "Orientation" };
        menu.Items.Add(orientation);
        Item(orientation, "Default orientation", state.Orientation is null, () => change(state with { Orientation = null }));
        foreach (var preset in LiteOrientation.Presets)
            Item(orientation, preset.Name, state.Orientation == preset, () => change(state with { Orientation = preset }));
        return menu;
    }

    private static void Item(ItemsControl parent, string title, bool selected, Action action)
    {
        var item = new MenuItem { Header = title, IsCheckable = true, IsChecked = selected };
        item.Click += (_, _) => action();
        parent.Items.Add(item);
    }
}

internal sealed class LiteAuditPanel : Border
{
    private readonly Dictionary<LiteAuditCategory, CheckBox> categories = new();
    private readonly StackPanel checks = new();
    private readonly TextBlock status = Design.Text("Run local checks on the current document.");
    private readonly Button run;
    internal bool Running { get; private set; }
    internal LiteAuditReport? Report { get; private set; }

    internal LiteAuditPanel(Func<IReadOnlySet<LiteAuditCategory>, Task> start, Action close)
    {
        Height = 246;
        AutomationProperties.SetAutomationId(this, "LighthousePanel");
        AutomationProperties.SetName(this, "Lighthouse");
        BorderThickness = new Thickness(0, 1, 0, 0);
        Design.Use(this, BackgroundProperty, "Ground");
        Design.Use(this, BorderBrushProperty, "Hairline");
        var content = new DockPanel { Margin = new Thickness(10, 5, 10, 6) };
        Child = content;

        var actions = new WrapPanel();
        DockPanel.SetDock(actions, Dock.Top);
        content.Children.Add(actions);
        var title = Design.Text("Lighthouse", size: 14);
        title.FontWeight = FontWeights.SemiBold;
        actions.Children.Add(title);
        run = Design.Button("Run checks", "Run local Lighthouse checks", () => _ = start(
            categories.Where(item => item.Value.IsChecked == true).Select(item => item.Key).ToHashSet()));
        run.Margin = new Thickness(6, 0, 0, 0);
        AutomationProperties.SetAutomationId(run, "LighthouseRun");
        actions.Children.Add(run);
        actions.Children.Add(Design.Button("Close", "Close Lighthouse", close));

        foreach (var category in Enum.GetValues<LiteAuditCategory>())
        {
            var choice = new CheckBox
            {
                Content = new LiteAuditSection(category, null, []).Title, IsChecked = true,
                VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(4, 3, 5, 3)
            };
            choice.Checked += (_, _) => UpdateRunButton();
            choice.Unchecked += (_, _) => UpdateRunButton();
            Design.Use(choice, Control.ForegroundProperty, "Ink");
            categories.Add(category, choice);
            actions.Children.Add(choice);
        }

        status.Margin = new Thickness(0, 5, 0, 4);
        status.TextWrapping = TextWrapping.Wrap;
        DockPanel.SetDock(status, Dock.Top);
        content.Children.Add(status);
        content.Children.Add(new ScrollViewer { Content = checks, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
    }

    internal void Begin()
    {
        Running = true;
        UpdateRunButton();
        Report = null;
        checks.Children.Clear();
        status.Text = "Checking the current document…";
    }

    internal void End(string message)
    {
        Running = false;
        UpdateRunButton();
        status.Text = message;
    }

    internal void ResetReport()
    {
        Report = null;
        checks.Children.Clear();
        End("Run local checks on the current document.");
    }

    internal void ShowReport(LiteAuditReport report)
    {
        Report = report;
        End(report.ElementLimitReached
            ? "Local snapshot of the first 12,000 elements and available load timings."
            : "Local snapshot with available load timings.");
        checks.Children.Clear();
        foreach (var section in report.Sections)
        {
            var score = section.Score is { } value ? $"{value * 100:F0}/100" : "Unavailable";
            var group = new Expander
            {
                Header = $"{section.Title} · {score}", IsExpanded = true,
                Content = new StackPanel { Margin = new Thickness(18, 2, 0, 7) }
            };
            Design.Use(group, Control.ForegroundProperty, "Ink");
            var rows = (StackPanel)group.Content;
            foreach (var check in section.Checks)
            {
                var result = check.Display ?? (check.Score switch { 1 => "Pass", 0 => "Fail", _ => "Unavailable" });
                var line = Design.Text($"{check.Title} · {result}");
                line.TextWrapping = TextWrapping.Wrap;
                rows.Children.Add(line);
                if (check.Score is < .9)
                {
                    var guidance = Design.Text(check.Guidance);
                    guidance.TextWrapping = TextWrapping.Wrap;
                    rows.Children.Add(guidance);
                }
            }
            checks.Children.Add(group);
        }
    }

    private void UpdateRunButton() => run.IsEnabled = !Running && categories.Values.Any(choice => choice.IsChecked == true);
}
