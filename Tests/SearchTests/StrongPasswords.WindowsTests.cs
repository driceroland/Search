using System.Text;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseStrongPasswords(App app, CancellationToken token)
    {
        Check(app.IsTest, "Strong password fixtures require Search's disposable test profile.");
        const string origin = "https://127.0.0.1:44997";
        const string foreign = "https://127.0.0.1:44998";
        const string password = "<input type='password' id='candidate' autocomplete='new-password'>";
        const string confirm = "<input type='password' id='confirmation' autocomplete='new-password'>";
        const string fixtureSecret = "synthetic-existing-field";
        const string occupied = "<input type='password' id='candidate' autocomplete='new-password' value='" + fixtureSecret + "'>";
        const string current = "<input type='password' id='current' autocomplete='current-password' value='" + fixtureSecret + "'>";
        const string empty = "document.querySelector('#candidate').value === ''";
        var saved = (app.Prefs.GeneratesPasswords, app.Prefs.PrivateTabsInSeparateWindow);
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession { Width = 900, Height = 680, SpaceId = space.Id, Spaces = [space] }, show: false);
        window.ShowActivated = false;
        window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        var nonGetRequests = 0;
        try
        {
            var tab = window.Active!;
            var page = window.GetPage(tab);
            await page.StartAsync().WaitAsync(token);
            var core = page.Core!;
            Intercept(core);
            window.RefreshPreferences();
            app.Prefs.GeneratesPasswords = false;
            await Open(page, origin, "/signup");
            Check(!await Offer(page), "The password offer is absent with the setting off.");

            app.Prefs.GeneratesPasswords = true;
            await Open(page, origin, "/synthetic");
            await page.Execute("const box = document.querySelector('#candidate'); box.focus(); " +
                "box.dispatchEvent(new MouseEvent('contextmenu', {bubbles:true}));");
            Check(await page.Execute("typeof searchStrongPasswords === 'undefined'") == "true" &&
                await page.StrongPasswordCommandForSmoke() is null, "Page script cannot create a password offer.");
            Check(await Offer(page) && await page.Execute(empty) == "true",
                "Opening and dismissing the offer does not fill a password.");
            Check(await Offer(page, expectFilled: true), "The focused new-password field exposes the command.");
            await Filled(page, "true", 1);

            await Open(page, origin, "/change");
            Check(!await Offer(page, y: 19), "The current-password input never offers a generated password.");
            Check(await Offer(page, expectFilled: true, y: 59), "The new-password input in a password change offers generation.");
            await Filled(page, $$"""
                document.querySelector('#current').value === '{{fixtureSecret}}' &&
                document.querySelector('#confirmation').value === document.querySelector('#candidate').value
                """, 2);

            foreach (var path in new[] { "/current", "/blanket", "/code", "/occupied", "/readonly", "/short", "/get", "/bad-method", "/foreign", "/override" })
            {
                await Open(page, origin, path);
                Check(!await Offer(page), "The password offer is absent in fixture " + path);
            }

            await Open(page, origin, "/frame");
            Check(!await Offer(page), "A cross-origin iframe never exposes the password offer.");

            await Open(page, origin, "/pattern");
            Check(await Offer(page, expectFilled: false), "A password pattern is checked when the user selects the offer.");
            Check(await page.Execute(empty) == "true", "An incompatible pattern leaves the field empty.");

            await Open(page, origin, "/signup");
            Check(await Offer(page, expectFilled: false, beforeSelection: async () =>
            {
                await page.Execute("const box = document.querySelector('#candidate'); " +
                    "box.replaceWith(box.cloneNode()); document.querySelector('#candidate').focus();");
            }), "The command can be selected after the field has been replaced.");
            Check(await page.Execute(empty) == "true", "Selection never fills a replacement field.");

            Check(await Offer(page, expectFilled: false, beforeSelection: () =>
            {
                app.Prefs.GeneratesPasswords = false;
                return Task.CompletedTask;
            }) && await page.Execute(empty) == "true", "Turning generation off invalidates an open offer.");
            app.Prefs.GeneratesPasswords = true;

            await Open(page, "http://127.0.0.1:44997", "/insecure");
            Check(!await Offer(page), "An HTTP page never exposes the password offer.");

            app.Prefs.PrivateTabsInSeparateWindow = false;
            var privateTab = window.OpenTab(Address.Blank, isPrivate: true);
            var privatePage = window.GetPage(privateTab);
            await privatePage.StartAsync().WaitAsync(token);
            Intercept(privatePage.Core!);
            window.RefreshPreferences();
            await Open(privatePage, origin, "/signup");
            Check(!await Offer(privatePage), "A private tab never exposes the password offer.");
            Check(core.Profile.IsPasswordAutosaveEnabled == app.Prefs.SavePasswords &&
                !privatePage.Core!.Profile.IsPasswordAutosaveEnabled,
                "WebView2 owns saving according to the existing profile preferences.");
            Check(nonGetRequests == 0, "The native offer never submits the fixture form.");
        }
        finally
        {
            window.CloseRequested();
            (app.Prefs.GeneratesPasswords, app.Prefs.PrivateTabsInSeparateWindow) = saved;
        }

        void Intercept(CoreWebView2 core)
        {
            core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
                CoreWebView2WebResourceRequestSourceKinds.All);
            core.WebResourceRequested += (_, args) =>
            {
                var address = new Uri(args.Request.Uri);
                if (args.Request.Method != "GET") nonGetRequests++;
                var form = address.AbsolutePath switch
                {
                    "/signup" or "/framed" or "/insecure" or "/synthetic" => Form(password),
                    "/change" => Form(current + password + confirm),
                    "/current" => Form(password.Replace("new-password", "current-password")),
                    "/blanket" => Form(password + "<input autocomplete='new-password'>"),
                    "/code" => Form(password.Replace("id='candidate'", "id='candidate' aria-label='SMS verification code'")),
                    "/occupied" => Form(occupied),
                    "/readonly" => Form(password.Replace("<input", "<input readonly")),
                    "/short" => Form(password.Replace("<input", "<input maxlength='5'")),
                    "/get" => Form(password, method: "get"),
                    "/bad-method" => Form(password, method: " post "),
                    "/foreign" => Form(password, action: foreign + "/submit"),
                    "/override" => Form(password + "<button formaction='" + foreign + "/submit'>Continue</button>"),
                    "/pattern" => Form(password.Replace("<input", "<input pattern='[0-9]+'")),
                    "/frame" => "<iframe src='" + foreign + "/framed' style='border:0'></iframe>",
                    _ => ""
                };
                var html = "<!doctype html><meta charset='utf-8'>" +
                    "<style>body{margin:0} input{box-sizing:border-box;display:block;width:220px;height:38px;margin-bottom:2px}</style>" +
                    form + "<script>window.inputEvents = 0; addEventListener('input', () => inputEvents++);" +
                    "addEventListener('contextmenu', event => event.preventDefault());</script>";
                var data = Encoding.UTF8.GetBytes(html);
                args.Response = core.Environment.CreateWebResourceResponse(new MemoryStream(data, writable: false),
                    200, "OK", "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\n");
            };
        }

        async Task Open(TabPage page, string host, string path)
        {
            page.Core!.Navigate(host + path);
            await WaitFor(page, path, token);
            await Idle(window, token);
            Check(page.Source?.GetLeftPart(UriPartial.Authority) == host, "The fixture retained its requested origin.");
        }

        async Task Filled(TabPage page, string extra, int count)
        {
            var result = $$"""
                (() => {
                  const candidate = document.querySelector('#candidate').value;
                  return candidate.length === {{StrongPasswords.Length}} && /[a-z]/.test(candidate) &&
                    /[A-Z]/.test(candidate) && /[0-9]/.test(candidate) && /[^a-zA-Z0-9]/.test(candidate) &&
                    window.inputEvents === {{count}} && ({{extra}});
                })()
                """;
            Check(await page.Execute(result) == "true", "The selected offer filled the expected synthetic password fields.");
        }

        async Task<bool> Offer(TabPage page, bool? expectFilled = null, int y = 19, Func<Task>? beforeSelection = null)
        {
            // CDP input reaches the renderer offscreen. The smoke invokes the same selection
            // command as the native menu item without relying on a desktop menu popup.
            var core = page.Core!;
            await Mouse("mousePressed", "left", 1);
            await Mouse("mouseReleased", "left", 0);
            await Mouse("mousePressed", "right", 2);
            await Mouse("mouseReleased", "right", 0);
            if (await page.StrongPasswordCommandForSmoke() is not { } use) return false;
            if (expectFilled is { } shouldFill)
            {
                if (beforeSelection != null) await beforeSelection();
                Check(await use() == shouldFill, "The selection command revalidated its original form and field.");
                Check(!await use(), "The selection command can be used only once.");
            }
            return true;

            async Task Mouse(string type, string button, int buttons) =>
                await core.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    JsonSerializer.Serialize(new { type, button, buttons, x = 35, y, clickCount = 1 })).WaitAsync(token);
        }

        static string Form(string controls, string method = "post", string action = "/submit") =>
            $"<form method='{method}' action='{action}'>{controls}<button>Create account</button></form>";
    }
}

internal sealed partial class TabPage
{
    internal Task<Func<Task<bool>>?> StrongPasswordCommandForSmoke()
    {
        if (!app.IsTest || Source?.IsLoopback != true || Core is not { } core)
            throw new InvalidOperationException("Strong password fixtures require a loopback test page.");
        return RequestStrongPasswordCommand(core, ++strongPasswordMenu, mainFrame: true);
    }
}
