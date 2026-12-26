namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePrivateVeil(App app, BrowserWindow window, string origin, CancellationToken token)
    {
        var host = Curtain.Host(new Uri(origin))!;
        var saved = app.Curtain.Css(host);
        var page = window.GetPage(window.OpenTab(origin + "/hide-private", isPrivate: true));
        await WaitFor(page, "/hide-private", token);
        await page.Execute("document.body.innerHTML='<div id=card style=\"position:fixed;inset:10px\">Card</div>'");
        await page.PickElement();
        await VeilMouse(page, 60, 55);
        await WaitForDocumentCheck(page, "getComputedStyle(document.getElementById('card')).display === 'none'",
            "A private pick affects this document.", token);
        Check(page.HiddenHere(host).Single().Selector == "#card" && app.Curtain.Css(host) == saved,
            "Private picks never reach the site's saved list.");
        await page.Execute("location.href='/hide-new-document'");
        await WaitFor(page, "/hide-new-document", token);
        Check(!page.Picking && page.HiddenHere(host).Count == 0 && app.Curtain.Css(host) == saved,
            "Private picks end with their document.");
    }
}
