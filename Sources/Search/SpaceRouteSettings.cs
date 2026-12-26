using System.Windows.Automation;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    internal IEnumerable<Workspace> RouteChoices() =>
        windows.Where(item => !item.PrivateWindow && !item.Transient && !item.IsClosed)
            .SelectMany(item => item.SpaceRows).DistinctBy(space => space.Id);

    internal bool RouteLink(Uri url, Tab? source = null, bool defer = false, bool includeFallback = true)
    {
        if (source?.Private == true || !Prefs.UsesSpaces || !Prefs.SendsLinksToSpaces) return false;
        if (source == null)
            return SpaceRoutes.Destination(url, Prefs, LinkSpaces(), outside: includeFallback) is { } external &&
                OpenChosenLink(url, external.Id, little: false);
        var destination = SpaceRoutes.Destination(url, Prefs, RouteChoices(), outside: false);
        if (destination == null) return false;
        var regular = windows.Where(window => !window.PrivateWindow && !window.Transient && !window.IsClosed);
        var origin = regular.SelectMany(window => window.SpaceRows)
            .FirstOrDefault(space => space.Tabs.Contains(source));
        if (origin == null || destination.Id == origin.Id) return false;
        var choice = regular.OrderByDescending(window => window == front).ThenByDescending(window => window.IsActive)
            .SelectMany(window => window.SpaceRows.Select(space => (window, space)))
            .Where(item => item.space.Id == destination.Id)
            .OrderByDescending(item => item.space.Active == item.window.Active)
            .FirstOrDefault();
        if (choice.window == null) return false;
        if (defer) _ = Dispatcher.BeginInvoke(Open);
        else Open();
        return true;

        void Open()
        {
            if (choice.window.IsClosed || !choice.window.SpaceRows.Contains(choice.space)) return;
            ShowOneWindowSpace(choice.window, choice.space)?.OpenTab(url.AbsoluteUri);
        }
    }
}

internal sealed partial class WpfSettings
{
    private string routeSiteDraft = "";
    private Guid? routeSpaceDraft;
    private TextBox? routeSiteInput;

