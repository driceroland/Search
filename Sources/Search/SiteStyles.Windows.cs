using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    private SiteStyles? styles;
    internal SiteStyles Styles => styles ??= new SiteStyles(store) { On = Prefs.SitesStyles };

    private void SaveSiteStyles() => styles?.Write(store);

    internal Task SetSiteStyle(string host, string css, string profile)
    {
        if (!Styles.Set(host, css, Library(profile))) return Task.CompletedTask;
        Dirty();
        return Restyle(host);
    }

    internal Task Restyle(string? host = null)
    {
        Styles.On = Prefs.SitesStyles;
        if (!Styles.On)
            foreach (var window in windows.ToArray()) window.CloseSiteStyleEditor();
        // Update the currently displayed host without reloading. Rearm every
        // live view for the next navigation, including peeks and parked tabs.
        return Task.WhenAll(windows.SelectMany(window => window.CustomizablePages())
            .Select(page => page.UpdateSiteStyle(host, live: true)));
    }
}

internal sealed partial class TabPage
{
    internal async Task UpdateSiteStyle(string? host, bool live)
    {
        await customizationLock.WaitAsync();
        try
        {
            if (Core is not { } core) return;
            var library = app.Library(Profile);
            await Unregister(core, siteStyleIds);
            if (disposed) return;
            await Register(core, siteStyleIds, app.Styles.DocumentStart(library), StyleWorld);
            if (live && !disposed && SiteStyles.Host(Source) is { } current && (host == null || current == host))
                await Execute(app.Styles.Live(current, library));
        }
        catch (Exception error) when (IsRegistrationError(error))
        {
            if (!disposed) owner.Status("Search couldn't update this tab's style.");
        }
        finally { customizationLock.Release(); }
    }
}

internal sealed partial class BrowserWindow
{
    private TextBox? styleEditor;

    private void AddSiteStyleButton(Panel panel, TabPage target, Action<Action> run)
    {
        if (!Prefs.SitesStyles) return;
        var button = SiteCardMenu.Command("Edit Site Style…", () => run(EditSiteStyle));
        button.IsEnabled = !target.Tab.Private && !PrivateWindow && SiteStyles.Host(target.Source) != null;
        if (!button.IsEnabled)
        {
            button.ToolTip = "Not in a private tab";
            ToolTipService.SetShowOnDisabled(button, true);
        }
        panel.Children.Add(button);
    }

    internal void CloseSiteStyleEditor()
    {
        if (styleEditor?.IsLoaded == true) DismissOverlay();
    }

