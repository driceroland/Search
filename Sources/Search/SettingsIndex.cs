namespace Search.Windows;

internal sealed partial class WpfSettings
{
    // Section names and ordering follow SettingsIndex.swift. A heading only appears
    // when at least one of its rows passes the current search.
    private (string Title, string Icon)? pendingSection;
    private string sectionIcon = "\uE713";
    private bool advancedGeneral;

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
            Resources[name] = SystemParameters.HighContrast ? SystemColors.WindowBrush :
                new SolidColorBrush(Color.FromRgb(value, value, value));
        }
        Tone("SettingsRail", 0xf6, 0x23);
        Tone("SettingsIcon", 0xf2, 0x2d);
        Tone("Tile", 0xee, 0x30);
    }

    private void Section(string title, string icon)
    {
        sectionIcon = icon;
        pendingSection = (title, icon);
    }

    private void BeginSection()
    {
        if (pendingSection is not { } group) return;
        pendingSection = null;
        var line = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Margin = new Thickness(1, rows.Children.Count > 1 ? 20 : 6, 0, 7)
        };
        var icon = Symbols.Draw(group.Icon, "Muted", 11);
        icon.Margin = new Thickness(0, 0, 6, 0);
        line.Children.Add(icon);
        var label = Design.Text(group.Title.ToUpperInvariant(), "Muted", 10.5);
        label.FontWeight = FontWeights.SemiBold;
        line.Children.Add(label);
        rows.Children.Add(line);
    }

    private void GeneralAdvanced(string query, Action render)
    {
        // Search includes the advanced settings even while their disclosure is shut.
        if (query.Length == 0)
        {
            var line = new StackPanel { Orientation = Orientation.Horizontal };
            line.Children.Add(Symbols.Draw(advancedGeneral ? "chevron.down" : "chevron.right", "Muted", 10));
            var title = Design.Text("ADVANCED", "Muted", 10.5);
            title.FontWeight = FontWeights.SemiBold;
            title.Margin = new Thickness(6, 0, 0, 0);
            line.Children.Add(title);
            var button = Design.Button(line, "Advanced General settings", () =>
            {
                advancedGeneral = !advancedGeneral;
                Render();
            });
            button.HorizontalAlignment = HorizontalAlignment.Left;
            button.Padding = new Thickness(0, 0, 5, 0);
            button.Margin = new Thickness(0, 12, 0, 3);
            System.Windows.Automation.AutomationProperties.SetItemStatus(button, advancedGeneral ? "Expanded" : "Collapsed");
            rows.Children.Add(button);
            if (!advancedGeneral) return;
        }
        render();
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
        "Show window controls in full screen" => ("\uE740", "Keep the traffic lights beside your tabs"),
        "Menu bar over the page in full screen" => ("\uE737", "Keep the page still when you reveal the menu at the top"),
        "Correct spelling as you type" => ("\uE8C1", "Allow corrections where both Windows and the site support them"),
        "Show inline predictions" => ("\uE765", "Windows manages suggestions above the cursor on supported keyboards"),
        "Offer codes from Messages" => ("key", "Right-click a verification field on an HTTPS page to paste a code copied from Phone Link or Messages"),
        "Let coding agents use Search" => ("terminal", "For this session only. Review each site and choose what text to share in an isolated window"),
        "Suggest strong passwords" => ("\uE192", "Right-click an empty new-password field on a secure sign-up form"),
        "Allow local test plans" => ("\uE943", "Review each JSON plan before running it on isolated built-in test pages"),
        "Windows updates" => ("\uE895", "Search " + WindowsUpdater.RunningVersion),
        "Show the bookmarks bar" => ("\uE8A4", null),
        "Show a sidebar button" => ("\uE700", null),
        "Roomier tabs" => ("\uE8BB", null),
        "Tabs show" => ("\uE774", "A letter or the site's icon"),
        "Address bar position" => ("\uE8D2", null),
        "Address width" => ("\uE8D2", null),
        "The floating video" => ("\uE714", null),
        "Show GitHub pull request status on tabs" => ("\uE8A0", null),
        "Keep window open when the last tab closes" => ("\uE737", null),
        "Tabs dragged out open in a window without pins" => ("\uE8A7", "Hide pins in a new window made by moving a tab"),
        "Same tabs in every window" => ("\uE8A7", "Keep the same open tabs across windows in a space"),
        "Move the page to the window you're using" => ("\uE8A5", "Bring the live page with you when you change windows"),
        "Search engine" => ("\uE721", "Where words that aren’t an address go"),
        "Suggestions from your search engine" => ("\uE8C4", "Ask for suggestions as you type"),
        "Site shortcuts" => ("\uE97E", "A word before a search sends it to a particular site"),
        "Peek at links" => ("\uE8A5", null),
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
