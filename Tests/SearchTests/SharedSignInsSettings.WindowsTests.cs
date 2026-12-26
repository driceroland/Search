using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseSharedSignInsSettings(App app, CancellationToken token)
    {
        const string alpha = "alpha.example";
        const string remembered = "remembered.example";
        const string shared = "shared.example";
        const string zeta = "zeta.example";
        IReadOnlyList<SignInSite> data =
        [
            new(zeta, 1, ["Home"], false),
            new(shared, 4, ["Work", "Home"], true),
            new(remembered, 0, [], true),
            new(alpha, 2, ["Research", "Home"], false),
            new("invisible.example", 0, [], false)
        ];
        var asked = new List<(string Site, bool Share)>();
        var saved = new List<(string Site, bool Share)>();
        var approve = false;
        var reads = 0;
        var failRead = false;
        TaskCompletionSource<bool>? pendingSave = null;
        var view = new SharedSignInsSettings(
            () =>
            {
                reads++;
                return failRead ? Task.FromException<IReadOnlyList<SignInSite>>(new IOException()) : Task.FromResult(data);
            },
            (site, share) => { asked.Add((site, share)); return approve; },
            async (site, share) =>
            {
                saved.Add((site, share));
                if (pendingSave != null && !await pendingSave.Task.WaitAsync(token)) return false;
                data = data.Select(item => item.Site == site ? item with { Shared = share } : item).ToArray();
                return true;
            }, () => { });

        const string prefix = "Share sign-in for ";
        const string suffix = " across spaces";
        IEnumerable<CheckBox> Switches() => SignInElements(view).OfType<CheckBox>();
        string[] Sites() => Switches().Select(control => AutomationProperties.GetName(control)[prefix.Length..^suffix.Length]).ToArray();
        CheckBox SwitchFor(string site) => Switches().Single(control => AutomationProperties.GetName(control) == prefix + site + suffix);
        static void Toggle(CheckBox control) => ((IToggleProvider)new CheckBoxAutomationPeer(control)).Toggle();
        bool Shows(string copy) => SignInElements(view).OfType<TextBlock>().Any(label => label.Text == copy &&
            label.Visibility == Visibility.Visible);
        async Task WaitForWrite()
        {
            // Completing the simulated storage task can post its continuation
            // after the dispatcher has already reached its first idle turn.
            await Poll(() => SwitchFor(alpha).IsEnabled ? view : null, token,
                "The Shared sign-ins dialog completes the pending write.");
        }

        token.ThrowIfCancellationRequested();
        Check(reads == 0, "The shared sign-ins view waits for an explicit load.");
        await view.RefreshAsync();
        Check(Sites().SequenceEqual(new[] { remembered, shared, alpha, zeta }) &&
            Shows("Shared with every space") && Shows("Other sites"),
            "Shared sites come first, sorted within each group. Only shared sites remain visible without cookies.");
        Check(SwitchFor(remembered).IsChecked == true && SwitchFor(alpha).IsChecked == false &&
            Shows("No cookies yet") && Shows("1 cookie · Home") && Shows("4 cookies · Home, Work") &&
            AutomationProperties.GetHelpText(SwitchFor(alpha)) == "2 cookies · Home, Research",
            "Site switches show the configured state, cookie counts and the space labels.");

        var search = SignInElements(view).OfType<TextBox>().Single();
        search.Text = "  ALPHA\tResearch  ";
        Check(Sites().SequenceEqual(new[] { alpha }) && !Shows("Shared with every space"),
            "The site search combines case-insensitive words from the site and its spaces.");
        search.Text = "no-match.example";
        Check(!Switches().Any() && Shows("No sites match your search."), "An unmatched query explains the empty list.");
        search.Clear();

        Toggle(SwitchFor(alpha));
        Check(asked.SequenceEqual(new[] { (alpha, true) }) && saved.Count == 0 && SwitchFor(alpha).IsChecked == false,
            "Canceling a prompt for the exact site leaves the setting off and does not save.");

        approve = true;
        pendingSave = new(TaskCreationOptions.RunContinuationsAsynchronously);
        Toggle(SwitchFor(alpha));
        Check(saved.SequenceEqual(new[] { (alpha, true) }) && SwitchFor(alpha).IsChecked == false && !SwitchFor(zeta).IsEnabled,
            "Confirmation writes only the selected site and waits for completion before showing the change.");
        pendingSave.SetResult(true);
        await WaitForWrite();
        Check(Sites().SequenceEqual(new[] { alpha, remembered, shared, zeta }) && SwitchFor(alpha).IsChecked == true && reads == 2,
            "A successful write refreshes the metadata and moves the site to the shared group.");

        approve = false;
        Toggle(SwitchFor(alpha));
        Check(asked.Last() == (alpha, false) && saved.Count == 1 && SwitchFor(alpha).IsChecked == true,
            "Stopping sharing also requires confirmation for the exact site.");
        approve = true;
        pendingSave = new(TaskCreationOptions.RunContinuationsAsynchronously);
        Toggle(SwitchFor(alpha));
        pendingSave.SetResult(false);
        await WaitForWrite();
        Check(SwitchFor(alpha).IsChecked == true && Shows("Couldn't change sharing. Refresh the list and try again."),
            "A failed write leaves the switch in its previous state and shows an error.");

        pendingSave = null;
        failRead = true;
        Toggle(SwitchFor(alpha));
        Check(saved.SequenceEqual(new[] { (alpha, true), (alpha, false), (alpha, false) }) &&
            SwitchFor(alpha).IsChecked == false && Shows("Couldn't read sites. Select Refresh to try again."),
            "A successful stop remains visible if refreshing the site metadata fails.");
        failRead = false;
        data = [];
        await view.RefreshAsync();
        Check(!Switches().Any() && Shows("No sites with cookies yet. Open a site, then select Refresh."),
            "Refreshing an empty profile shows instructions for finding sites.");
    }

    private static IEnumerable<DependencyObject> SignInElements(DependencyObject parent)
    {
        foreach (var child in LogicalTreeHelper.GetChildren(parent).OfType<DependencyObject>())
        {
            yield return child;
            foreach (var descendant in SignInElements(child)) yield return descendant;
        }
    }
}
