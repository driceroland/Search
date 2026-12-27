using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private bool zoomApplied;
    private string? appliedHost;
    private double appliedDefault;
    private bool appliedPdf;
    private WeakReference<ZoomControls>? zoomControls;

    internal double PageScale => control.ZoomFactor;

    private void ObserveZoom(CoreWebView2 core)
    {
        core.SourceChanged += (_, args) =>
        {
            if (disposed || !args.IsNewDocument) return;
            // Host-applied WebView2 zoom carries over to the next navigation.
            // Replace it as soon as the new document commits, including redirects.
            zoomApplied = false;
            Tab.Zoom = null;
            SetZoom();
        };
        control.ZoomFactorChanged += (_, _) =>
        {
            if (disposed || Core == null) return;
            if (Tab.Zoom != null) Tab.Zoom = control.ZoomFactor;
            if (zoomControls?.TryGetTarget(out var controls) == true) controls.Refresh();
        };
    }

    internal void SetZoom(double? newValue = null) => ApplyZoom(newValue, reset: false);

    private void ApplyZoom(double? newValue, bool reset)
    {
        if (Core == null || Source is not { } address) return;
        var prefs = app.Prefs;
        var host = PageZoom.Host(address);
        var pdf = PageZoom.IsPdf(address, RemoteMarkdown.ContentType(this, address));
        var home = PageZoom.Default(prefs);
        var manual = reset || newValue.HasValue;
        // Don't undo a private tab's temporary scale on unrelated preference
        // changes, or a PDF's scale on changes to the site default.
        if (!manual && zoomApplied && host == appliedHost && pdf == appliedPdf && (pdf || appliedDefault == home)) return;

        var legacy = owner.Site(this, address);
        var desired = reset ? (pdf ? 1 : home) : newValue is { } value ? PageZoom.Limit(value, pdf) :
            PageZoom.ForPage(prefs, address, legacy, pdf);
        zoomApplied = true;
        appliedHost = host;
        appliedDefault = home;
        appliedPdf = pdf;
        var changed = Math.Abs(control.ZoomFactor - desired) > PageZoom.Epsilon;
        if (changed) control.ZoomFactor = desired;
        if (manual || changed || desired != 1 || Tab.Zoom != null) Tab.Zoom = desired;
        if (zoomControls?.TryGetTarget(out var controls) == true) controls.Refresh();
        if (!manual) return;
        if (PageZoom.Remember(prefs, address, desired, Tab.Private || owner.PrivateWindow, pdf, legacy)) app.Dirty();
        if (changed) owner.Status("Zoom " + PageZoom.Percent(desired));
    }

    internal void ZoomBy(double factor)
    {
        if (Core != null) SetZoom(control.ZoomFactor * factor);
    }

    internal void ResetZoom()
    {
        ApplyZoom(null, reset: true);
        if (Core is { } core) _ = ResetPinch(core);
    }

    private static async Task ResetPinch(CoreWebView2 core)
    {
        // WebView2's pinch is a separate visual viewport scale.
        try { await core.CallDevToolsProtocolMethodAsync("Emulation.resetPageScaleFactor", "{}"); }
        catch (Exception error) when (error is COMException or InvalidOperationException or ArgumentException or TaskCanceledException) { }
    }

    internal void AttachZoomControls(ZoomControls controls) => zoomControls = new(controls);
}