    private void RoutingSettings(Func<string, bool> found)
    {
        var choices = LinkChooser.Rows(app.LinkSpaces(), id => app.Library(id).ProfileLabel);
        var several = choices.Select(row => row.ProfileId).Distinct().Skip(1).Any();
        string Name(LinkChooser.Row row) => several ? $"{row.Profile} › {row.Name}" : row.Name;
        var group = new StackPanel();
        routeSiteInput = null;
        foreach (var route in Prefs.SpaceRoutes)
        {
            var destination = choices.Find(row => row.Space == route.Space);
            var caption = destination == null ? "Its space is gone, so links open as usual" : $"Opens in {Name(destination)}";
            if (!found($"{route.Site} {caption} send links to a space routing remove rule")) continue;
            var remove = RoutingPill("Remove", $"Remove {route.Site} routing rule", () =>
            {
                Prefs.SpaceRoutes.RemoveAll(item => item.Site == route.Site);
                Save();
            });
            AddRow(RoutingLine(route.Site, caption, remove));
        }

        if (found("Send links to a space air traffic control routing domain enter site add site rule open in space"))
        {
            var selected = choices.Find(row => row.Space == routeSpaceDraft) ?? choices.FirstOrDefault();
            var picker = RoutingPicker("Space", "RoutingSpacePicker",
                () => selected == null ? "No spaces available" : Name(selected),
                () => choices.Select<LinkChooser.Row, (string, bool, Action?)>(row => (Name(row), row.Space == selected?.Space, () =>
                {
                    selected = row;
                    routeSpaceDraft = row.Space;
                })));
            picker.IsEnabled = selected != null;

            var input = Design.Entry("Enter site", routeSiteDraft);
            routeSiteInput = input;
            AutomationProperties.SetAutomationId(input, "RoutingSite");
            AutomationProperties.SetHelpText(input, "Enter a site such as notion.so. The rule also matches its subdomains.");
            input.MinHeight = 26;
            input.FontSize = 12.5;
            input.BorderThickness = new Thickness(0);
            input.Background = Brushes.Transparent;
            input.Padding = new Thickness(10, 0, 10, 0);
            var hint = Design.Text("notion.so", "Muted", 12.5);
            hint.Margin = new Thickness(10, 0, 10, 0);
            hint.IsHitTestVisible = false;
            var contents = new Grid();
            contents.Children.Add(hint);
            contents.Children.Add(input);
            var field = new Border
            {
                Child = contents, CornerRadius = new CornerRadius(8), BorderThickness = new Thickness(1),
                Margin = new Thickness(0, 0, 10, 0)
            };
            Design.Use(field, Border.BackgroundProperty, "Wash");
            field.BorderBrush = Brushes.Transparent;
            field.IsKeyboardFocusWithinChanged += (_, _) =>
            {
                if (field.IsKeyboardFocusWithin) Design.Use(field, Border.BorderBrushProperty, "Muted");
                else field.BorderBrush = Brushes.Transparent;
            };

            var add = RoutingPill("Add", "Add site routing rule", Add);
            AutomationProperties.SetAutomationId(add, "RoutingAdd");
            add.Margin = new Thickness(10, 0, 0, 0);
            UpdateDraft();
            input.TextChanged += (_, _) => UpdateDraft();
            input.PreviewKeyDown += (_, args) =>
            {
                if (args.Key != Key.Enter) return;
                args.Handled = true;
                if (!args.IsRepeat && add.IsEnabled) Add();
            };

            var editor = new Grid { Margin = new Thickness(46, 9, 14, 9) };
            editor.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            editor.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            editor.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(.72, GridUnitType.Star) });
            editor.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            editor.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            Grid.SetColumn(picker, 1);
            Grid.SetColumn(add, 2);
            editor.Children.Add(field);
            editor.Children.Add(picker);
            editor.Children.Add(add);
            editor.SizeChanged += (_, args) =>
            {
                var stacked = args.NewSize.Width < 320;
                Grid.SetColumnSpan(field, stacked ? 3 : 1);
                Grid.SetColumn(picker, stacked ? 0 : 1);
                Grid.SetColumnSpan(picker, stacked ? 2 : 1);
                Grid.SetRow(picker, stacked ? 1 : 0);
                Grid.SetRow(add, stacked ? 1 : 0);
                field.Margin = stacked ? new Thickness(0, 0, 0, 6) : new Thickness(0, 0, 10, 0);
            };
            AddRow(editor);

            void UpdateDraft()
            {
                routeSiteDraft = input.Text;
                hint.Visibility = input.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
                add.IsEnabled = selected != null && SpaceRoutes.Site(input.Text) != null;
            }

