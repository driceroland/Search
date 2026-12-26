namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal void FiltersChanged()
    {
        foreach (var page in web.Values) _ = page.ApplyCustomFilters();
        if (peek != null) _ = peek.ApplyCustomFilters();
        settings?.UpdateFilterStatus();
    }
}

internal sealed partial class WpfSettings
{
    private TextBlock? filterStatus;
    private string? filterDraft;

    private void ShieldSites(Func<string, bool> found)
    {
        if (found("Sites it's off for Shield exceptions pause ad blocking"))
            Row("Sites it's off for (including subdomains)", Design.Button("Add site", "Pause Shield for a site", () =>
            {
                if (browser.AskText("Pause Shield for this site and its subdomains", "") is not { } input) return;
                if (Shield.NormalizedHost(input) is not { } host || Prefs.PausedShieldSites.Contains(host))
                {
                    message.Text = "Enter a site that isn't already on the list.";
                    return;
                }
                Prefs.PausedShieldSites.Add(host);
                Changed();
                Render();
            }, "Tile"));
        foreach (var host in Prefs.PausedShieldSites.Order())
            if (found(host + " Shield paused sites"))
                Row(host, Design.Button("Remove", "Remove " + host + " from sites Shield is off for", () =>
                {
                    Prefs.PausedShieldSites.Remove(host);
                    Changed();
                    Render();
                }, "Tile"));
    }

    private void ShieldFilters(Func<string, bool> found)
    {
        if (found("My filters Shield uBlock Origin Adblock Plus custom rules"))
        {
            var editor = Design.Entry("My filters", filterDraft ?? Prefs.CustomFilters);
            editor.Height = 100;
            editor.AcceptsReturn = true;
            editor.VerticalContentAlignment = VerticalAlignment.Top;
            editor.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
            editor.HorizontalScrollBarVisibility = ScrollBarVisibility.Auto;
            editor.FontFamily = new FontFamily("Consolas");
            editor.Margin = new Thickness(12, 4, 12, 5);
            var save = Design.Button("Save", "Save my filters", () =>
            {
                Prefs.CustomFilters = editor.Text;
                filterDraft = null;
                Changed();
                Render();
            }, "Tile");
            save.IsEnabled = editor.Text != Prefs.CustomFilters;
            editor.TextChanged += (_, _) =>
            {
                filterDraft = editor.Text;
                save.IsEnabled = editor.Text != Prefs.CustomFilters;
            };
            Row("My filters", save);
            rows.Children.Add(editor);
            var help = Design.Text("Enter one filter per line. Exceptions apply to custom filters only. Reload open pages after changing paused sites.", "Muted", 12);
            help.TextWrapping = TextWrapping.Wrap;
            help.Margin = new Thickness(12, 2, 12, 8);
            rows.Children.Add(help);
        }
        if (found("Filter subscriptions HTTPS uBlock Origin Adblock Plus custom rules"))
            Row("Filter subscriptions", Design.Button("Add list", "Add filter subscription", () =>
            {
                if (browser.AskText("HTTPS filter list URL", "") is not { } input) return;
                if (CustomFilters.NewSubscriptions([input], Prefs.FilterSubscriptions).FirstOrDefault() is not { } list)
                {
                    message.Text = "Enter a new HTTPS list address without credentials.";
                    return;
                }
                Prefs.FilterSubscriptions.Add(list);
                Changed();
                Render();
            }, "Tile"));
        foreach (var list in Prefs.FilterSubscriptions)
            if (found(list + " filter subscription"))
                Row(list, Design.Button("Remove", "Remove " + list, () =>
                {
                    Prefs.FilterSubscriptions.Remove(list);
                    Changed();
                    Render();
                }, "Tile"));
        if (!found("My filters subscriptions Shield update status")) return;
        if (Prefs.FilterSubscriptions.Count > 0)
            Row("Update filter subscriptions", Design.Button("Update now", "Update filter subscriptions", () =>
                _ = app.Filters.Update(Prefs, force: true), "Tile"));
        filterStatus = Design.Text("", "Muted", 12);
        filterStatus.TextWrapping = TextWrapping.Wrap;
        filterStatus.Margin = new Thickness(12, 4, 12, 8);
        rows.Children.Add(filterStatus);
        UpdateFilterStatus();
    }

    internal void UpdateFilterStatus()
    {
        if (filterStatus == null) return;
        var service = app.Filters;
        var status = $"{service.Rules.Count:N0} rules active · {service.Rules.Skipped:N0} skipped";
        if (service.Busy) status += " · Updating…";
        foreach (var (list, error) in service.Errors) status += Environment.NewLine + list + " — " + error;
        filterStatus.Text = status;
    }
}
