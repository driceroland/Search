using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    internal void RefreshWebInspectors()
    {
        foreach (var window in windows.ToArray()) window.RefreshWebInspector();
    }
}

internal sealed partial class BrowserWindow
{
    private InspectorView? dockedInspector;
    internal bool InspectorOwnsKeyboard => dockedInspector?.IsKeyboardFocusWithin == true;

    private TabPage? WebInspectorTarget => !closed && Prefs.EnableDeveloperTools && fullScreenPage is null
        ? peek ?? (CurrentMarkdown is null ? ActivePage : null) : null;

    internal bool CanInspectPage(TabPage tab) => WebInspectorTarget == tab && tab.CanInspect;

    internal void ToggleWebInspector()
    {
        if (WebInspectorTarget is not { } target) return;
        if (target.WebInspectorOpen) CloseWebInspector();
        else ShowWebInspector(target);
    }

    internal void ShowWebInspector(TabPage page) => OpenWebInspector(page, InspectorTool.Elements)?.FocusTool();

    internal void ShowWebConsole()
    {
        if (WebInspectorTarget is { } target) OpenWebInspector(target, InspectorTool.Console)?.FocusTool();
    }

    internal void InspectWebElement()
    {
        if (WebInspectorTarget is { } target && OpenWebInspector(target, InspectorTool.Elements) is { } inspector)
            _ = inspector.TogglePick();
    }

    internal bool CancelWebInspectorPick() => dockedInspector?.CancelPick() == true;

    internal bool TryWebInspectorKey(Key key, ModifierKeys modifiers)
    {
        var find = InspectorKeys.Find(InspectorOwnsKeyboard, key switch { Key.F => 'F', Key.G => 'G', _ => '\0' },
            modifiers.HasFlag(ModifierKeys.Control), modifiers.HasFlag(ModifierKeys.Shift),
            (modifiers & (ModifierKeys.Alt | ModifierKeys.Windows)) != 0);
        if (find == InspectorFind.None) return false;
        dockedInspector?.Find(find);
        return true;
    }

    internal bool WebInspectorKeepsKey(Key key, ModifierKeys modifiers) => InspectorOwnsKeyboard &&
        modifiers == ModifierKeys.Control && key is Key.A or Key.C or Key.V or Key.X or Key.Y or Key.Z;

    private InspectorView? OpenWebInspector(TabPage tab, InspectorTool tool)
    {
        if (!CanInspectPage(tab) || tab.OpenWebInspector() is not { } inspector) return null;
        inspector.ShowTool(tool);
        if (dockedInspector != inspector) DockWebInspectorNow();
        return inspector;
    }

    internal void ArrangeWebInspector()
    {
        var target = WebInspectorTarget;
        var next = target?.CanInspect == true ? target.Inspector : null;
        if (dockedInspector != next) dockedInspector?.CancelPick();
        dockedInspector = next;
        if (next is null) return;
        next.Paint(Prefs.Look, Prefs.InspectorChrome, Prefs.InspectorDark);
        DockPanel.SetDock(next, next.Placement switch
        {
            InspectorDock.Bottom => Dock.Bottom,
            InspectorDock.Left => Dock.Left,
            _ => Dock.Right
        });
        page.Children.Add(next);
    }

    private void DockWebInspectorNow()
    {
        if (dockedInspector is { } old) page.Children.Remove(old);
        var hasStage = page.Children.Contains(stageCard);
        if (hasStage) page.Children.Remove(stageCard);
        ArrangeWebInspector();
        if (hasStage) page.Children.Add(stageCard);
    }

    internal void RefreshWebInspector()
    {
        if (!Prefs.EnableDeveloperTools)
        {
            foreach (var target in web.Values) target.ReleaseWebInspector();
            foreach (var target in peekStacks.Values.SelectMany(stack => stack)) target.ReleaseWebInspector();
        }
        else dockedInspector?.Paint(Prefs.Look, Prefs.InspectorChrome, Prefs.InspectorDark);
    }

    internal bool CloseWebInspector()
    {
        var inspector = dockedInspector ?? WebInspectorTarget?.Inspector;
        if (inspector is null) return false;
        var hadFocus = inspector.IsKeyboardFocusWithin;
        inspector.Target.ReleaseWebInspector();
        if (hadFocus && CanInspectPage(inspector.Target)) inspector.Target.FocusPage();
        return true;
    }

    internal void ForgetWebInspector(InspectorView inspector)
    {
        if (dockedInspector != inspector) return;
        page.Children.Remove(inspector);
        dockedInspector = null;
    }

    internal void RedockWebInspector(InspectorView inspector)
    {
        if (dockedInspector == inspector) DockWebInspectorNow();
    }

