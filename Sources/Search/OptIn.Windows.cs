using System.Windows.Automation;

namespace Search.Windows;

internal sealed partial class WpfSettings
{
    private static readonly Lazy<OptIn.Client> OptInClient = new(() => new OptIn.Client(OptIn.CreateReleaseTransport()));
    private readonly StackPanel optInRows = new();
    private OptInSettingsField? newsOptIn;
    private OptInSettingsField? betaOptIn;

    private void AddOptInSettings(Func<string, bool> found)
    {
        // Keep drafts and in-flight requests alive when a setting rebuilds the group.
        if (optInRows.Parent is Panel oldGroup) oldGroup.Children.Remove(optInRows);
        optInRows.Children.Clear();
        if (found("News by email newsletter mailing list subscribe updates by email"))
            optInRows.Children.Add(newsOptIn ??= Build(false));
        if (found("Search for iPhone beta iOS TestFlight mobile phone email"))
            optInRows.Children.Add(betaOptIn ??= Build(true));
        if (optInRows.Children.Count > 0) rows.Children.Add(optInRows);

        OptInSettingsField Build(bool betaOnly) => new(new Store(app.DataPath), betaOnly,
            app.IsTest ? null : OptInClient.Value,
            app.IsTest ? null : uri => App.OpenSystem(uri.AbsoluteUri));
    }
}

internal sealed class OptInSettingsField : Border
{
    private readonly Store store;
    private readonly bool betaOnly;
    private readonly bool welcome;
    private readonly OptIn.Client? client;
    private readonly Action<Uri>? openPrivacy;
    private readonly StackPanel form = new() { Margin = new Thickness(0, 7, 0, 0) };

    internal OptInSettingsField(Store store, bool betaOnly, OptIn.Client? client, Action<Uri>? openPrivacy, bool welcome = false)
    {
        this.store = store;
        this.betaOnly = betaOnly;
        this.welcome = welcome;
        this.client = client;
        this.openPrivacy = openPrivacy;

        if (!welcome)
        {
            Margin = new Thickness(7, 4, 7, 4);
            Padding = new Thickness(12, 9, 12, 9);
            CornerRadius = new CornerRadius(8);
            BorderThickness = new Thickness(1);
            Design.Use(this, BackgroundProperty, "Frame");
            Design.Use(this, BorderBrushProperty, "Hairline");
        }

        var title = Line(betaOnly ? "Search for iPhone beta" : "News by email", "Ink", 13);
        title.FontWeight = FontWeights.SemiBold;
        AutomationProperties.SetHeadingLevel(title, AutomationHeadingLevel.Level2);
        var detail = Line(betaOnly ? "Ask for the iPhone beta, sent to your email."
            : "Rare emails about useful new features and big updates.");
        Child = welcome ? form : new StackPanel { Children = { title, detail, form } };

        if (Remembered())
        {
            form.Children.Add(Line(betaOnly ? "You've asked for the beta." : "You're on the list.", "Ink"));
            var another = betaOnly ? "Ask for another address" : "Add another address";
            var button = Design.Button(another, another, () => ShowForm(focus: true), "Tile");
            button.HorizontalAlignment = HorizontalAlignment.Left;
            button.Margin = new Thickness(0, 5, 0, 0);
            form.Children.Add(button);
        }
        else ShowForm();
    }

    private bool Remembered()
    {
        try { return betaOnly ? OptIn.AskedBeta(store) : OptIn.Joined(store); }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { return false; }
    }