    private void EditSiteStyle()
    {
        if (styleEditor?.IsLoaded == true) { DismissOverlay(); return; }
        if (!Prefs.SitesStyles || (peek ?? ActivePage) is not { } target ||
            SiteStyles.Host(target.Source) is not { } host) return;
        if (target.Tab.Private || PrivateWindow) { Status("Not in a private tab"); return; }
        target.CancelPicker();
        CloseHiddenPanel();
        DismissOverlay();
        var profile = target.Profile;
        var saved = app.Styles.Written(host, app.Library(profile));
        var size = StylePanelSize.Kept(Prefs).Pulled(0, 0, ActualWidth, ActualHeight);
        var content = new StackPanel();
        var heading = Design.Text(host, size: 15);
        heading.FontWeight = FontWeights.SemiBold;
        content.Children.Add(heading);
        var caption = Design.Text("CSS for every page of this site", "Muted", 12);
        caption.Margin = new Thickness(0, 5, 0, 6);
        content.Children.Add(caption);
        var editor = styleEditor = Design.Entry("CSS for " + host, saved);
        editor.AcceptsReturn = true;
        editor.AcceptsTab = true;
        editor.Height = size.Height;
        editor.VerticalContentAlignment = VerticalAlignment.Top;
        editor.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        editor.HorizontalScrollBarVisibility = ScrollBarVisibility.Auto;
        editor.FontFamily = ChromeFonts.Mono;
        editor.FontSize = 12;
        editor.Padding = new Thickness(8);
        Design.Use(editor, Control.BackgroundProperty, "Wash");
        content.Children.Add(editor);

        var foot = new DockPanel { Margin = new Thickness(0, 6, 0, 0), LastChildFill = false };
        var grip = new Thumb
        {
            Width = 22, Height = 22, Cursor = Cursors.SizeNESW, ToolTip = "Drag to resize", Focusable = false
        };
        var glyph = new FrameworkElementFactory(typeof(TextBlock));
        glyph.SetValue(TextBlock.TextProperty, "⤢");
        glyph.SetValue(TextBlock.FontSizeProperty, 16d);
        glyph.SetValue(TextBlock.TextAlignmentProperty, TextAlignment.Center);
        glyph.SetResourceReference(TextBlock.ForegroundProperty, "Muted");
        grip.Template = new ControlTemplate(typeof(Thumb)) { VisualTree = glyph };
        AutomationProperties.SetName(grip, "Resize site style editor");
        grip.DragDelta += (_, args) => Resize(size.Pulled(args.HorizontalChange, args.VerticalChange, ActualWidth, ActualHeight));
        grip.MouseDoubleClick += (_, args) =>
        {
            Resize(StylePanelSize.First.Pulled(0, 0, ActualWidth, ActualHeight));
            args.Handled = true;
        };
        foot.Children.Add(grip);
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(250) };
        var done = Design.ActionPill("Done", "Done editing site style", () =>
        {
            if (Save()) DismissOverlay();
        }, filled: true);
        DockPanel.SetDock(done, Dock.Right);
        foot.Children.Add(done);
        var clear = Design.ActionPill("Clear", "Clear site style", () => { editor.Clear(); Save(); });
        clear.Margin = new Thickness(0, 0, 8, 0);
        DockPanel.SetDock(clear, Dock.Right);
        foot.Children.Add(clear);
        content.Children.Add(foot);
        timer.Tick += (_, _) => Save();
        editor.TextChanged += (_, _) =>
        {
            timer.Stop();
            timer.Start();
            UpdateButtons();
        };
        editor.Unloaded += (_, _) =>
        {
            timer.Stop();
            if (ReferenceEquals(styleEditor, editor)) styleEditor = null;
            Save();
        };
        UpdateButtons();
        ShowCard(content, width: size.Width);
        editor.Focus();

        void Resize(StylePanelSize proposed)
        {
            if (content.Parent is not Border card) return;
            size = proposed;
            card.Width = size.Width;
            editor.Height = size.Height;
            size.Keep(Prefs);
            app.Dirty();
        }

        void UpdateButtons()
        {
            clear.Visibility = editor.Text.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
            done.IsEnabled = SiteStyles.Valid(editor.Text);
            caption.Text = done.IsEnabled ? "CSS for every page of this site" : "Site styles can contain up to 256 KB of CSS.";
        }

        bool Save()
        {
            timer.Stop();
            if (!SiteStyles.Valid(editor.Text)) return false;
            if (saved == editor.Text) return true;
            saved = editor.Text;
            _ = app.SetSiteStyle(host, saved, profile);
            return true;
        }
    }
}

internal sealed partial class WpfSettings
{
    private void SiteStyleSettings()
    {
        const string title = "Your own style for a site";
        var controls = new StackPanel { Orientation = Orientation.Horizontal };
        var styles = app.Styles.All(browser.Library);
        var toggle = Design.Toggle(title, Prefs.SitesStyles);
        toggle.Click += async (_, _) =>
        {
            Prefs.SitesStyles = toggle.IsChecked == true;
            app.Dirty();
            await app.Restyle();
            if (IsLoaded) Render();
        };
        controls.Children.Add(toggle);
        if (styles.Count > 0)
        {
            var sites = Picker("Sites with a style", styles.Count == 1 ? "1 site" : $"{styles.Count} sites",
                styles.Keys.Order(StringComparer.OrdinalIgnoreCase).Select<string, (string, Action?)>(host =>
                    ($"Remove Style · {host}", () =>
                    {
                        _ = app.SetSiteStyle(host, "", browser.CurrentProfile);
                        Render();
                    })));
            sites.Margin = new Thickness(10, 0, 0, 0);
            controls.Children.Add(sites);
        }
        Row(title, controls);
    }
}