    internal void InspectWebElement(TabPage tab, long document, int x, int y) =>
        _ = InspectContextElement(tab, document, x, y);

    private async Task InspectContextElement(TabPage tab, long document, int x, int y)
    {
        if (!CanInspectPage(tab) || tab.InspectorDocument != document) return;
        var backend = await tab.InspectorNodeAt(x, y);
        if (tab.InspectorDocument != document) return;
        if (OpenWebInspector(tab, InspectorTool.Elements) is not { } inspector) return;
        inspector.CancelPick();
        if (backend is { } node) await inspector.Reveal(node);
        inspector.FocusTool();
    }
}

internal enum InspectorTool { Elements, Console }

internal sealed partial class InspectorView : Border
{
    private readonly DockPanel body = new();
    private readonly DockPanel header = new() { LastChildFill = false };
    private readonly Thumb grip = new();
    private readonly Border elementsTab;
    private readonly Border consoleTab;
    private readonly Button pick;
    private readonly Button refresh;
    private readonly Button clear;
    private readonly TextBox filter = new();
    private readonly TextBox prompt = new();
    private readonly TextBox details = new() { IsReadOnly = true, TextWrapping = TextWrapping.Wrap, MaxHeight = 120 };
    private readonly TreeView elements = new();
    private readonly ListBox console = new();
    private readonly ObservableCollection<string> messages = [];
    private readonly ICollectionView visibleMessages;
    private readonly DockPanel elementPane = new();
    private readonly DockPanel consolePane = new();
    private InspectorTool tool;
    private double sideExtent = InspectorLayout.DefaultExtent(InspectorDock.Right);
    private double bottomExtent = InspectorLayout.DefaultExtent(InspectorDock.Bottom);
    private bool chromeColors;
    private bool highContrast;
    private bool painted;
    private Look paintedLook;

    internal TabPage Target { get; }
    internal InspectorDock Placement { get; private set; }

