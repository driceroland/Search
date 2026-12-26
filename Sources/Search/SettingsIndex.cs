using System.Windows.Automation;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class WpfSettings
{
    // Section names and ordering follow SettingsIndex.swift. A heading only appears
    // when at least one of its rows passes the current search.
    private sealed record SettingsGroup(string Title, string Icon, bool Advanced);
    private sealed record SettingsDestination(string Page, SettingsGroup Group, string? FirstRow);
    private static readonly object Standalone = new();
    private SettingsGroup? pendingSection;
    private string sectionIcon = "\uE713";
    private string? sectionTitle;
    private bool renderingAdvanced;
    private readonly HashSet<string> expanded = new();
    private SettingsDestination? destination;

    private void AddUpdateSettings()
    {
        var updates = app.Updates;
        var panel = new StackPanel { MaxWidth = 283 };
        var status = Design.Text("", "Muted", 12);
        status.TextWrapping = TextWrapping.Wrap;
        var actions = new WrapPanel();
        panel.Children.Add(status);
        panel.Children.Add(actions);
        void RefreshState()
        {
            var state = updates.State;
            status.Text = state.Message;
            actions.Children.Clear();
            if (!updates.HasProvider || state.IsBusy) return;
            if (state.CanInstall) ActionButton("Install update", () => _ = updates.InstallAsync());
            else if (state.Stage != UpdateStage.Ready) ActionButton("Check for updates", () => _ = updates.CheckAsync());
            if (updates.ShouldShowNotice) ActionButton("Dismiss notice", app.DismissUpdateNotice);
        }
        void ActionButton(string name, Action action)
        {
            var button = Design.Button(Design.Text(name, "Ink", 12), name, action, "Tile");
            button.Margin = new Thickness(0, 4, 4, 0);
            actions.Children.Add(button);
        }
        panel.Loaded += (_, _) => { updates.Changed += RefreshState; RefreshState(); };
        panel.Unloaded += (_, _) => updates.Changed -= RefreshState;
        RefreshState();
        Row("Windows updates", panel);
    }

    private void AddProxySettings()
    {
        var stored = Prefs.Proxy ?? new();
        var mode = stored.Mode;
        var panel = new StackPanel { MaxWidth = 278 };
        var modeLine = new WrapPanel();
        var location = new DockPanel { Margin = new Thickness(0, 5, 0, 2) };
        var host = Design.Entry("Proxy host", stored.Host);
        var port = Design.Entry("Proxy port", stored.Port);
        host.ToolTip = "Hostname or IP address";
        port.ToolTip = "Port";
        port.Width = 69;
        port.MaxLength = 5;
        port.Margin = new Thickness(5, 0, 0, 0);
        DockPanel.SetDock(port, Dock.Right);
        location.Children.Add(port);
        location.Children.Add(host);
        var state = Design.Text("", "Muted", 11.5);
        state.TextWrapping = TextWrapping.Wrap;
        state.Margin = new Thickness(0, 3, 0, 0);
        var apply = Design.Button("Save", "Save proxy settings", () =>
        {
            var candidate = mode == ProxyMode.Off ? new ProxySettingsValue() :
                new ProxySettingsValue(mode, host.Text.Trim(), port.Text.Trim());
            if (candidate.Validation is { } problem) { state.Text = problem; return; }
            Prefs.Proxy = candidate;
            Changed();
            state.Text = "Saved. Exit Search from the tray and reopen it to apply this change.";
        }, "Tile");
        apply.Margin = new Thickness(5, 0, 0, 0);
        void Choose(ProxyMode selected)
        {
            mode = selected;
            var label = selected switch { ProxyMode.Http => "HTTP", ProxyMode.Socks5 => "SOCKS5", _ => "Off" };
            modeLine.Children.Clear();
            modeLine.Children.Add(Picker("Proxy type", label,
                [("Off", () => Choose(ProxyMode.Off)), ("HTTP", () => Choose(ProxyMode.Http)), ("SOCKS5", () => Choose(ProxyMode.Socks5))]));
            modeLine.Children.Add(apply);
            location.Visibility = selected == ProxyMode.Off ? Visibility.Collapsed : Visibility.Visible;
            state.Text = selected == ProxyMode.Off ? "Changes apply after restarting Search." :
                "Enter the server and port. Restart Search to apply. Extensions are paused while this proxy is active.";
        }
        Choose(mode);
        panel.Children.Add(modeLine);
        panel.Children.Add(location);
        panel.Children.Add(state);
        Row("Proxy", panel);
    }

    private void ApplySettingsTheme()
    {
        Design.Apply(this, Prefs.Look);
        var dark = Design.IsDark(Prefs.Look);
        void Tone(string name, byte light, byte dim)
        {
            var value = dark ? dim : light;
            Resources[name] = SystemParameters.HighContrast
                ? (name == "SettingsCaption" ? SystemColors.WindowTextBrush : SystemColors.WindowBrush) :
                new SolidColorBrush(Color.FromRgb(value, value, value));
        }
        Tone("SettingsRail", 0xf8, 0x23);
        Tone("SettingsIcon", 0xef, 0x2d);
        Tone("SettingsCaption", 0x6f, 0x9f);
        Tone("Tile", 0xee, 0x30);
    }

    private void Section(string title, string icon)
    {
        sectionIcon = icon;
        sectionTitle = title;
        pendingSection = new SettingsGroup(title, icon, renderingAdvanced);
    }

    private void BeginSection()
    {
        if (pendingSection is not { } group) return;
        pendingSection = null;
        rows.Children.Add(new FrameworkElement { Tag = group });
    }

    private int AddPageContent(string page, string query)
    {
        RenderCategory(page, query);
        var entries = rows.Children.Cast<FrameworkElement>().ToArray();
        rows.Children.Clear();
        var searching = query.Length != 0;
        var count = 0;
        for (var index = 0; index < entries.Length;)
        {
            var entry = entries[index++];
            if (entry.Tag is not SettingsGroup group)
            {
                if (!searching) contentRows.Children.Add(entry);
                else
                {
                    AddGroup(new SettingsGroup(page, sectionIcon, false), [entry]);
                    count++;
                }
                continue;
            }
            var start = index;
            while (index < entries.Length && entries[index].Tag is not SettingsGroup && entries[index].Tag != Standalone) index++;
            if (index == start) continue;
            var groupRows = entries[start..index];
            count += Math.Max(1, groupRows.Count(row => AutomationProperties.GetAutomationId(row) == "SettingsRow"));
            AddGroup(group, groupRows);
        }
        return count;

        void AddGroup(SettingsGroup group, FrameworkElement[] groupRows)
        {
            var titled = group.Title.Length != 0;
            var tabPanel = page == "Tabs" && group.Advanced && group.Title is TabMarksTitle or TabClickTitle or TabCloseTitle;
            var title = group.Title;
            if (searching) title = titled && page != group.Title ? $"{page}  ›  {group.Title}" : page;
            var caption = Caption(title, group.Icon);
            caption.Margin = new Thickness(2, 0, 0, 8);
            if (!searching && (!titled || tabPanel)) caption.Visibility = Visibility.Collapsed;
            FrameworkElement header = caption;
            if (searching)
            {
                var name = !titled || page == group.Title ? $"Open {page}" : $"Open {page} at {group.Title}";
                var arrow = Symbols.Draw("arrow.right", "SettingsCaption", 9);
                arrow.Margin = new Thickness(6, 0, 0, 0);
                caption.Children.Add(arrow);
                caption.Margin = new Thickness(0);
                var open = Design.Button(caption, name, () =>
                {
                    var first = groupRows.FirstOrDefault(row => AutomationProperties.GetAutomationId(row) == "SettingsRow");
                    destination = new SettingsDestination(page, group, first == null ? null : AutomationProperties.GetName(first));
                    if (group.Advanced) expanded.Add(page);
                    SwitchTo(page);
                });
                open.HorizontalAlignment = HorizontalAlignment.Left;
                open.Padding = new Thickness(1, 0, 2, 0);
                open.MinHeight = 16;
                open.Margin = new Thickness(0, 0, 0, 6);
                header = open;
            }
            var items = new StackPanel();
            foreach (var row in groupRows)
            {
                if (items.Children.Count != 0 && AutomationProperties.GetAutomationId(row) == "SettingsRow")
                {
                    var divider = Design.Line();
                    divider.Margin = new Thickness(0);
                    items.Children.Add(divider);
                }
                items.Children.Add(row);
            }
            var card = SettingsCard(items);
            var block = new StackPanel
            {
                Margin = new Thickness(0, contentRows.Children.Count == 0 || !titled ? 0 : tabPanel && !searching ? 8 : 22, 0, 0),
                Children = { header, card }
            };
            AutomationProperties.SetAutomationId(block, "SettingsGroup");
            AutomationProperties.SetName(block, title);
            contentRows.Children.Add(block);
            if (!searching && destination is { } target && target.Page == page &&
                (target.Group == group || target.Group.Title == page))
            {
                destination = null;
                var row = groupRows.OfType<Grid>().FirstOrDefault(item =>
                    AutomationProperties.GetAutomationId(item) == "SettingsRow" &&
                    AutomationProperties.GetName(item) == target.FirstRow);
                Reveal(row, block, card);
            }
        }
    }

    private static Border SettingsCard(FrameworkElement child)
    {
        var card = new Border
        {
            CornerRadius = new CornerRadius(11), BorderThickness = new Thickness(1), Child = child
        };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        AutomationProperties.SetAutomationId(card, "SettingsCard");
        return card;
    }

    private void Reveal(Grid? row, FrameworkElement block, Border card)
    {
        if (row != null) Design.Use(row, Panel.BackgroundProperty, "Wash");
        FrameworkElement target = row ?? block;
        _ = Dispatcher.BeginInvoke(DispatcherPriority.ContextIdle, () =>
        {
            if (!target.IsVisible) return;
            scroll.ScrollToVerticalOffset(scroll.VerticalOffset + target.TranslatePoint(new Point(), scroll).Y -
                (scroll.ViewportHeight - target.ActualHeight) / 2);
            // Return keyboard navigation to the destination after the result button goes away.
            if (!target.MoveFocus(new TraversalRequest(FocusNavigationDirection.First))) scroll.Focus();
        });
        if (row == null) return;
        var clip = (FrameworkElement)card.Child;
        clip.SizeChanged += (_, e) => clip.Clip = new RectangleGeometry(new Rect(e.NewSize), 10, 10);
        var glow = new DispatcherTimer(DispatcherPriority.Background, Dispatcher) { Interval = TimeSpan.FromSeconds(1.4) };
        glow.Tick += (_, _) => { glow.Stop(); row.ClearValue(Panel.BackgroundProperty); };
        glow.Start();
    }

    private static StackPanel Caption(string title, string glyph)
    {
        var line = new StackPanel { Orientation = Orientation.Horizontal };
        var icon = Symbols.Draw(glyph, "SettingsCaption", 10.5);
        icon.Margin = new Thickness(0, 0, 6, 0);
        line.Children.Add(icon);
        var label = Design.Text(title.ToUpperInvariant(), "SettingsCaption", 10.5);
        label.FontWeight = FontWeights.SemiBold;
        AutomationProperties.SetHeadingLevel(label, AutomationHeadingLevel.Level2);
        line.Children.Add(label);
        return line;
    }

    private void Advanced(string page, string query, Action render)
    {
        var start = rows.Children.Count;
        renderingAdvanced = true;
        render();
        renderingAdvanced = false;
        if (query.Length != 0) return;
        var count = rows.Children.Count - start - rows.Children.Cast<FrameworkElement>().Skip(start)
            .Count(item => item.Tag is SettingsGroup);
        if (count == 0) return;
        var open = expanded.Contains(page);
        if (!open) rows.Children.RemoveRange(start, rows.Children.Count - start);
        var line = Caption("Advanced", open ? "chevron.down" : "chevron.right");
        var number = Design.Text(count.ToString(System.Globalization.CultureInfo.CurrentCulture), "Muted", 10);
        number.Margin = new Thickness(6, 0, 0, 0);
        line.Children.Add(number);
        var button = Design.Button(line, "Advanced " + page + " settings", () =>
        {
            if (!expanded.Remove(page)) expanded.Add(page);
            Render();
            advancedDisclosure?.Focus();
        });
        button.HorizontalAlignment = HorizontalAlignment.Left;
        button.Padding = new Thickness(2, 0, 5, 0);
        button.MinHeight = 16;
        AutomationProperties.SetItemStatus(button, open ? "Expanded" : "Collapsed");
        advancedDisclosure = button;
        rows.Children.Insert(start, new ContentPresenter { Tag = Standalone, Content = button,
            Margin = new Thickness(0, 22, 0, 0) });
    }

    private Button? advancedDisclosure;

    private sealed record ShortcutRecording(BrowserWindow.Shortcut Command, Button Button, TextBlock Label);
    private ShortcutRecording? shortcutRecording;
    private (Key Key, ModifierKeys Modifiers)? shortcutCandidate;
    private string shortcutQuery = "";
    private TextBox? shortcutHunt;
    private readonly Dictionary<string, Button> shortcutButtons = new();
    private static readonly string[] ShortcutMenus = ["Search", "File", "Edit", "View", "Tabs", "Spaces", "Profiles", "Bookmarks", "History"];

    private void AddShortcutEditor(string query, Func<string, bool> found)
    {
        var severalProfiles = app.LinkSpaces().Select(space => App.ProfileName(space.Profile)).Distinct().Skip(1).Any();
        var commands = browser.Shortcuts.Where(command =>
            (Prefs.UsesSpaces || !command.Id.StartsWith("spaces.", StringComparison.Ordinal)) &&
            (severalProfiles || !command.Id.StartsWith("profiles.", StringComparison.Ordinal))).ToArray();
        shortcutButtons.Clear();
        if (query.Length != 0)
        {
            foreach (var binding in ModernKeys.Bindings(Prefs.SingleKeyNavigation))
                if (found("Single-key navigation " + binding.Title + " " + string.Join(" ", binding.Keys)))
                    Row(binding.Title, FixedShortcut(string.Join(" or ", binding.Keys)));
            foreach (var command in commands)
                if (found(command.Title + " shortcut " + command.Default) || MatchesShortcutSearch(ShortcutValue(command), query))
                    Row(command.Title, ShortcutButton(command));
            if (found("Tab 1 to 9 pick tabs with numbers") || MatchesTabNumberSearch(query))
                Row("Tab 1 to 9", FixedShortcut(TabNumberLabel));
            return;
        }

        var editor = new StackPanel { Tag = Standalone, Margin = new Thickness(0, 12, 0, 0) };
        var results = new StackPanel();
        var hunt = Design.Entry("Search commands or keys", shortcutQuery);
        shortcutHunt = hunt;
        hunt.MinHeight = 32;
        hunt.BorderThickness = new Thickness(0);
        hunt.Padding = new Thickness(30, 0, 32, 0);
        hunt.Background = Brushes.Transparent;
        var field = new Grid();
        var magnifier = Symbols.Draw("magnifyingglass", "Muted", 11);
        magnifier.HorizontalAlignment = HorizontalAlignment.Left;
        magnifier.Margin = new Thickness(12, 0, 0, 0);
        magnifier.IsHitTestVisible = false;
        var placeholder = Design.Text("Search commands or keys", "Muted", 13);
        placeholder.Margin = new Thickness(30, 0, 0, 0);
        placeholder.IsHitTestVisible = false;
        var clear = Design.Button(Symbols.Draw("xmark.circle.fill", "Muted", 11), "Clear shortcut search", () =>
        {
            hunt.Clear();
            hunt.Focus();
        });
        clear.MinHeight = 0;
        clear.Padding = new Thickness(4);
        clear.Margin = new Thickness(0, 0, 7, 0);
        clear.HorizontalAlignment = HorizontalAlignment.Right;
        clear.VerticalAlignment = VerticalAlignment.Center;
        field.Children.Add(hunt);
        field.Children.Add(magnifier);
        field.Children.Add(placeholder);
        field.Children.Add(clear);
        var searchFrame = new Border { CornerRadius = new CornerRadius(10), Child = field };
        Design.Use(searchFrame, Border.BackgroundProperty, "Wash");
        editor.Children.Add(searchFrame);
        editor.Children.Add(results);
        rows.Children.Add(editor);
        hunt.TextChanged += (_, _) => Fill();
        Fill();

        void Fill()
        {
            StopShortcutRecording();
            shortcutQuery = hunt.Text;
            var filter = hunt.Text.Trim();
            placeholder.Visibility = hunt.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
            clear.Visibility = hunt.Text.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
            results.Children.Clear();
            shortcutButtons.Clear();
            var bindings = ModernKeys.Bindings(Prefs.SingleKeyNavigation).Where(binding => filter.Length == 0 ||
                binding.Title.Contains(filter, StringComparison.OrdinalIgnoreCase) ||
                binding.Keys.Any(key => key.Contains(filter, StringComparison.OrdinalIgnoreCase))).ToArray();
            if (bindings.Length != 0)
                AddMenu("Added single-key shortcuts", bindings.Select(binding =>
                    ShortcutLine(binding.Title, FixedShortcut(string.Join(" or ", binding.Keys)))));
            foreach (var menu in ShortcutMenus)
            {
                var matching = commands.Where(command => ShortcutMenu(command.Id) == menu && (filter.Length == 0 ||
                    command.Title.Contains(filter, StringComparison.OrdinalIgnoreCase) ||
                    menu.Contains(filter, StringComparison.OrdinalIgnoreCase) || MatchesShortcutSearch(ShortcutValue(command), filter)));
                var lines = matching.Select(command => ShortcutLine(command.Title, ShortcutButton(command))).ToList();
                if (menu == "Tabs" && (filter.Length == 0 || MatchesTabNumberSearch(filter) ||
                    "Tab 1 to 9 numbers".Contains(filter, StringComparison.OrdinalIgnoreCase)))
                {
                    var detail = Prefs.UsesSpaces ? "The ninth is the last. Change how numbers switch tabs and spaces in Spaces & Pins."
                        : "The ninth is the last. You can use numbers to switch spaces once spaces are on.";
                    lines.Add(ShortcutLine("Tab 1 to 9", FixedShortcut(TabNumberLabel), detail));
                }
                if (lines.Count != 0) AddMenu(menu, lines);
            }
            if (results.Children.Count == 0)
            {
                var empty = Design.Text("No command called that, or on that key", "Muted");
                empty.Margin = new Thickness(14, 11, 14, 11);
                empty.TextWrapping = TextWrapping.Wrap;
                var card = SettingsCard(empty);
                card.Margin = new Thickness(0, 18, 0, 0);
                results.Children.Add(card);
            }
            if (filter.Length != 0 || Prefs.Shortcuts.Count == 0 && Prefs.PeekModifier == LinkPeekKey.Shift) return;
            var reset = Design.Button(Design.Text("Reset All to Defaults", "Ink", 11.5), "Reset all keyboard shortcuts", () =>
            {
                Prefs.Shortcuts.Clear();
                Prefs.PeekModifier = LinkPeekKey.Shift;
                Changed();
                Render();
                FocusSearch();
            });
            reset.MinHeight = 24;
            reset.Tag = new CornerRadius(12);
            reset.Padding = new Thickness(9, 2, 9, 2);
            reset.HorizontalAlignment = HorizontalAlignment.Left;
            reset.Margin = new Thickness(0, 18, 0, 0);
            Design.Use(reset, Control.BorderBrushProperty, "Hairline");
            results.Children.Add(reset);
        }

        void AddMenu(string title, IEnumerable<FrameworkElement> lines)
        {
            var caption = Design.Text(title, "Muted", 11.5);
            caption.Margin = new Thickness(2, 18, 0, 6);
            caption.FontWeight = FontWeights.Medium;
            AutomationProperties.SetHeadingLevel(caption, AutomationHeadingLevel.Level3);
            results.Children.Add(caption);
            var list = new StackPanel();
            foreach (var line in lines)
            {
                if (list.Children.Count > 0)
                {
                    var divider = Design.Line();
                    divider.Margin = new Thickness(0);
                    list.Children.Add(divider);
                }
                list.Children.Add(line);
            }
            results.Children.Add(SettingsCard(list));
        }
    }

    private static FrameworkElement ShortcutLine(string title, FrameworkElement key, string? detail = null)
    {
        var line = new Grid { Margin = new Thickness(13, 11, 13, 11) };
        line.ColumnDefinitions.Add(new ColumnDefinition());
        line.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var text = Design.Text(title, "Ink", 13);
        text.TextWrapping = TextWrapping.Wrap;
        var words = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Children = { text } };
        if (detail != null)
        {
            var note = Design.Text(detail, "Muted", 11.5);
            note.TextWrapping = TextWrapping.Wrap;
            note.Margin = new Thickness(0, 3, 0, 0);
            words.Children.Add(note);
        }
        Grid.SetColumn(key, 1);
        key.Margin = new Thickness(12, 0, 0, 0);
        key.VerticalAlignment = VerticalAlignment.Center;
        line.Children.Add(words);
        line.Children.Add(key);
        return line;
    }

    private static Border FixedShortcut(string name)
    {
        var label = Design.Text(name, "Muted", 12);
        label.HorizontalAlignment = HorizontalAlignment.Center;
        var key = new Border
        {
            Child = label, MinWidth = 64, MinHeight = 24, CornerRadius = new CornerRadius(7),
            BorderThickness = new Thickness(1), Padding = new Thickness(10, 0, 10, 0)
        };
        Design.Use(key, Border.BorderBrushProperty, "Hairline");
        return key;
    }

    private Button ShortcutButton(BrowserWindow.Shortcut command)
    {
        var value = ShortcutValue(command);
        var changed = Prefs.Shortcuts.ContainsKey(command.Id);
        var label = Design.Text(value.Length == 0 ? "None" : value, value.Length == 0 ? "Muted" : "Ink", 12);
        if (changed) label.FontWeight = FontWeights.SemiBold;
        Button? button = null;
        button = Design.Button(label, command.Title + " shortcut", () =>
        {
            if (shortcutRecording?.Button == button) { StopShortcutRecording(); return; }
            StopShortcutRecording();
            shortcutRecording = new ShortcutRecording(command, button!, label);
            button!.Focus();
            ShortcutPrompt("Type a shortcut");
        }, "Ground");
        button.Tag = new CornerRadius(7);
        button.MinWidth = 64;
        button.MinHeight = 24;
        button.Padding = new Thickness(9, 0, 9, 0);
        button.ToolTip = "Click, then press the new shortcut. Escape cancels. Backspace clears.";
        AutomationProperties.SetItemStatus(button, label.Text);
        AutomationProperties.SetAutomationId(button, "ShortcutKey");
        Design.Use(button, Control.BorderBrushProperty, "Hairline");
        button.LostKeyboardFocus += (_, _) =>
        {
            if (shortcutRecording?.Button == button) StopShortcutRecording();
        };
        var menu = new ContextMenu();
        var remove = new MenuItem { Header = "Clear Shortcut", IsEnabled = value.Length != 0 };
        var reset = new MenuItem { Header = "Reset to Default", IsEnabled = changed };
        remove.Click += (_, _) => SaveShortcut(command, Key.None, ModifierKeys.None, "");
        reset.Click += (_, _) => SaveShortcut(command, command.Key, command.Modifiers, command.Default);
        menu.Opened += (_, _) =>
        {
            menu.Background = (Brush)FindResource("Ground");
            menu.Foreground = (Brush)FindResource("Ink");
            menu.BorderBrush = (Brush)FindResource("Hairline");
        };
        menu.Items.Add(remove);
        menu.Items.Add(reset);
        button.ContextMenu = menu;
        shortcutButtons[command.Id] = button;
        return button;
    }

    internal bool RecordShortcut(Key key, ModifierKeys modifiers, bool isRepeat = false)
    {
        if (shortcutRecording is not { } recording) return false;
        if (isRepeat || key is Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt or
            Key.LeftShift or Key.RightShift or Key.LWin or Key.RWin) return true;
        if (key == Key.Escape && modifiers == ModifierKeys.None) StopShortcutRecording();
        else if (key is Key.Back or Key.Delete && modifiers == ModifierKeys.None)
            SaveShortcut(recording.Command, Key.None, ModifierKeys.None, "");
        else if (key is >= Key.D1 and <= Key.D9 && modifiers == TabNumberModifiers)
            ShortcutPrompt("Picks a tab by number");
        else if (App.IsStopAgentKey(key, modifiers) ||
            (key, modifiers) is (Key.Left or Key.Right or Key.F4, ModifierKeys.Alt))
            ShortcutPrompt("That shortcut is reserved");
        else if (FormatShortcut(key, modifiers) is not { } gesture)
            ShortcutPrompt("Add Ctrl or Alt");
        else
        {
            var other = browser.ShortcutOwner(key, modifiers, recording.Command.Id);
            if (other != null && shortcutCandidate != (key, modifiers))
            {
                ShortcutPrompt($"Used by {other.Title}. Press again.");
                shortcutCandidate = (key, modifiers);
            }
            else SaveShortcut(recording.Command, key, modifiers, gesture);
        }
        return true;
    }

    private bool RecordShortcut(KeyEventArgs args)
    {
        var key = args.Key == Key.System ? args.SystemKey : args.Key;
        if (!RecordShortcut(key, Keyboard.Modifiers, args.IsRepeat)) return false;
        args.Handled = true;
        return true;
    }

    private void ShortcutPrompt(string text)
    {
        if (shortcutRecording is not { } recording) return;
        shortcutCandidate = null;
        recording.Label.Text = text;
        AutomationProperties.SetItemStatus(recording.Button, text);
        Design.Use(recording.Button, Control.BackgroundProperty, "Wash");
    }

    private void StopShortcutRecording()
    {
        if (shortcutRecording is not { } recording) return;
        shortcutRecording = null;
        shortcutCandidate = null;
        var value = ShortcutValue(recording.Command);
        recording.Label.Text = value.Length == 0 ? "None" : value;
        AutomationProperties.SetItemStatus(recording.Button, recording.Label.Text);
        Design.Use(recording.Button, Control.BackgroundProperty, "Ground");
    }

    private void SaveShortcut(BrowserWindow.Shortcut command, Key key, ModifierKeys modifiers, string value)
    {
        StopShortcutRecording();
        var other = key == Key.None ? null : browser.ShortcutOwner(key, modifiers, command.Id);
        if (other != null) Prefs.Shortcuts[other.Id] = "";
        if ((key, modifiers) == (command.Key, command.Modifiers)) Prefs.Shortcuts.Remove(command.Id);
        else Prefs.Shortcuts[command.Id] = value;
        Changed();
        Render();
        if (other != null) message.Text = $"{value} moved from {other.Title}.";
        if (shortcutButtons.TryGetValue(command.Id, out var button)) button.Focus();
    }

    private string ShortcutValue(BrowserWindow.Shortcut command) => Prefs.Shortcuts.GetValueOrDefault(command.Id, command.Default);
    private ModifierKeys TabNumberModifiers => Prefs.UsesSpaces && Prefs.SpacesOnControl
        ? ModifierKeys.Control | ModifierKeys.Alt : ModifierKeys.Control;
    private string TabNumberLabel => (TabNumberModifiers == ModifierKeys.Control ? "Ctrl" : "Ctrl+Alt") + "+1–9";
    private bool MatchesTabNumberSearch(string query) => MatchesShortcutSearch(TabNumberLabel, query) ||
        Enumerable.Range(1, 9).Any(number => MatchesShortcutSearch(TabNumberLabel.Replace("1–9", number.ToString(
            System.Globalization.CultureInfo.InvariantCulture), StringComparison.Ordinal), query));

    private static bool MatchesShortcutSearch(string value, string query) => value.Contains(
        string.Concat(query.Where(c => !char.IsWhiteSpace(c))), StringComparison.OrdinalIgnoreCase);

    private static string? FormatShortcut(Key key, ModifierKeys modifiers)
    {
        if (key == Key.None || modifiers.HasFlag(ModifierKeys.Windows)) return null;
        try { return new KeyGestureConverter().ConvertToInvariantString(new KeyGesture(key, modifiers)); }
        catch (Exception problem) when (problem is ArgumentException or NotSupportedException) { return null; }
    }

    private static string ShortcutMenu(string id) => id.Split('.')[0] switch
    {
        "quit" or "preferences" or "passwords" or "extensions" or "help" => "Search",
        "window" or "closeWindow" or "private" or "openFile" or "print" => "File",
        "edit" or "copy" or "paste" or "find" => "Edit",
        "view" or "back" or "forward" or "reload" or "reloadOrigin" or "layout" or "sidebar" or "site" or
            "reader" or "pip" or "hide" or "hidden" or "fullscreen" or "developer" or "zoomIn" or
            "zoomOut" or "zoomReset" => "View",
        "spaces" => "Spaces",
        "profiles" => "Profiles",
        "bookmark" or "bookmarks" => "Bookmarks",
        "history" or "download" or "toggleDownloadsPanel" => "History",
        _ => "Tabs"
    };

    private void AddButtonSettings(Func<string, bool> found)
    {
        Section("Buttons", "sidebar.left");
        Ticks("helm.shown", "Back, forward and reload", "navigation toolbar minimal hide show button clean",
            ("Back", Prefs.ShowBack, value => Prefs.ShowBack = value),
            ("Forward", Prefs.ShowForward, value => Prefs.ShowForward = value),
            ("Reload", Prefs.ShowReload, value => Prefs.ShowReload = value));
        Ticks("foot.shown", "Buttons under the column", "toolbar footer bottom hide show plus puzzle customize minimal clean",
            ("New tab", !Prefs.HideNewTabButton, value => Prefs.HideNewTabButton = !value),
            ("Extensions", !Prefs.HideExtensionsButton, value => Prefs.HideExtensionsButton = !value),
            ("Bookmarks", !Prefs.HideBookmarksButton, value => Prefs.HideBookmarksButton = !value),
            ("Profile", !Prefs.HideProfileButton, value => Prefs.HideProfileButton = !value));

        void Ticks(string id, string name, string words, params (string Title, bool On, Action<bool> Set)[] choices)
        {
            if (!found($"{id} buttons.shown {name} {words} {string.Join(" ", choices.Select(item => item.Title))}")) return;
            var panel = new WrapPanel { Margin = new Thickness(0, 0, -14, 0) };
            AutomationProperties.SetAutomationId(panel, id);
            foreach (var choice in choices)
            {
                var check = Design.Tick(choice.Title, choice.On, 12.5);
                check.Margin = new Thickness(0, 2, 14, 2);
                check.Click += (_, _) => { choice.Set(check.IsChecked == true); Changed(); if (id == "helm.shown") Render(); };
                panel.Children.Add(check);
            }
            Row(name, panel, wide: true);
        }
    }

    private const string TabCloseTitle = "What Ctrl+W closes";
    private const string TabMarksTitle = "Tab titles and indicators";
    private const string TabClickTitle = "Clicks on and beside the tabs";
    private const string TabSleepTitle = "Sleep tabs you aren't using";
    private const string SelfSavingSleepTitle = "Sleep pages that save by themselves, like Google Docs";

    private sealed record TabSettingLine(string Key, string Title, bool Value, Action<bool> Set,
        string Words, string? Needs = null);

    private void AddTabCloseSettings(string query, Func<string, bool> found)
    {
        AddTabPanel("tabs.closeShortcut", TabCloseTitle, query, found,
        [
            new("tabs.closeGroupedTabs", "Ctrl+W closes grouped tabs in one press", Prefs.CloseGroupedTabs,
                value => Prefs.CloseGroupedTabs = value, "tab groups close put away grey"),
            new("tabs.keepWindow", "Keep the window when its last tab closes", Prefs.KeepWindowOpen,
                value => { Prefs.KeepWindowOpen = value; Render(); }, "keep window Ctrl+W"),
            new("tabs.closeWindowWithPage", "Close the window with its last page", Prefs.CloseWindowWithPage,
                value => { Prefs.CloseWindowWithPage = value; Render(); }, "last tab close window Ctrl+W safari chrome"),
            new("tabs.closeUnderField", "Ctrl+W closes the tab under the address field", Prefs.CloseUnderField,
                value => Prefs.CloseUnderField = value, "Ctrl+L address field close tab safari chrome")
        ]);
    }

    private void AddTabMarks(string query, Func<string, bool> found)
    {
        var shortcutTitle = Prefs.UsesSpaces && Prefs.SpacesOnControl
            ? "Show tab numbers while Ctrl+Alt is held" : "Show tab numbers while Ctrl is held";
        var lines = new List<TabSettingLine>
        {
            new("tabs.sleep.dim", "Dim sleeping tabs", Prefs.DimSleepingTabs,
                value => Prefs.DimSleepingTabs = value, "sleep fade inactive suspend"),
            new("tabs.sleep.dimWaitingPins", "Dim pins not opened since launch", Prefs.DimWaitingPins,
                value => Prefs.DimWaitingPins = value, "pinned dim fade launch loaded unloaded sleep"),
            new("tabs.keepAwakeRing", "Ring kept-awake tabs in their icon’s colours", Prefs.RingsKeptAwakeTabs,
                value => Prefs.RingsKeptAwakeTabs = value, "ring keep this site awake favicon color pins border outline sleep standby"),
            new("pins.colours", "Pinned squares in colour", Prefs.PinColours,
                value => Prefs.PinColours = value, "arc favourites favorites ring border outline color dim fade grey gray sleeping favicon"),
            new("tabs.memory", "Show tab memory on hover", Prefs.ShowsTabMemory,
                value => Prefs.ShowsTabMemory = value, "ram process memory usage working set hover"),
            new("tabs.shortcuts", shortcutTitle, Prefs.ShowsTabShortcuts,
                value => Prefs.ShowsTabShortcuts = value, "shortcut hints numbers space numbers control"),
            new("tabs.groupColourBelow", "Show group color below the last tab", Prefs.ShowGroupColourBelowTabs,
                value => Prefs.ShowGroupColourBelowTabs = value, "tab groups colour padding inset bottom spacing"),
            new("tabs.pullRequestStatus", "Show GitHub pull request status on tabs", Prefs.ShowsPullRequestStatus,
                value => Prefs.ShowsPullRequestStatus = value, "PR open merged draft closed")
        };
        if (TidyTitles.Available)
            lines.Add(new("tabs.tidy", "Tidy tab titles", Prefs.TidiesTitles, value => Prefs.TidiesTitles = value,
                "shorten clean page titles local arc"));
        AddTabPanel("tabs.marks", TabMarksTitle, query, found, lines);
    }

    private void AddTabClickSettings(string query, Func<string, bool> found)
    {
        AddTabPanel("tabs.click", TabClickTitle, query, found,
        [
            new("tabs.copySelectedAddresses", "Copy selected tab addresses", Prefs.CopySelectedAddresses,
                value => Prefs.CopySelectedAddresses = value, "clipboard copy links multiple tabs Ctrl+Shift+C"),
            new("tabs.clickKeepsName", "Clicking the tab you're on keeps its name", Prefs.ClickKeepsName,
                value => Prefs.ClickKeepsName = value, "tab name title edit address url sidebar rename arc",
                Prefs.AlwaysShowAddress && !Prefs.IconColumn ? null : "Only with the address bar always shown and tab titles visible"),
            new("tabs.clickRenames", "Double click to rename", Prefs.ClickRenames,
                value => Prefs.ClickRenames = value, "name title tab name double-click",
                Prefs.IconColumn ? "Only with titles in the column or tabs across the top" : null),
            new("tabs.doubleClickTitleBar", "Double-click beside the tabs acts as the title bar", Prefs.DoubleClickTitleBar,
                value => Prefs.DoubleClickTitleBar = value, "double click titlebar maximize empty space new tab"),
            new("tabs.clearKeepsFront", "Clear keeps the tab you're on", Prefs.ClearKeepsFront,
                value => Prefs.ClearKeepsFront = value, "close tabs keep active tab loose arc zen")
        ]);
    }

    private void AddTabPanel(string key, string title, string query, Func<string, bool> found, IReadOnlyList<TabSettingLine> lines)
    {
        var (icon, detail) = RowPresentation(title);
        Section(title, icon);
        var showPanel = query.Length == 0 || found($"{title} {detail} {key}");
        if (showPanel)
        {
            var panel = new StackPanel();
            AutomationProperties.SetAutomationId(panel, key);
            foreach (var line in lines.Where(line => line.Needs == null)) panel.Children.Add(TabLine(line));
            Row(title, panel, wide: true);
        }
        if (query.Length == 0) return;
        foreach (var line in lines)
        {
            var (symbol, summary) = RowPresentation(line.Title);
            if ((showPanel && line.Needs == null) || !found($"{line.Title} {summary} {line.Key} {line.Words}")) continue;
            Row(line.Title, TabLineToggle(line), presentation: (symbol, line.Needs ?? summary));
        }
    }

    private FrameworkElement TabLine(TabSettingLine line)
    {
        var (_, detail) = RowPresentation(line.Title);
        var label = Design.Text(line.Title, "Ink", 12);
        label.TextWrapping = TextWrapping.Wrap;
        var control = TabLineToggle(line);
        control.Margin = new Thickness(10, 0, 0, 0);
        DockPanel.SetDock(control, Dock.Right);
        var panel = new DockPanel { MinHeight = 18, Margin = new Thickness(0, 0, 0, 8), ToolTip = detail };
        panel.Children.Add(control);
        panel.Children.Add(label);
        return panel;
    }

    private CheckBox TabLineToggle(TabSettingLine line)
    {
        var toggle = Design.Toggle(line.Title, line.Value);
        toggle.IsEnabled = line.Needs == null;
        AutomationProperties.SetAutomationId(toggle, line.Key);
        AutomationProperties.SetHelpText(toggle, line.Needs ?? RowPresentation(line.Title).Detail ?? "");
        toggle.Click += (_, _) => { line.Set(toggle.IsChecked == true); Changed(); };
        return toggle;
    }

    private (string Symbol, string? Detail) RowPresentation(string name) => name switch
    {
        "Open links from other apps" => ("\uE774", DefaultBrowser.IsBrowserDefault
            ? "Search is the default browser on this PC" : "Choose Search for web links in Windows"),
        "Email links open in" => ("\uE715", "Write mail in an app or a browser tab"),
        "Make Search open email links" => ("\uE8A7", "Choose the handler for mailto links in Windows"),
        "Bring things over" => ("\uE896", "Import bookmarks, history, spaces and settings"),
        "Download folder" => ("\uE8B7", Prefs.DownloadFolder.Length == 0 ? "Your Windows Downloads folder" : Prefs.DownloadFolder),
        "Ask where to save each download" => ("\uE8E5", "Choose a location each time you save a file"),
        "Show screenshots in Downloads" => ("\uE722", null),
        "Show download speed" => ("\uEC4A", null),
        "Restore windows and tabs at launch" => ("\uE81C", "Reopen your previous session when Search starts"),
        "Start Search in the notification area" => ("\uE7F4", "Keep Search in the tray until you open a window"),
        "Sync devices through a folder" => ("\uE753", "Choose a trusted folder. Devices with access can read and change bookmarks, spaces, pins and synced settings."),
        "Proxy" => ("\uE774", "Use an HTTP or SOCKS5 server for Search. Restart to apply changes."),
        "Reduce animations" => ("\uE916", "Limit motion when moving between views"),
        "Fade scroll bars when scrolling stops" => ("\uE8CB", null),
        "Snappier space switches" => ("\uE8AB", "Shorten the slide between spaces"),
        "Animate downloads" => ("\uE896", null),
        "Back, forward and reload on the left" => ("\uE72B", null),
        "Shorter tab bar" => ("\uE8FD", null),
        "Appearance" => ("circle.lefthalf.filled", "Light, dark, or whatever Windows is doing. Pages follow it too"),
        "Darken pages that stay light" => ("\uE708", "Pages with no dark look of their own are darkened too"),
        "Hide the column until the pointer reaches the edge" => ("\uE8A1", "The page takes the whole window until you move to the edge"),
        "Loading line along the page's top" => ("\uE7C3", "A thin line shows how far the page has loaded"),
        "Set Up Like Arc" => ("wand.and.stars", "Tabs on the left, spaces, pinned rows, and Arc's habits, like closing tabs after 12 hours"),
        "Bring Arc's spaces and pins over" => ("square.and.arrow.down", "Import your spaces, pinned tabs and folders from Arc"),
        "Spaces" => ("square.3.layers.3d", "Separate sets of tabs, switched with " + (Prefs.SpacesOnControl ? "Ctrl+1–9" : "Ctrl+Alt+1–9") + " or a swipe"),
        "Send links to a space" => ("\uE71C", "Links to sites you choose open in their space, with its sign-ins"),
        "Pins keep their site" => ("\uE718", "Links elsewhere open over the pin, and Ctrl+W takes it back home"),
        "Save power in Energy Saver" => ("\uE945", null),
        "Chrome's colors in the Web Inspector" => ("\uE790", "Use the DevTools palette for the toolbar and code"),
        "Keep the Web Inspector dark" => ("\uE708", "Keep the tools dark even while Search is light"),
        "Tabs" => ("sidebar.left", "Across the top of the window, down a side as a column, or as icons only"),
        "The page as a card" => ("\uE7C3", "A little room around the page, or right to the edge"),
        "Window buttons beside the tabs in full screen" => ("\uE740", "Keep the traffic lights beside your tabs"),
        "Menu bar over the page in full screen" => ("\uE737", "Keep the page still when you reveal the menu at the top"),
        "Correct spelling as you type" => ("\uE8C1", "Allow corrections where both Windows and the site support them"),
        "Show inline predictions" => ("\uE765", "Windows manages suggestions above the cursor on supported keyboards"),
        "Offer codes from Messages" => ("key", "Right-click a verification field on an HTTPS page to paste a code copied from Phone Link or Messages"),
        "Let coding agents use Search" => ("terminal", "For this session only. Review each site and choose what text to share in an isolated window"),
        "Suggest strong passwords" => ("\uE192", "Right-click an empty new-password field on a secure sign-up form"),
        "Allow local test plans" => ("\uE943", "Review each JSON plan before running it on isolated built-in test pages"),
        "Windows updates" => ("\uE895", "Search " + WindowsUpdater.RunningVersion),
        "Show the bookmarks bar" => ("bookmark", "Your bookmarks in a row above the page"),
        "Show the bookmarks bar in the sidebar" => ("sidebar.left", "At the top of the sidebar in every space, with folders opening inline"),
        "Show icons only on the bookmarks bar" => ("bookmark", "Each bookmark as its site's icon, its name on hover"),
        "Show the bookmarks bar only on new tabs" => ("square.on.square", "Hide the bar while a page is open"),
        "Cache" => ("\uE7F1", "Only the saved copies of pages' pictures and files"),
        "Sidebar button" => ("\uE700", null),
        "Roomier tabs" => ("\uE8BB", null),
        "Tabs show" => ("\uE774", "A letter or the site's icon"),
        "Address bar position" => ("\uE8D2", null),
        "Address width" => ("\uE8D2", null),
        "The floating video" => ("\uE714", null),
        TabMarksTitle => ("\uE8EF", "Sleeping tabs, shortcut numbers, memory on hover, tidy titles and GitHub pull requests"),
        TabClickTitle => ("\uE962", "Rename tabs, copy selected addresses, or maximize from beside the tabs"),
        TabSleepTitle => ("\uE708", "A resting tab lets its page go and comes back where you left it"),
        SelfSavingSleepTitle => ("\uE8A5", "Docs, Sheets and Slides can sleep even with something typed in them"),
        "Dim sleeping tabs" => ("\uE708", "A resting tab's title and icon fade until you go to it"),
        "Dim pins not opened since launch" => ("\uE77A", "A pin holding no page yet fades until you open it"),
        "Ring kept-awake tabs in their icon’s colours" => ("\uE706", "A ring in the site's icon colours marks a tab kept awake while it holds its page"),
        "Pinned squares in colour" => ("\uE790", "Sleeping squares keep their colour, and the one you're on has a border in its icon's colours"),
        "Show tab memory on hover" => ("\uE950", "After a second, the WebView2 renderer's memory replaces the tab title. A sleeping or empty tab keeps its title."),
        "Show tab numbers while Ctrl is held" => ("\uE8EF", "See which tab each Ctrl+1–9 selects"),
        "Show tab numbers while Ctrl+Alt is held" => ("\uE8EF", "See which tab each Ctrl+Alt+1–9 selects"),
        "Show group color below the last tab" => ("sidebar.left", "In the sidebar, leave as much colour below the last tab as beside it"),
        "Show GitHub pull request status on tabs" => ("\uE8A0", "An icon beside the title for open, draft, merged or closed pull requests"),
        "Tidy tab titles" => ("sparkle", "Shorten long page titles on this PC. Tabs you rename keep their names."),
        "Show the address on the tab you're on" => ("\uE72E", "Its site in place of its title. The title comes back under the pointer."),
        "Copy selected tab addresses" => ("\uE71B", "Copy Address puts each selected tab's URL on its own line"),
        "Clicking the tab you're on keeps its name" => ("\uE8D2", "Edit its address in the address bar or with Ctrl+L"),
        "Double click to rename" => ("\uE70F", "Double-click a tab to edit its name"),
        "Double-click beside the tabs acts as the title bar" => ("\uE737", "Double-click the empty space beside the tabs to maximize or restore the window"),
        "Clear keeps the tab you're on" => ("\uE74D", "The first click keeps the tab on screen and any tabs you've picked"),
        "Close tabs you leave alone" => ("\uE823", "Pinned, named and grouped tabs stay. Ctrl+Shift+T brings one back."),
        "Back, forward and reload" => ("\uE8A7", "Untick any you reach with the keys to leave more room for tabs"),
        "Buttons under the column" => ("sidebar.left", "Untick New tab, Extensions, Bookmarks or Profile to hide its button"),
        TabCloseTitle => ("\uE8BB", "By default, grouped tabs unload and keep their rows"),
        "Keep the window when its last tab closes" => ("\uE737", "Ctrl+W leaves the last empty tab open. Ctrl+Shift+W closes the window"),
        "Close the window with its last page" => ("\uE737", "Ctrl+W on the only page closes the window"),
        "Ctrl+W closes grouped tabs in one press" => ("\uE8BB", "When off, Ctrl+W puts the page away and keeps its tab in the group"),
        "Ctrl+W closes the tab under the address field" => ("\uE8BB", "Otherwise Ctrl+W dismisses the field first"),
        "Leave a new tab when the last tab closes" => ("\uE710", "Otherwise you land on a pinned tab"),
        "Ctrl+Z reopens a closed tab" => ("\uE7A7", "Right after closing a tab, Ctrl+Z can bring it back like Ctrl+Shift+T"),
        "Closing a tab goes back to the one before" => ("\uE7A7", "Otherwise you land on the tab beside it"),
        "Tabs dragged out open in a window without pins" => ("\uE8A7", "Hide pins in a new window made by moving a tab"),
        "Same tabs in every window" => ("\uE8A7", "Keep the same open tabs across windows in a space"),
        "Move the page to the window you're using" => ("\uE8A5", "Bring the live page with you when you change windows"),
        "Search engine" => ("\uE721", "Where words that aren’t an address go"),
        "Suggestions from your search engine" => ("\uE8C4", "Ask for suggestions as you type"),
        "Site shortcuts" => ("\uE97E", "A word before a search sends it to a particular site"),
        "Peek at a link" => ("eye", "Open its page in a panel over the one you're reading"),
        "Peek stays with its tab" => ("eye", "When you return to its tab, the peek is still there"),
        "Mission Control for peeks" => ("rectangle.3.group", "See every peek in the window laid out as cards"),
        "A toolbar on each page in Split View" => ("\uE8A9", "With the address bar above the page, each page gets its own toolbar"),
        "Alt-click a link opens it in Split View" => ("\uE8A9", "Open its page beside the one you're reading"),
        "Controls over a page in Split View" => ("\uE8A9", "Move the page, take it out of the split or close it"),
        "Drop a tab onto another to split them" => ("\uE8A9", "Drop onto the middle of a tab in the column"),
        "Splits side by side in the column" => ("\uE8A9", "Show the pages of a split in one row"),
        "Page zoom" => ("\uE71E", "Where new pages start"),
        "Profiles" => ("person.2", "Spaces with their own sign-ins, history and bookmarks"),
        "Profiles in one window" => ("\uE77B", "Switch profiles with the spaces while keeping their data separate"),
        "Show a note after updates" => ("\uE946", "See what changed when you open a new version"),
        "Try HTTPS first" => ("\uE72E", "Try a secure connection when opening a web address"),
        "Notice Wi-Fi sign-ins" => ("\uE701", "Offer the sign-in page when Windows detects a captive portal"),
        "Let sites ask to read a MIDI keyboard" => ("\uE8D6", "Allow input requests after a click or keypress"),
        "Block automatic pop-ups" => ("\uE8A7", null),
        "Block ads and trackers" => ("\uEA18", null),
        "Let sites ask to send notifications" => ("\uE7F4", null),
        "Found something wrong?" => ("\uE939", "Open a draft in your email app"),
        "Browser data" => ("\uE8B7", null),
        _ => (sectionIcon, null)
    };
}