    private void ShowForm(bool focus = false)
    {
        form.Children.Clear();
        var action = betaOnly ? "Ask" : "Join";
        var beta = welcome ? Design.Tick("Also send me the iPhone beta", true) : null;
        var disclosure = Line(welcome
            ? "Join sends your email, signup choices, Windows architecture and signup source to searchbrowser.app. You can start browsing without signing up."
            : betaOnly
            ? "Ask sends your email and the app-settings source to searchbrowser.app for beta access and occasional beta news."
            : "Join sends your email, the app-settings source, and your Windows architecture to searchbrowser.app. News is delivered through Resend.");
        if (!welcome) form.Children.Add(disclosure);

        var email = Design.Entry(betaOnly ? "Email address for the iPhone beta" : "Email address for news");
        AutomationProperties.SetHelpText(email, disclosure.Text);
        email.IsUndoEnabled = false;
        email.IsEnabled = client is not null;
        var placeholder = Line("you@example.com");
        placeholder.IsHitTestVisible = false;
        placeholder.Margin = new Thickness(8, 0, 0, 0);
        var field = new Grid { Children = { email, placeholder } };
        var entry = new DockPanel
        {
            MaxWidth = welcome ? 420 : 340, HorizontalAlignment = welcome ? HorizontalAlignment.Left : HorizontalAlignment.Stretch,
            Margin = new Thickness(0, welcome ? 0 : 7, 0, 0)
        };
        if (welcome)
        {
            email.FontSize = placeholder.FontSize = 12.5;
            email.Background = Brushes.Transparent;
            email.BorderThickness = new Thickness(0);
            email.Padding = new Thickness(8, 0, 8, 0);
            placeholder.Margin = new Thickness(10, 0, 0, 0);
            placeholder.Opacity = .75;
            var surface = new Border { CornerRadius = new CornerRadius(8) };
            Design.Use(surface, BackgroundProperty, "Wash");
            field.Children.Insert(0, surface);
            entry.SetBinding(WidthProperty, new System.Windows.Data.Binding(nameof(ActualWidth)) { Source = form });
        }

        var suggestionLine = new WrapPanel { Visibility = Visibility.Collapsed, Margin = new Thickness(0, 3, 0, 0) };
        var suggestion = "";
        string? suggestedFor = null;
        var suggestionButton = Design.Button("", "Use suggested email address", () => { email.Text = suggestion; email.Focus(); });
        suggestionLine.Children.Add(Line("Did you mean"));
        suggestionLine.Children.Add(suggestionButton);

        var status = Line("", "Ink");
        status.Margin = new Thickness(0, 4, 0, 0);
        status.Visibility = Visibility.Collapsed;
        AutomationProperties.SetLiveSetting(status, AutomationLiveSetting.Polite);

        var sending = false;
        var complete = false;
        Button? submit = null;
        submit = Design.Button(action, action, () => _ = Submit(), "Tile");
        submit.IsEnabled = false;
        submit.Margin = new Thickness(welcome ? 8 : 7, 0, 0, 0);
        if (welcome)
        {
            submit.Template = Design.FilledPill.Value;
            submit.SetResourceReference(FocusVisualStyleProperty, SystemParameters.FocusVisualStyleKey);
            submit.Tag = new CornerRadius(12);
            submit.Height = submit.MinHeight = 24;
            submit.FontSize = 11.5;
            submit.Padding = new Thickness(10, 0, 10, 0);
            Design.Use(submit, Control.ForegroundProperty, "Ground");
            Design.Use(submit, Control.BackgroundProperty, "Ink");
            email.PreviewKeyDown += (_, e) =>
            {
                if (e.Key != Key.Enter) return;
                e.Handled = true;
                _ = Submit();
            };
        }
        DockPanel.SetDock(submit, Dock.Right);
        entry.Children.Add(submit);
        entry.Children.Add(field);
        form.Children.Add(entry);
        form.Children.Add(suggestionLine);
        if (beta != null)
        {
            beta.Margin = new Thickness(0, 8, 0, 0);
            form.Children.Add(beta);
            disclosure.Margin = new Thickness(0, 10, 0, 0);
            disclosure.FontSize = 11.5;
            form.Children.Add(disclosure);
        }
        form.Children.Add(status);

        var finePrint = new WrapPanel { Margin = new Thickness(0, 5, 0, 0) };
        finePrint.Children.Add(Line(betaOnly ? "Unsubscribe anytime. This device remembers only that you asked."
            : "Unsubscribe anytime. This device remembers only that you joined."));
        var privacy = Design.Button("Privacy", "Privacy at searchbrowser.app", () => openPrivacy?.Invoke(OptIn.Privacy));
        privacy.IsEnabled = openPrivacy is not null;
        privacy.ToolTip = OptIn.Privacy.AbsoluteUri;
        finePrint.Children.Add(privacy);
        form.Children.Add(finePrint);

        email.TextChanged += (_, _) =>
        {
            placeholder.Visibility = email.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
            submit.IsEnabled = client is not null && !sending && !complete && !string.IsNullOrWhiteSpace(email.Text);
            if (email.Text.Trim() == suggestedFor) return;
            suggestedFor = null;
            suggestion = "";
            suggestionButton.Content = "";
            suggestionLine.Visibility = Visibility.Collapsed;
        };
        if (focus) email.Focus();

        async Task Submit()
        {
            if (client is null || submit is not { IsEnabled: true } button || sending || complete) return;
            status.Visibility = Visibility.Collapsed;
            if (OptIn.SuggestEmail(email.Text, suggestedFor) is { } better)
            {
                suggestion = better;
                suggestedFor = email.Text.Trim();
                suggestionButton.Content = better;
                suggestionLine.Visibility = Visibility.Visible;
                return;
            }
            suggestionLine.Visibility = Visibility.Collapsed;
            sending = true;
            button.Content = betaOnly ? "Asking…" : "Joining…";
            button.IsEnabled = false;
            email.IsEnabled = false;

            var list = beta?.IsChecked == true ? OptIn.List.NewsWithIPhoneBeta :
                betaOnly ? OptIn.List.IPhoneBeta : OptIn.List.News;
            if (beta != null) beta.IsEnabled = false;
            var failure = await client.Send(email.Text, list, welcome ? OptIn.Source.Welcome : OptIn.Source.Settings);
            sending = false;
            if (failure is { } problem)
            {
                button.Content = welcome ? "Try again" : action;
                if (beta != null) beta.IsEnabled = true;
                button.IsEnabled = true;
                email.IsEnabled = true;
                status.Text = OptIn.FailureLine(problem);
                status.Visibility = Visibility.Visible;
                return;
            }

            complete = true;
            email.Clear();
            var thanks = betaOnly ? "Thanks. We'll email you when your iPhone beta spot opens." : "Thanks, you're on the list.";
            try { OptIn.Remember(store, list); }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException)
            {
                thanks += " This device couldn't save your signup status.";
            }
            form.Children.Clear();
            status.Text = thanks;
            status.Visibility = Visibility.Visible;
            form.Children.Add(status);
        }
    }

    private static TextBlock Line(string value, string brush = "Muted", double size = 12)
    {
        var line = Design.Text(value, brush, size);
        line.TextWrapping = TextWrapping.Wrap;
        line.TextTrimming = TextTrimming.None;
        return line;
    }
}