    internal InspectorView(BrowserWindow owner, TabPage target, InspectorDock placement)
    {
        Target = target;
        AutomationProperties.SetAutomationId(this, "WebInspector");
        AutomationProperties.SetName(this, "Web Inspector");
        ClipToBounds = true;
        Focusable = false;
        Design.Use(this, BackgroundProperty, "Ground");

        var frame = new DockPanel();
        Child = frame;
        Design.Use(grip, Control.BackgroundProperty, "Hairline");
        var gripSurface = new FrameworkElementFactory(typeof(Border));
        gripSurface.SetValue(BackgroundProperty,
            new Binding(nameof(Control.Background)) { RelativeSource = RelativeSource.TemplatedParent });
        grip.Template = new ControlTemplate(typeof(Thumb)) { VisualTree = gripSurface };
        grip.DragStarted += (_, _) =>
        {
            if (Placement == InspectorDock.Bottom) bottomExtent = ActualHeight;
            else sideExtent = ActualWidth;
        };
        grip.DragDelta += (_, args) =>
        {
            var change = InspectorLayout.Drag(Placement, args.HorizontalChange, args.VerticalChange);
            if (Placement == InspectorDock.Bottom) bottomExtent += change;
            else sideExtent += change;
            InvalidateMeasure();
        };
        frame.Children.Add(grip);
        frame.Children.Add(body);

        void SetDock(InspectorDock dock)
        {
            Placement = dock;
            target.RememberInspectorDock(dock);
            DockPanel.SetDock(grip, dock switch
            {
                InspectorDock.Bottom => Dock.Top,
                InspectorDock.Left => Dock.Right,
                _ => Dock.Left
            });
            grip.Width = dock == InspectorDock.Bottom ? double.NaN : 4;
            grip.Height = dock == InspectorDock.Bottom ? 4 : double.NaN;
            grip.Cursor = dock == InspectorDock.Bottom ? Cursors.SizeNS : Cursors.SizeWE;
            InvalidateMeasure();
            owner.RedockWebInspector(this);
        }

        SetDock(placement);
        DockPanel.SetDock(header, Dock.Top);
        Design.Use(header, Panel.BackgroundProperty, "Frame");
        body.Children.Add(header);
        elementsTab = ToolTab("Elements", InspectorTool.Elements);
        consoleTab = ToolTab("Console", InspectorTool.Console);
        header.Children.Add(elementsTab);
        header.Children.Add(consoleTab);

        var close = Design.Button("×", "Close Web Inspector", () => owner.CloseWebInspector());
        var dockButton = Design.Button(Design.Icon("\uE712"), "Dock Web Inspector", () => { });
        dockButton.ContextMenu = new ContextMenu();
        foreach (var (side, label) in new[] { (InspectorDock.Right, "Dock right"), (InspectorDock.Bottom, "Dock bottom"), (InspectorDock.Left, "Dock left") })
        {
            var entry = new MenuItem { Header = label, IsCheckable = true, Tag = side };
            entry.Click += (_, _) => SetDock(side);
            dockButton.ContextMenu.Items.Add(entry);
        }
        dockButton.Click += (_, _) =>
        {
            foreach (var item in dockButton.ContextMenu.Items.OfType<MenuItem>())
                item.IsChecked = item.Tag is InspectorDock side && side == Placement;
            dockButton.ContextMenu.PlacementTarget = dockButton;
            dockButton.ContextMenu.Placement = PlacementMode.Bottom;
            dockButton.ContextMenu.IsOpen = true;
        };
        DockPanel.SetDock(close, Dock.Right);
        DockPanel.SetDock(dockButton, Dock.Right);
        header.Children.Add(close);
        header.Children.Add(dockButton);

        var actions = new DockPanel { Margin = new Thickness(5, 3, 5, 3) };
        pick = Design.Button(Design.Icon("\uE7C8"), "Pick an element from the page", () => _ = TogglePick());
        refresh = Design.Button(Design.Icon("\uE72C"), "Refresh elements", () => _ = RefreshElements());
        clear = Design.Button("Clear", "Clear console", () => messages.Clear());
        foreach (var button in new[] { pick, refresh, clear }) actions.Children.Add(button);
        SetEntry(filter, "WebInspectorFilter", "Find in Web Inspector");
        actions.Children.Add(filter);
        DockPanel.SetDock(actions, Dock.Top);
        body.Children.Add(actions);

        SetEntry(details, "WebInspectorNode", "Selected element markup");
        details.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        DockPanel.SetDock(details, Dock.Bottom);
        elementPane.Children.Add(details);
        StyleList(elements, "WebInspectorElements", "Elements tree");
        elements.SelectedItemChanged += (_, e) =>
        {
            if (e.NewValue is TreeViewItem { Tag: InspectorNode node }) ShowDetails(node);
        };
        elementPane.Children.Add(elements);

        SetEntry(prompt, "WebInspectorPrompt", "JavaScript expression");
        prompt.KeyDown += (_, args) =>
        {
            if (args.Key != Key.Enter) return;
            args.Handled = true;
            var expression = prompt.Text;
            if (string.IsNullOrWhiteSpace(expression)) return;
            prompt.Clear();
            _ = Evaluate(expression);
        };
        DockPanel.SetDock(prompt, Dock.Bottom);
        consolePane.Children.Add(prompt);
        StyleList(console, "WebInspectorConsole", "Console output");
        console.FontFamily = new FontFamily("Consolas");
        console.SelectionMode = SelectionMode.Extended;
        console.PreviewKeyDown += (_, args) =>
        {
            if (args.Key != Key.C || Keyboard.Modifiers != ModifierKeys.Control || console.SelectedItems.Count == 0) return;
            args.Handled = true;
            try { Clipboard.SetText(string.Join(Environment.NewLine, console.SelectedItems.Cast<string>())); }
            catch (System.Runtime.InteropServices.COMException) { }
        };
        visibleMessages = CollectionViewSource.GetDefaultView(messages);
        visibleMessages.Filter = item => item is string line && line.Contains(filter.Text, StringComparison.OrdinalIgnoreCase);
        filter.TextChanged += (_, _) =>
        {
            visibleMessages.Refresh();
            if (tool == InspectorTool.Elements && filter.Text.Length != 0) Find(InspectorFind.Next, fromStart: true);
        };
        console.ItemsSource = visibleMessages;
        consolePane.Children.Add(console);
        body.Children.Add(elementPane);
        body.Children.Add(consolePane);
        ShowTool(InspectorTool.Elements);
    }

    protected override Size MeasureOverride(Size constraint)
    {
        var bottom = Placement == InspectorDock.Bottom;
        var extent = InspectorLayout.Extent(Placement, bottom ? constraint.Height : constraint.Width,
            bottom ? bottomExtent : sideExtent);
        var measured = base.MeasureOverride(bottom ? new(constraint.Width, extent) : new(extent, constraint.Height));
        return bottom ? new(measured.Width, extent) : new(extent, measured.Height);
    }

    private Border ToolTab(string label, InspectorTool part)
    {
        var button = Design.Button(label, label, () => { ShowTool(part); FocusTool(); });
        return new Border { Child = button, BorderThickness = new Thickness(0, 0, 0, 2) };
    }