internal sealed partial class BrowserWindow
{
    private bool RunZoomVariant(Key key, ModifierKeys mods)
    {
        if (address?.IsKeyboardFocusWithin == true) return false;
        var id = (key, mods) switch
        {
            (Key.OemPlus, Ctrl | Shift) or (Key.Add, Ctrl) => "zoomIn",
            (Key.Subtract, Ctrl) => "zoomOut",
            (Key.NumPad0, Ctrl) => "zoomReset",
            _ => null
        };
        if (id == null || Prefs.Shortcuts.ContainsKey(id)) return false;
        // A user binding to the same physical key takes precedence.
        if (Prefs.Shortcuts.Values.Any(value => value.Length > 0 && ParseShortcut(value, out var custom, out var held)
            && key == custom && mods == held)) return false;
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () => ExecuteCommand(id));
        return true;
    }

    private void ZoomCommand(string id)
    {
        var reset = id == "zoomReset";
        var factor = id == "zoomIn" ? WheelZoom.Step : 1 / WheelZoom.Step;
        if (ZoomSpacesSpread(reset ? null : factor)) return;
        if (peek == null)
        {
            if (CurrentMarkdown is { } document)
            {
                if (reset) document.ResetZoom();
                else document.ZoomBy(factor);
                return;
            }
            if (Active is { } tab && Address.IsInternal(tab.Url))
            {
                ZoomOwnPage(tab, reset ? null : factor);
                return;
            }
        }
        var target = peek ?? ActivePage;
        if (reset) target?.ResetZoom();
        else target?.ZoomBy(factor);
    }

    private void InstallOwnPageZoom(Tab tab, Border pane)
    {
        if (!Address.IsInternal(tab.Url)) return;
        var scale = tab.Zoom ?? 1;
        pane.LayoutTransform = new ScaleTransform(scale, scale);
        pane.PreviewMouseWheel += (_, args) =>
        {
            if (WheelFactor(args.Delta, Keyboard.Modifiers, args.StylusDevice != null, Prefs.WheelZoom) is not { } factor) return;
            ZoomOwnPage(tab, factor);
            args.Handled = true;
        };
    }

    private void ZoomOwnPage(Tab tab, double? factor)
    {
        if (paneBorders.FirstOrDefault(pane => Equals(pane.Tag, tab.Id)) is not { } pane) return;
        var scale = tab.Zoom ?? 1;
        var wanted = factor == null ? 1 : PageZoom.Limit(scale * factor.Value);
        if (Math.Abs(wanted - scale) <= PageZoom.Epsilon) return;
        tab.Zoom = wanted;
        pane.LayoutTransform = new ScaleTransform(wanted, wanted);
        Status("Zoom " + PageZoom.Percent(wanted));
    }

    private void AddZoomControls(Panel panel, TabPage target, Uri uri)
    {
        var controls = new ZoomControls("Zoom out", PageZoom.ActualSizeTitle(Prefs), "Zoom in",
            () => target.PageScale, direction =>
            {
                if (target.IsDisposed || target.Source != uri) return;
                if (direction == 0) target.ResetZoom();
                else target.ZoomBy(direction > 0 ? WheelZoom.Step : 1 / WheelZoom.Step);
            }, siteCard: true, shortcut: SiteCardShortcutHelp);
        controls.VerticalAlignment = VerticalAlignment.Center;
        var row = SiteCardMenu.Row("Zoom", trailing: controls);
        row.Margin = new Thickness(SiteCardMenu.TextInset, 0, 8, 0);
        panel.Children.Add(row);
        target.AttachZoomControls(controls);
    }
}

internal sealed partial class WpfSettings
{
    private void PageZoomSetting()
    {
        var controls = new ZoomControls("Decrease default page zoom", "Reset default page zoom", "Increase default page zoom",
            () => PageZoom.Default(Prefs), direction =>
            {
                var wanted = PageZoom.StepDefault(Prefs.DefaultZoom, direction);
                if (wanted == Prefs.DefaultZoom) return;
                Prefs.DefaultZoom = wanted;
                Changed();
            });
        controls.ToolTip = "Where every site starts. Ctrl++ and Ctrl+− are kept for each site.";
        Row("Page zoom", controls);
    }
}

internal sealed class ZoomControls : StackPanel
{
    private readonly Button reset;
    private readonly Func<double> current;

    internal ZoomControls(string smaller, string home, string larger, Func<double> current, Action<int> change,
        bool siteCard = false, Func<string, string, string>? shortcut = null)
    {
        this.current = current;
        Orientation = Orientation.Horizontal;
        Children.Add(Step("−", smaller, -1));
        reset = Step("", home, 0);
        if (!siteCard) reset.MinWidth = 56;
        Children.Add(reset);
        Children.Add(Step("+", larger, 1));
        Refresh();

        Button Step(string label, string help, int direction)
        {
            void Run()
            {
                change(direction);
                Refresh();
            }

            if (!siteCard) return Design.Button(label, help, Run);
            var button = SiteCardMenu.ZoomStep(label, help, Run, reset: direction == 0);
            if (shortcut != null)
                button.ToolTip = shortcut(help, direction switch { -1 => "zoomOut", 0 => "zoomReset", _ => "zoomIn" });
            return button;
        }
    }

    internal void Refresh()
    {
        var percent = PageZoom.Percent(current());
        if (reset.Content is TextBlock label) label.Text = percent;
        else reset.Content = percent;
        AutomationProperties.SetHelpText(reset, percent);
    }
}
