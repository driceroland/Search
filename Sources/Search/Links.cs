namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal void WriteFeedback()
    {
        var build = typeof(App).Assembly.GetName().Version ?? new Version(1, 0, 30, 0);
        var version = build.ToString(3);
        var draft = new MailDraft(["hello@searchbrowser.app"],
            subject: $"Search feedback — {version} ({build})",
            body: $"\n\n—\nSearch {version}, build {build}, Windows {Environment.OSVersion.Version}");
        app.DeliverEmail(draft.Mailto, this, null, userInitiated: true, external: true);
    }
}

internal sealed partial class App
{
    private bool askingToQuit;

    internal bool ShouldQuit(int activeDownloads, Window? owner)
    {
        if (askingToQuit) return false;
        if (!Prefs.ConfirmQuit && activeDownloads == 0) return true;
        askingToQuit = true;
        try
        {
            var dialog = new Window
            {
                Title = "Search", Owner = owner, Width = 360, SizeToContent = SizeToContent.Height,
                ResizeMode = ResizeMode.NoResize, ShowInTaskbar = owner is null,
                WindowStartupLocation = owner is null ? WindowStartupLocation.CenterScreen : WindowStartupLocation.CenterOwner,
                FontFamily = Design.SmallText
            };
            System.Windows.Automation.AutomationProperties.SetAutomationId(dialog, "QuitConfirmation");
            Design.Apply(dialog, Prefs.Look);
            Design.Use(dialog, Window.BackgroundProperty, "Ground");
            var panel = new StackPanel { Margin = new Thickness(22, 18, 22, 20) };
            var title = Design.Text("Quit Search?", "Ink", 17);
            title.FontWeight = FontWeights.SemiBold;
            var detail = Design.Text(activeDownloads switch
            {
                0 => "Your windows and tabs will close.",
                1 => "A download is still in progress. Quitting now will stop it.",
                _ => $"{activeDownloads} downloads are still in progress. Quitting now will stop them."
            }, "Muted");
            detail.TextWrapping = TextWrapping.Wrap;
            detail.Margin = new Thickness(0, 6, 0, 20);
            panel.Children.Add(title);
            panel.Children.Add(detail);
            var actions = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
            var quit = Design.Pill("Quit", () => dialog.DialogResult = true);
            var cancel = Design.Pill("Cancel", () => dialog.DialogResult = false, filled: true);
            cancel.IsCancel = cancel.IsDefault = true;
            cancel.Margin = new Thickness(8, 0, 0, 0);
            actions.Children.Add(quit);
            actions.Children.Add(cancel);
            panel.Children.Add(actions);
            dialog.Content = panel;
            dialog.Loaded += (_, _) => cancel.Focus();
            return dialog.ShowDialog() == true;
        }
        finally { askingToQuit = false; }
    }
}
