// Generated from Sources/Search/WebMIDI.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class WebMIDI : NSObject, WKScriptMessageHandlerWithReply
{
    public static readonly string bridge = "(() => {\n  const handler = window.webkit?.messageHandlers?.searchMIDI;\n  if (!handler || !isSecureContext || top !== window) return;\n  // Read here, in Search's world, where the page can't stand in for it.\n  const activation = navigator.userActivation;\n  window.addEventListener('search-midi-request', async event => {\n    let message;\n    try { message = JSON.parse(event.detail); } catch { return; }\n    if (!message || typeof message.id !== 'string' || typeof message.token !== 'string') return;\n    const { id, action, token } = message;\n    const response = { id };\n    // Asking needs a click or a key press on the page, as Safari's and\n    // Chrome's permission prompts do: a page can't raise the sheet by itself.\n    if (action === 'request' && !activation?.isActive) {\n      response.error = 'NotAllowedError';\n      window.dispatchEvent(new CustomEvent('search-midi-response', { detail: JSON.stringify(response) }));\n      return;\n    }\n    try { response.value = await handler.postMessage({ action, token }); }\n    catch (error) { response.error = String(error); }\n    window.dispatchEvent(new CustomEvent('search-midi-response', { detail: JSON.stringify(response) }));\n  });\n})();";

    public static readonly string key = "sites.midi";

    public static bool offered(bool shy)
    {
        return ((!shy) && Shared.prefs.webMIDI);
    }

    public static void install(WKUserContentController on)
    {
        on.addScriptMessageHandler(new WebMIDI(), contentWorld: Web.world, name: "searchMIDI");
    }

    public static void uninstall(WKUserContentController from)
    {
        from.removeScriptMessageHandler(forName: "searchMIDI", contentWorld: Web.world);
    }

    public static void reset(WKWebView? web)
    {
        if (!((web is { } __swiftOptional1)))
        {
            return;
        }
        refused.removeObject(forKey: __swiftOptional1);
        end(__swiftOptional1);
    }
}

private sealed class MIDIInputSession
{
    public readonly string token;

    public readonly string origin;

    private Dictionary<MIDIEndpointRef, Dictionary<string, string>> devices = new Dictionary<MIDIEndpointRef, Dictionary<string, string>> {  };

    private List<Dictionary<string, Any>> events = new List<Dictionary<string, Any>> {  };

    private WebMIDI.Reply? waiting;

    public MIDIInputSession(string token, string origin)
    {
        this.token = token;
        this.origin = origin;
    }

    public void stop()
    {
        if ((sheet is { } __swiftOptional5))
        {
            __swiftOptional5.sheetParent?.endSheet(__swiftOptional5);
        }
        if ((client != 0))
        {
            new MIDIClientDispose(client);
        }
        client = 0;
        port = 0;
        devices.removeAll();
        waiting(null, "AbortError");
        waiting = null;
    }

    public void next(WebMIDI.Reply reply)
    {
        if (!((port != 0) && (waiting == null)))
        {
            return reply(null, "InvalidStateError");
        }
        waiting = reply;
        flush();
    }
}