    private static void SetEntry(TextBox entry, string id, string label)
    {
        StyleList(entry, id, label);
        entry.Padding = new Thickness(5, 3, 5, 3);
        entry.BorderThickness = new Thickness(1);
        entry.ToolTip = label;
    }

    private static void StyleList(Control list, string id, string label)
    {
        Design.Use(list, Control.BackgroundProperty, "Ground");
        Design.Use(list, Control.ForegroundProperty, "Ink");
        Design.Use(list, Control.BorderBrushProperty, "Hairline");
        AutomationProperties.SetAutomationId(list, id);
        AutomationProperties.SetName(list, label);
    }

    internal void ShowTool(InspectorTool value)
    {
        tool = value;
        var isElements = value == InspectorTool.Elements;
        if (!isElements) CancelPick();
        elementPane.Visibility = pick.Visibility = refresh.Visibility = isElements ? Visibility.Visible : Visibility.Collapsed;
        consolePane.Visibility = clear.Visibility = isElements ? Visibility.Collapsed : Visibility.Visible;
        PaintTabs();
    }

    private void PaintTabs()
    {
        Design.Use(elementsTab, BorderBrushProperty, tool == InspectorTool.Elements ? "InspectorAccent" : "Frame");
        Design.Use(consoleTab, BorderBrushProperty, tool == InspectorTool.Console ? "InspectorAccent" : "Frame");
    }

    internal void Paint(Look look, bool chrome, bool dark)
    {
        var display = dark || Design.IsDark(look) ? Look.Dark : Look.Light;
        var contrast = SystemParameters.HighContrast;
        if (painted && display == paintedLook && chrome == chromeColors && contrast == highContrast) return;
        painted = true;
        paintedLook = display;
        chromeColors = chrome;
        highContrast = contrast;
        Design.Apply(this, display);
        Resources["InspectorAccent"] = SystemColors.HighlightBrush;
        if (chrome && !contrast)
        {
            var dim = display == Look.Dark;
            ColorBrush("Ground", dim ? 0x1f1f1f : 0xffffff);
            ColorBrush("Frame", dim ? 0x262626 : 0xf1f3f4);
            ColorBrush("Ink", dim ? 0xe8eaed : 0x202124);
            ColorBrush("Hairline", dim ? 0x444746 : 0xdadce0);
            ColorBrush("InspectorAccent", dim ? 0xa8c7fa : 0x0b57d0);
        }
        PaintTabs();

        void ColorBrush(string name, int rgb)
        {
            var brush = new SolidColorBrush(Color.FromRgb((byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb));
            brush.Freeze();
            Resources[name] = brush;
        }
    }

    internal void FocusTool() => Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
    {
        if (!IsVisible || dead) return;
        if (tool == InspectorTool.Console) prompt.Focus();
        else elements.Focus();
    });

    internal void Find(InspectorFind find, bool fromStart = false)
    {
        if (find == InspectorFind.Field)
        {
            filter.Focus();
            filter.SelectAll();
            return;
        }
        if (tool == InspectorTool.Console)
        {
            var index = Next(console.SelectedIndex, console.Items.Count);
            if (index < 0) return;
            console.SelectedItems.Clear();
            console.SelectedIndex = index;
            console.ScrollIntoView(console.SelectedItem);
            return;
        }
        var matches = LoadedNodes(elements)
            .Where(item => item.Header is string title && title.Contains(filter.Text, StringComparison.OrdinalIgnoreCase))
            .ToList();
        var hit = Next(matches.FindIndex(item => item.IsSelected), matches.Count);
        if (hit < 0) return;
        var match = matches[hit];
        for (var parent = ItemsControl.ItemsControlFromItemContainer(match); parent is TreeViewItem ancestor;
            parent = ItemsControl.ItemsControlFromItemContainer(ancestor)) ancestor.IsExpanded = true;
        match.IsSelected = true;
        match.BringIntoView();

        int Next(int current, int count) => count == 0 ? -1
            : fromStart || (current < 0 && find != InspectorFind.Previous) ? 0
            : find == InspectorFind.Previous ? (current <= 0 ? count - 1 : current - 1) : (current + 1) % count;
    }

    private static IEnumerable<TreeViewItem> LoadedNodes(ItemsControl root)
    {
        foreach (var item in root.Items.OfType<TreeViewItem>())
        {
            yield return item;
            foreach (var child in LoadedNodes(item)) yield return child;
        }
    }

    private void AddMessage(string line)
    {
        if (messages.Count >= 400) messages.RemoveAt(0);
        if (line.Length > 8192) line = line[..8192] + "…";
        messages.Add(line);
        if (console.IsVisible && visibleMessages.Contains(line)) console.ScrollIntoView(line);
    }
}
