using System.Windows.Automation;

namespace Search.Windows;

internal sealed partial class WpfSettings
{
    private void ProfileRows()
    {
        Row("Profiles", Design.Button(Design.Text("New Profile…"), "New profile space", () =>
        {
            browser.CreateSpace(true);
            Render();
        }));
        var profiles = app.LinkSpaces().GroupBy(space => App.ProfileName(space.Profile)).ToArray();
        if (profiles.Length < 2) return;
        for (var index = 0; index < profiles.Length; index++)
        {
            var profile = profiles[index];
            var id = profile.Key;
            var library = app.Library(id);
            var name = library.ProfileLabel ?? (id == "Default" ? "Personal" : profile.First().Name);
            var current = browser.CurrentProfile == id;
            var actions = new WrapPanel();
            var position = index;
            Arrow(-1, "chevron.up", "up");
            Arrow(1, "chevron.down", "down");
            if (!current) Pill("Open", "Open " + name, () => app.ActivateProfile(id));
            Pill("Rename…", "Rename " + name, () =>
            {
                if (browser.AskText("Rename Profile", name)?.Trim() is not { Length: > 0 } label || label == name) return;
                library.ProfileLabel = label;
                app.SpacesChanged();
                Render();
            });
            Row(name + (current ? " — this window" : ""), actions, subrow: string.Join(", ", profile.Select(s => s.Name)));

            void Pill(string label, string help, Action run)
            {
                var button = Design.Button(Design.Text(label, "Ink", 12), help, run);
                button.Padding = new Thickness(9, 1, 9, 1);
                button.MinHeight = 23;
                button.Tag = new CornerRadius(12);
                Design.Use(button, Control.BorderBrushProperty, "Hairline");
                button.Margin = new Thickness(6, 0, 0, 0);
                actions.Children.Add(button);
            }

            void Arrow(int step, string icon, string direction)
            {
                var target = position + step;
                var button = Design.Button(Symbols.Draw(icon, "Muted", 11), $"Move {name} {direction}", () =>
                {
                    if (target < 0 || target >= profiles.Length) return;
                    // Swap active entries in place. Closed profiles keep their saved positions.
                    var order = Prefs.OneWindowProfileOrder.Concat(profiles.Select(p => p.Key))
                        .Distinct(StringComparer.OrdinalIgnoreCase).ToList();
                    var from = order.IndexOf(id);
                    var to = order.IndexOf(profiles[target].Key);
                    if (from < 0 || to < 0) return;
                    (order[from], order[to]) = (order[to], order[from]);
                    Prefs.OneWindowProfileOrder = order;
                    app.SpacesChanged();
                    Render();
                });
                AutomationProperties.SetAutomationId(button, "ProfileOrder" + id + direction);
                button.Width = button.Height = button.MinHeight = 24;
                button.Padding = new Thickness(0);
                button.Margin = new Thickness(0, 0, 4, 0);
                button.IsEnabled = target >= 0 && target < profiles.Length;
                actions.Children.Add(button);
            }
        }
    }
}
