using Microsoft.Web.WebView2.Wpf;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseAgentBanner(App app, CancellationToken token)
    {
        Check(app.IsTest, "Agent browser tests require a disposable app.");
        const string first = "https://agent-fixture.test/first";
        const string second = "https://agent-fixture.test/second";
        const string redirect = "https://agent-fixture.test/redirect";
        const string outside = "https://agent-fixture.test/outside";
        const string otherOrigin = "https://elsewhere.test/collect";
        var requests = new List<string>();
        var stops = 0;
        var owner = new Window
        {
            ShowInTaskbar = false, ShowActivated = false,
            Left = -30000, Top = -30000, WindowStartupLocation = WindowStartupLocation.Manual
        };
        owner.Show();
        var banner = new AgentBanner(app, owner, () => stops++, Fixture) { ShowActivated = false };
        banner.Show();
        try
        {
            var approve = Part<Button>("AgentApprove");
            var decline = Part<Button>("AgentDecline");
            var preview = Part<TextBlock>("AgentApprovalPreview");
            Check(!(await banner.HandleAsync(new("read"), token)).Success, "An empty agent browser has no text to read.");
            Check(!(await banner.HandleAsync(new("open", "http://agent-fixture.test/first"), token)).Success &&
                !(await banner.HandleAsync(new("open", "https://name:password@agent-fixture.test/first"), token)).Success,
                "The agent cannot request HTTP or URLs with embedded credentials.");

            var rejected = banner.HandleAsync(new("open", first), token);
            Check(!rejected.IsCompleted && preview.Text == first && requests.Count == 0,
                "The full HTTPS target appears before any navigation.");
            Click(decline);
            Check(!(await rejected).Success && requests.Count == 0, "Declining an open makes no requests.");

            using (var cancellation = CancellationTokenSource.CreateLinkedTokenSource(token))
            {
                var cancelled = banner.HandleAsync(new("open", first), cancellation.Token);
                Check(!cancelled.IsCompleted, "An open waits for a decision.");
                cancellation.Cancel();
                Check(!(await cancelled).Success && !approve.IsVisible && requests.Count == 0,
                    "Cancelling an open dismisses the approval without loading the page.");
            }

            var firstReply = await Open(first);
            Check(firstReply.Success && !firstReply.Text.Contains(first) && requests.Contains(first),
                "Approval opens the fixture without returning the loaded address.");
            var web = Part<WebView2CompositionControl>("AgentIsolatedPage");
            Check(web.CoreWebView2 is { Profile.IsInPrivateModeEnabled: true } core &&
                !core.Environment.UserDataFolder.Equals(app.Runtime.UserDataFolder, StringComparison.OrdinalIgnoreCase) &&
                !core.Settings.IsScriptEnabled && !web.IsHitTestVisible && !web.AllowExternalDrop,
                "The agent uses a dedicated InPrivate WebView with page scripts and pointer input disabled.");

            var declinedRead = await Review();
            Check(declinedRead.Preview.Contains("First approved fixture") && declinedRead.Preview.Contains("[web address removed]") &&
                !declinedRead.Preview.Contains("https://") && !declinedRead.Preview.Contains("PRIVATE"),
                "The share preview excludes web addresses, hidden text, form data, links, scripts, and text outside the viewport.");
            Click(decline);
            var denial = await declinedRead.Reply;
            Check(!denial.Success && !denial.Text.Contains("First approved fixture"), "Declining a read returns no page text.");

            var approvedRead = await Review();
            Click(approve);
            var read = await approvedRead.Reply;
            Check(read.Success && read.Text == approvedRead.Preview, "A read returns exactly the approved preview.");
            Check((await Open(first + "#heading")).Success, "An approved fragment can open in its existing document.");
            Check((await Open(redirect)).Success && requests.Contains(redirect) && requests.Contains(second),
                "An approved open can follow a same-origin HTTPS redirect.");
            Check((await banner.HandleAsync(new("back"), token)).Success, "Back revisits an approved page.");
            var backRead = await Review();
            Check(backRead.Preview.Contains("First approved fixture"), "Back displays the first approved page.");
            Click(decline);
            await backRead.Reply;
            Check((await banner.HandleAsync(new("forward"), token)).Success, "Forward revisits an approved page.");
            var forwardRead = await Review();
            Check(forwardRead.Preview.Contains("Second approved fixture"), "Forward displays the second approved page.");
            Click(decline);
            await forwardRead.Reply;
            Check(!(await Open(outside)).Success && !requests.Contains(otherOrigin),
                "A cross-origin redirect never reaches its destination.");
            Check(!(await banner.HandleAsync(new("read"), token)).Success, "A blocked navigation leaves no page to share.");

            Click(Part<Button>("AgentStop"));
            Check(stops == 1 && !banner.IsVisible, "The persistent Stop button closes the session and signals stop once.");

            var closing = new AgentBanner(app, owner, () => stops++, Fixture) { ShowActivated = false };
            closing.Show();
            var pending = closing.HandleAsync(new("open", first), token);
            owner.Close();
            Check(!(await pending).Success && !closing.IsVisible && stops == 2,
                "Closing the owner dismisses the pending approval and signals stop once.");
        }
        finally
        {
            if (banner.IsVisible) banner.Close();
            if (owner.IsVisible) owner.Close();
            await banner.Cleanup.WaitAsync(TimeSpan.FromSeconds(10), token);
        }

        T Part<T>(string name) where T : FrameworkElement => Descendants(banner).OfType<T>().Single(x => x.Name == name);

        static IEnumerable<DependencyObject> Descendants(DependencyObject root)
        {
            foreach (var child in LogicalTreeHelper.GetChildren(root).OfType<DependencyObject>())
            {
                yield return child;
                foreach (var descendant in Descendants(child)) yield return descendant;
            }
        }

        async Task<AgentReply> Open(string url)
        {
            var pending = banner.HandleAsync(new("open", url), token);
            Check(!pending.IsCompleted && Part<TextBlock>("AgentApprovalPreview").Text == url,
                "Each open requires approval of the full destination.");
            Click(Part<Button>("AgentApprove"));
            return await pending;
        }

        async Task<(Task<AgentReply> Reply, string Preview)> Review()
        {
            var pending = banner.HandleAsync(new("read"), token);
            var approve = Part<Button>("AgentApprove");
            while (!approve.IsVisible && !pending.IsCompleted) await Task.Delay(20, token);
            Check(approve.IsVisible && !pending.IsCompleted && Equals(approve.Content, "Share text"),
                "Each read pauses for explicit approval of the text preview.");
            return (pending, Part<TextBlock>("AgentApprovalPreview").Text);
        }

        (int Status, string Headers, string Body)? Fixture(Uri target)
        {
            requests.Add(target.AbsoluteUri);
            const string headers = "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store";
            return target.GetLeftPart(UriPartial.Query) switch
            {
                first => (200, headers, """
                    <!doctype html><meta charset="utf-8">
                    <p id="heading">First approved fixture</p>
                    <p>Address: https://agent-fixture.test/example</p>
                    <p style="display:none">PRIVATE hidden</p>
                    <p style="opacity:0">PRIVATE transparent</p>
                    <p style="position:absolute;top:8000px">PRIVATE outside the viewport</p>
                    <a href="/elsewhere">PRIVATE link</a>
                    <form><label>PRIVATE label<input value="PRIVATE form"></label>
                    <textarea>PRIVATE textarea</textarea></form>
                    <script>document.body.innerText = 'PRIVATE script ran';</script>
                    """),
                second => (200, headers, "<!doctype html><p>Second approved fixture</p>"),
                redirect => (302, $"Location: {second}\r\nCache-Control: no-store", ""),
                outside => (302, $"Location: {otherOrigin}\r\nCache-Control: no-store", ""),
                _ => null
            };
        }

        static void Click(Button button) => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, button));
    }
}
