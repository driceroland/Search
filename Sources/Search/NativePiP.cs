using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private TaskCompletionSource<bool>? pictureRequest;
    internal bool InPicture => owner.Players.IsPictured(Tab.Id) || owner.Players.Holds.Held(Tab.Id);

    private string PictureEvents() => "\n" + $$"""
        ;(() => {
          if (window !== window.top) return;
          const picture = e => {
            if (e.isTrusted) window.chrome.webview.postMessage({channel:'{{channel}}', kind:'picture',
              value:e.type === 'enterpictureinpicture' ? 'entered' : 'left'});
          };
          document.addEventListener('enterpictureinpicture', picture, true);
          document.addEventListener('leavepictureinpicture', picture, true);
        })();
        """;

    // WebView2 serializes a JavaScript promise as an object, so answer only after
    // the browser has actually accepted or refused the user's request.
    internal async Task<bool> PictureInPicture()
    {
        if (Core is not { } core || !visible || pictureRequest != null || Loading) return false;
        var source = core.Source;
        var navigation = currentNavigationId;
        var request = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        var key = Guid.NewGuid().ToString("N");
        var on = JsonSerializer.Serialize(key + "on");
        var off = JsonSerializer.Serialize(key + "off");
        var failed = JsonSerializer.Serialize(key + "failed");
        void Answer(object? sender, CoreWebView2WebMessageReceivedEventArgs args)
        {
            if (disposed || navigation != currentNavigationId || args.Source != source) return;
            var message = args.WebMessageAsJson;
            if (message != on && message != off && message != failed) return;
            if (message != failed && !IsPeek) owner.Players.Picture(Tab.Id, message == on);
            request.TrySetResult(message != failed);
        }

        pictureRequest = request;
        owner.Players.Holds.Begin(Tab.Id);
        try
        {
            core.WebMessageReceived += Answer;
            var sent = await Execute($$"""
                (() => {
                  const send = state => window.chrome.webview.postMessage('{{key}}' + state);
                  Promise.resolve({{PageScripts.PictureInPicture}}).then(
                    ok => send(!ok ? 'failed' : document.pictureInPictureElement ? 'on' : 'off'),
                    () => send('failed'));
                  return true;
                })()
                """);
            if (sent == "true" && await request.Task.WaitAsync(TimeSpan.FromSeconds(3))) return true;
        }
        catch (Exception error) when (error is InvalidOperationException or COMException or TimeoutException) { }
        finally
        {
            pictureRequest = null;
            owner.Players.Holds.End(Tab.Id);
            app.MediaKeysSettingChanged();
            if (!disposed)
            {
                try { core.WebMessageReceived -= Answer; }
                catch (Exception error) when (error is InvalidOperationException or COMException) { }
            }
            owner.RefreshPlayers();
        }
        if (!disposed && visible && navigation == currentNavigationId)
            owner.Status("Use the video's context menu to open Picture in picture.");
        return false;
    }
}