            void Add()
            {
                if (selected == null || !app.LinkSpaces().Any(space => space.Id == selected.Space) ||
                    !SpaceRoutes.Set(Prefs, input.Text, selected.Space)) return;
                routeSiteDraft = "";
                Save();
            }
        }

        const string fallback = "Everything else";
        const string summary = "Default space for links that match no site";
        if (found($"{fallback} {summary} from other apps routing current space"))
        {
            const string current = "Current space";
            var other = choices.Find(row => row.Space == Prefs.SpaceForOtherLinks);
            var picker = RoutingPicker(fallback, "RoutingFallbackPicker",
                () => other == null ? current : Name(other), Options);
            AutomationProperties.SetHelpText(picker, "Applies to links from other apps that match no site.");
            AddRow(RoutingLine(fallback, summary, picker, wide: true));

            IEnumerable<(string, bool, Action?)> Options()
            {
                yield return (current, other == null, () => SetOther(null));
                if (choices.Count != 0) yield return ("", false, null);
                foreach (var row in choices)
                    yield return (Name(row), row.Space == other?.Space, () => SetOther(row));
            }

            void SetOther(LinkChooser.Row? row)
            {
                if (row != null && !app.LinkSpaces().Any(space => space.Id == row.Space)) return;
                other = row;
                Prefs.SpaceForOtherLinks = row?.Space;
                Changed();
            }
        }

        if (group.Children.Count == 0) return;
        BeginSection();
        var card = new Border { Child = group, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(8) };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        if (rows.Children.Count > 0 && rows.Children[^1] is Border previous)
        {
            var top = previous.CornerRadius.TopLeft;
            previous.CornerRadius = new CornerRadius(top, top, 0, 0);
            previous.BorderThickness = new Thickness(1, 1, 1, 0);
            card.CornerRadius = new CornerRadius(0, 0, 8, 8);
        }
        rows.Children.Add(card);

        void AddRow(FrameworkElement row)
        {
            if (group.Children.Count != 0) group.Children.Add(Design.Line());
            group.Children.Add(row);
        }

        void Save()
        {
            Changed();
            Render();
            Dispatcher.BeginInvoke(() => (routeSiteInput ?? search).Focus(), DispatcherPriority.Input);
        }
    }

    private static Grid RoutingLine(string title, string summary, Button action, bool wide = false)
    {
        var line = new Grid { Margin = new Thickness(46, 10, 14, 10), MinHeight = 34 };
        line.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        line.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        line.ColumnDefinitions.Add(new ColumnDefinition());
        line.ColumnDefinitions.Add(new ColumnDefinition { Width = wide ? new GridLength(1, GridUnitType.Star) : GridLength.Auto });
        var copy = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 16, 0) };
        var heading = Design.Text(title, "Ink", 12.5);
        heading.ToolTip = title;
        copy.Children.Add(heading);
        var caption = Design.Text(summary, "Muted", 11.5);
        caption.TextWrapping = TextWrapping.Wrap;
        caption.Margin = new Thickness(0, 2, 0, 0);
        if (wide) caption.MaxWidth = 205;
        caption.HorizontalAlignment = HorizontalAlignment.Left;
        copy.Children.Add(caption);
        line.Children.Add(copy);
        action.VerticalAlignment = VerticalAlignment.Center;
        action.HorizontalAlignment = wide ? HorizontalAlignment.Stretch : HorizontalAlignment.Right;
        Grid.SetColumn(action, 1);
        line.Children.Add(action);
        if (wide)
            line.SizeChanged += (_, args) =>
            {
                var stacked = args.NewSize.Width < 320;
                Grid.SetColumnSpan(copy, stacked ? 2 : 1);
                Grid.SetColumn(action, stacked ? 0 : 1);
                Grid.SetColumnSpan(action, stacked ? 2 : 1);
                Grid.SetRow(action, stacked ? 1 : 0);
                action.Margin = stacked ? new Thickness(0, 6, 0, 0) : new Thickness(0);
            };
        return line;
    }

    private static Button RoutingPill(string title, string label, Action click)
    {
        var button = Design.Button(Design.Text(title, "Ink", 11.5), label, click);
        button.MinHeight = 23;
        button.Padding = new Thickness(10, 1, 10, 1);
        button.Tag = new CornerRadius(12);
        Design.Use(button, Control.BorderBrushProperty, "Hairline");
        return button;
    }

    private static Button RoutingPicker(string label, string id, Func<string> value,
        Func<IEnumerable<(string Name, bool Checked, Action? Choose)>> options)
    {
        var body = new DockPanel();
        var arrows = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(8, 0, 0, 0) };
        arrows.Children.Add(Symbols.Draw("chevron.up", "Ink", 7));
        arrows.Children.Add(Symbols.Draw("chevron.down", "Ink", 7));
        DockPanel.SetDock(arrows, Dock.Right);
        body.Children.Add(arrows);
        var text = Design.Text(value(), "Ink", 12.5);
        body.Children.Add(text);
        Button? picker = null;
        picker = Design.Button(body, label, () => Open(picker!), "Wash");
        AutomationProperties.SetAutomationId(picker, id);
        picker.MinHeight = 24;
        picker.Padding = new Thickness(10, 1, 9, 1);
        picker.Tag = new CornerRadius(6);
        picker.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        Update(picker);
        return picker;

        void Open(Button button)
        {
            var menu = new ContextMenu();
            foreach (var (name, check, choose) in options())
            {
                if (choose == null) { menu.Items.Add(new Separator()); continue; }
                var item = new MenuItem { Header = name, IsCheckable = true, IsChecked = check };
                item.Click += (_, _) =>
                {
                    foreach (var option in menu.Items.OfType<MenuItem>()) option.IsChecked = option == item;
                    choose();
                    Update(button);
                    button.Focus();
                };
                menu.Items.Add(item);
            }
            button.ContextMenu = menu;
            Design.ShowMenu(button, menu);
        }

        void Update(Button button)
        {
            text.Text = value();
            button.ToolTip = text.Text;
            AutomationProperties.SetItemStatus(button, text.Text);
        }
    }
}
