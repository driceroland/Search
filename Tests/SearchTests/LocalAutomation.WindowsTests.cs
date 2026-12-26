using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseLocalAutomation(App app, CancellationToken token)
    {
        const string passingPlan = """
            {"steps":[
              {"op":"open","fixture":"first"},
              {"op":"assertTitle","title":"First test page"},
              {"op":"open","fixture":"second"},
              {"op":"assertUrl","url":"search-test://fixtures/second"},
              {"op":"wait","ms":25},
              {"op":"back"},
              {"op":"assertUrl","url":"search-test://fixtures/first"},
              {"op":"forward"},
              {"op":"assertTitle","title":"Second test page"}
            ]}
            """;
        const string cancellablePlan = """
            {"steps":[{"op":"open","fixture":"first"},{"op":"wait","ms":5000}]}
            """;
        var prefs = app.Prefs;
        var previous = prefs.EnableLocalAutomation;
        var window = app.OpenWindow();
        var before = window.Active;
        var folder = Directory.CreateTempSubdirectory("Search-automation-smoke-").FullName;
        var path = Path.Combine(folder, "plan.json");
        try
        {
            prefs.EnableLocalAutomation = false;
            window.ChooseLocalAutomationPlan();
            Check(!window.CanStartLocalAutomation && window.OwnedWindows.Count == 0,
                "Local automation can't open while the opt-in is off.");

            prefs.EnableLocalAutomation = true;
            File.WriteAllText(path, passingPlan);
            var review = ReviewPlan();
            Check(!window.IsLocalAutomationRunning && !Tabs(review).IsVisible,
                "Review doesn't create a test tab or approve the plan.");
            // The approved steps are the snapshot shown during review, even if the file changes.
            File.WriteAllText(path, "{\"steps\":[]}");
            Press(review, "LocalAutomationApprove");
            await WaitForOutcome(review, result => result.StartsWith("Passed ", StringComparison.Ordinal));
            Check(Tabs(review).IsVisible && Tabs(review).Items.Count == 1 && window.Active == before,
                "The run uses a visible test tab and preserves the user's active tab.");
            Check(!window.Capture().Spaces.SelectMany(space => space.Tabs)
                .Any(tab => tab.Url.StartsWith("search-test:", StringComparison.Ordinal)),
                "The isolated test tab isn't added to the browser session.");
            review.Close();

            File.WriteAllText(path, cancellablePlan);
            var running = ReviewPlan();
            Press(running, "LocalAutomationApprove");
            await WaitForOutcome(running, result => result.StartsWith("Running step 2", StringComparison.Ordinal));
            Press(running, "LocalAutomationStop");
            await WaitForOutcome(running, result => result == "Run cancelled.");
            Check(!window.IsLocalAutomationRunning && Tabs(running) is { IsVisible: false, Items.Count: 0 },
                $"Cancelling removes the isolated test tab. Running {window.IsLocalAutomationRunning}, " +
                $"visible {Tabs(running).IsVisible}, tabs {Tabs(running).Items.Count}.");
        }
        finally
        {
            window.CancelLocalAutomation();
            window.Close();
            prefs.EnableLocalAutomation = previous;
            File.Delete(path);
            Directory.Delete(folder);
        }

        LocalAutomationWindow ReviewPlan()
        {
            window.ChooseLocalAutomationPlan();
            var review = window.OwnedWindows.OfType<LocalAutomationWindow>().Single();
            review.LoadPlanFile(path);
            return review;
        }

        async Task WaitForOutcome(LocalAutomationWindow review, Func<string, bool> matches)
        {
            var outcome = VisualChildren(review).OfType<TextBlock>().Single(element => element.Name == "LocalAutomationOutcome");
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            timeout.CancelAfter(TimeSpan.FromSeconds(30));
            try
            {
                while (!matches(outcome.Text)) await Task.Delay(20, timeout.Token);
            }
            catch (OperationCanceledException) when (!token.IsCancellationRequested)
            {
                throw new InvalidOperationException($"Unexpected local automation outcome: {outcome.Text}");
            }
        }

        static TabControl Tabs(LocalAutomationWindow review) =>
            VisualChildren(review).OfType<TabControl>().Single(element => element.Name == "LocalAutomationTabs");

        static void Press(LocalAutomationWindow review, string name)
        {
            var button = VisualChildren(review).OfType<Button>().Single(element => element.Name == name);
            ((IInvokeProvider)new ButtonAutomationPeer(button).GetPattern(PatternInterface.Invoke)).Invoke();
        }
    }
}
