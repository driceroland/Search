using System.Text;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseMessageCodes(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && Uri.TryCreate(origin, UriKind.Absolute, out var fixture) && fixture.IsLoopback,
            "Message-code fixtures require a loopback test origin.");
        var https = new UriBuilder(origin) { Scheme = Uri.UriSchemeHttps }.Uri.GetLeftPart(UriPartial.Authority);
        var http = new UriBuilder(origin) { Scheme = Uri.UriSchemeHttp }.Uri.GetLeftPart(UriPartial.Authority);
        const string prefix = "/message-code-";
        const string otp = "<input id='candidate' autocomplete='one-time-code'>";
        const string empty = "document.querySelector('#candidate').value === ''";
        const string filled = "document.querySelector('#candidate').value === '074239' && window.inputEvents === 0";
        var saved = (app.Prefs.OffersMessageCodes, app.Prefs.PrivateTabsInSeparateWindow);
        var workspace = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession
        {
            Width = 900, Height = 680, SpaceId = workspace.Id, Spaces = [workspace]
        }, show: false);
        window.ShowInTaskbar = false;
        window.Show();
        var reads = 0;
        var submits = 0;
        string? clipboard = "Your Example verification code is: 074239. Do not share it.";
        try
        {
            var tab = window.Active!;
            var page = window.GetPage(tab);
            await page.StartAsync().WaitAsync(token);
            Intercept(page.Core!);
            page.UseMessageCodeClipboardForSmoke(Read);
            window.RefreshPreferences();
            window.Activate();
            await Idle(window, token);
            Check(window.IsActive, "The message-code fixture has the foreground window.");

            app.Prefs.OffersMessageCodes = false;
            await Open(page, https, "eligible");
            Check(await Offer(page) is null && reads == 0, "Turning off message codes removes the command and clipboard access.");

            app.Prefs.OffersMessageCodes = true;
            await Open(page, https, "eligible");
            await page.Execute("const box = document.querySelector('#candidate'); box.focus(); " +
                "box.dispatchEvent(new MouseEvent('contextmenu', {bubbles:true}));");
            Check(await page.Execute("typeof searchMessageCodes === 'undefined'") == "true" &&
                await page.MessageCodeCommandForSmoke() is null, "Page script cannot manufacture a message-code offer.");

            Check(await Offer(page) is not null && reads == 0 && await page.Execute(empty) == "true",
                "Opening or dismissing the offer does not read the clipboard or fill a field.");
            Check(await Offer(page) is { } && reads == 0, "The focused one-time-code field offers the command again.");

            var use = (await Offer(page))!;
            Check(await use() && reads == 1 && await page.Execute(filled) == "true",
                "Selecting the command reads the synthetic clipboard once and fills only the code.");
            Check(!await use() && reads == 1, "A selected message-code offer cannot be replayed.");

            await Open(page, https, "eligible");
            clipboard = "The order number is 074239.";
            Check(!await (await Offer(page))!() && reads == 2 && await page.Execute(empty) == "true",
                "The selection does not paste unrelated clipboard text.");
            clipboard = "074239";

            foreach (var path in new[] { "unmarked", "password", "mixed", "readonly", "disabled", "hidden", "occupied", "cells", "iframe" })
            {
                await Open(page, https, path);
                Check(await Offer(page) is null && reads == 2, "The offer is absent in message-code fixture " + path);
            }

            await Open(page, https, "pattern");
            Check(!await (await Offer(page))!() && reads == 3 && await page.Execute(empty) == "true",
                "A pasted code must satisfy the field's pattern.");

            await Open(page, https, "eligible");
            use = (await Offer(page))!;
            await page.Execute("const box = document.querySelector('#candidate'); " +
                "box.replaceWith(box.cloneNode()); document.querySelector('#candidate').focus();");
            Check(!await use() && reads == 3 && await page.Execute(empty) == "true",
                "Selection cannot read the clipboard for a replaced field.");

            use = (await Offer(page))!;
            await Open(page, https, "different");
            Check(!await use() && reads == 3 && await page.Execute(empty) == "true",
                "Selection cannot read the clipboard after navigation.");

            use = (await Offer(page))!;
            await page.Execute("history.pushState({}, '', '#new'); history.replaceState({}, '', location.pathname);");
            await Idle(window, token);
            Check(!await use() && reads == 3 && await page.Execute(empty) == "true",
                "A same-document address change invalidates the open offer even after returning to the same URL.");

            use = (await Offer(page))!;
            app.Prefs.OffersMessageCodes = false;
            Check(!await use() && reads == 3, "Turning off message codes invalidates an open offer.");
            app.Prefs.OffersMessageCodes = true;

            use = (await Offer(page))!;
            window.OpenTab(Address.Blank);
            Check(!await use() && reads == 3, "Selecting another tab invalidates the open offer.");
            window.Select(tab);

            await Open(page, http, "insecure");
            Check(await Offer(page) is null && reads == 3, "The offer is absent on insecure HTTP pages.");

            await Open(page, https, "native");
            var menu = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            var web = page.Core!;
            web.ContextMenuRequested += SelectCode;
            try
            {
                await RightClick(page);
                Check(await menu.Task.WaitAsync(TimeSpan.FromSeconds(4), token),
                    "The native WebView2 edit menu offers the verification code command.");
                for (var i = 0; i < 80 && await page.Execute(filled) != "true"; i++)
                    await Task.Delay(25, token);
                Check(reads == 4 && await page.Execute(filled) == "true",
                    "The native menu selection reads once and inserts the code without submitting.");
            }
            finally { web.ContextMenuRequested -= SelectCode; }

            async void SelectCode(object? sender, CoreWebView2ContextMenuRequestedEventArgs args)
            {
                using var hold = args.GetDeferral();
                try
                {
                    // Hold the real WebView2 menu open until the asynchronous field check
                    // adds our item. Let WebView2 dispatch its normal CustomItemSelected event.
                    for (var i = 0; i < 64; i++)
                    {
                        var command = args.MenuItems.FirstOrDefault(item => item.Label == MessageCodeTarget.MenuLabel);
                        if (command != null)
                        {
                            Check(!page.CanUseInspector || args.MenuItems.Count(item => item.Label == "Inspect Element") == 1,
                                "Inspect Element coexists with the verification code command.");
                            args.SelectedCommandId = command.CommandId;
                            menu.TrySetResult(true);
                            return;
                        }
                        await Task.Delay(25, token);
                    }
                    menu.TrySetResult(false);
                }
                catch (Exception error) { menu.TrySetException(error); }
                finally { args.Handled = true; }
            }

            app.Prefs.PrivateTabsInSeparateWindow = false;
            var privateTab = window.OpenTab(Address.Blank, isPrivate: true);
            var privatePage = window.GetPage(privateTab);
            await privatePage.StartAsync().WaitAsync(token);
            Intercept(privatePage.Core!);
            window.RefreshPreferences();
            await Open(privatePage, https, "eligible");
            Check(await Offer(privatePage) is null && reads == 4, "The offer is absent in private tabs.");
            Check(submits == 0, "The message-code command never submits the fixture form.");
        }
        finally
        {
            window.CloseRequested();
            (app.Prefs.OffersMessageCodes, app.Prefs.PrivateTabsInSeparateWindow) = saved;
        }

        string? Read()
        {
            reads++;
            return clipboard;
        }

        void Intercept(CoreWebView2 core)
        {
            core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
                CoreWebView2WebResourceRequestSourceKinds.All);
            core.WebResourceRequested += (_, args) =>
            {
                var address = new Uri(args.Request.Uri);
                if (args.Request.Method != "GET") submits++;
                var control = address.AbsolutePath switch
                {
                    prefix + "native" or prefix + "eligible" or prefix + "different" or prefix + "insecure" or prefix + "framed" => otp,
                    prefix + "unmarked" => "<input id='candidate' name='verification_code' inputmode='numeric' maxlength='6'>",
                    prefix + "password" => otp.Replace("one-time-code", "current-password"),
                    prefix + "mixed" => otp.Replace("one-time-code", "one-time-code current-password"),
                    prefix + "readonly" => otp.Replace("<input", "<input readonly"),
                    prefix + "disabled" => "<fieldset disabled>" + otp + "</fieldset>",
                    prefix + "hidden" => otp.Replace("<input", "<input aria-hidden='true'"),
                    prefix + "occupied" => otp.Replace("<input", "<input value='583201'"),
                    prefix + "pattern" => otp.Replace("<input", "<input pattern='[9][0-9]{5}'"),
                    prefix + "cells" => otp.Replace("<input", "<input maxlength='1'"),
                    prefix + "iframe" => "<iframe src='" + prefix + "framed' style='border:0'></iframe>",
                    _ => ""
                };
                var html = "<!doctype html><meta charset='utf-8'>" +
                    "<style>body{margin:0} input{box-sizing:border-box;display:block;width:220px;height:38px}</style>" +
                    "<form method='post' action='" + prefix + "submit' oninput='this.requestSubmit()'>" + control +
                    "<button>Verify</button></form><script>window.inputEvents = 0; addEventListener('input', () => inputEvents++);" +
                    (address.AbsolutePath == prefix + "native" ? "" : "addEventListener('contextmenu', event => event.preventDefault());") +
                    "</script>";
                args.Response = core.Environment.CreateWebResourceResponse(new MemoryStream(Encoding.UTF8.GetBytes(html), writable: false),
                    200, "OK", "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\n");
            };
        }

        async Task Open(TabPage page, string host, string path)
        {
            page.Core!.Navigate(host + prefix + path);
            await WaitFor(page, prefix + path, token);
            await Idle(window, token);
            Check(page.Source?.GetLeftPart(UriPartial.Authority) == host, "The message-code fixture retained its requested origin.");
        }

        async Task<Func<Task<bool>>?> Offer(TabPage page)
        {
            await RightClick(page);
            return await page.MessageCodeCommandForSmoke();
        }

        async Task RightClick(TabPage page)
        {
            page.FocusPage();
            await Idle(window, token);
            await Mouse("mousePressed", "left", 1);
            await Mouse("mouseReleased", "left", 0);
            await Mouse("mousePressed", "right", 2);
            await Mouse("mouseReleased", "right", 0);

            async Task Mouse(string type, string button, int buttons) =>
                await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    JsonSerializer.Serialize(new { type, button, buttons, x = 35, y = 19, clickCount = 1 })).WaitAsync(token);
        }
    }
}

internal sealed partial class TabPage
{
    internal void UseMessageCodeClipboardForSmoke(Func<string?> read)
    {
        if (!app.IsTest) throw new InvalidOperationException("Message-code fixtures require Search's test profile.");
        messageCodeClipboardForTest = read;
    }

    internal Task<Func<Task<bool>>?> MessageCodeCommandForSmoke()
    {
        if (!app.IsTest || Source?.IsLoopback != true || Core is not { } core)
            throw new InvalidOperationException("Message-code fixtures require a loopback test page.");
        return RequestMessageCodeCommand(core, ++messageCodeMenu, ReadMessageCodeClipboard, new { x = 35, y = 19 });
    }
}
