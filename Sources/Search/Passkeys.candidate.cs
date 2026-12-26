// Generated from Sources/Search/Passkeys.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class Passkeys : NSObject
{
    public static ASAuthorizationWebBrowserPublicKeyCredentialManager.AuthorizationState access
    {
        get
        {
            return new ASAuthorizationWebBrowserPublicKeyCredentialManager().authorizationStateForPlatformCredentials;
        }
    }

    private static List<Action>? waiting;

    public static void ask(Action then)
    {
        ensure(then);
    }

    public static long asked = 0;

    public static Dictionary<string, Any> last = new Dictionary<string, Any> {  };

    private ASAuthorizationController? controller;

    private P256.KeyAgreement.PublicKey? prfKey;

    private string? token;

    private Action? answer;

    private string? withdrawn;

    public record struct Caller(WKSecurityOrigin origin, bool mainFrame, Uri? page, NSWindow? window, WKFrameInfo? frame = null)
    {
        public WKSecurityOrigin origin { get; init; } = origin;
        public bool mainFrame { get; init; } = mainFrame;
        public Uri? page { get; init; } = page;
        public NSWindow? window { get; init; } = window;
    }

    public record struct Offered(Data id, string name, string? provider)
    {
        public Data id { get; init; } = id;
        public string name { get; init; } = name;
        public string? provider { get; init; } = provider;
    }

    private record struct Waiting(string? token, string rp, string origin, ASPublicKeyCredentialClientData clientData, Dictionary<string, Any> body, Action answer, List<Offered> offered)
    {
        public string? token { get; init; } = token;
        public string rp { get; init; } = rp;
        public string origin { get; init; } = origin;
        public ASPublicKeyCredentialClientData clientData { get; init; } = clientData;
        public Dictionary<string, Any> body { get; init; } = body;
        public Action answer { get; init; } = answer;
    }

    private Dictionary<ObjectIdentifier, Waiting> conditional = new Dictionary<ObjectIdentifier, Waiting> {  };

    private static void changed(WKWebView? web)
    {
        NotificationCenter.@default.post(name: offeredChanged, @object: web);
    }

    private void finish(Dictionary<string, Any> value)
    {
        var answer = this.answer;
        clear();
        answer(value);
    }

    private void clear()
    {
        controller = null;
        token = null;
        answer = null;
        prfKey = null;
    }

    public static readonly string frameIndexScript = "if (window === window.top || window.parent !== window.top) return -1;\nconst frames = window.top.frames;\nfor (let i = 0; i < frames.length; i++) if (frames[i] === window) return i;\nreturn -1;";

    public static readonly string delegationScript = "const target = window.frames[index];\nif (!target) return false;\nconst frame = Array.from(document.querySelectorAll(\"iframe[allow]\")).find(f => f.contentWindow === target);\nif (!frame) return false;\nlet from;\ntry { from = new URL(frame.getAttribute(\"src\") || \"\", document.baseURI).origin; } catch (e) { return false; }\nif (from !== origin) return false;\n// The feature alone is the frame's own origin ('src'); a list must\n// name it, or everyone. Words that aren't origins are left out.\nreturn (frame.getAttribute(\"allow\") || \"\").split(\";\").some(part => {\n  const words = part.trim().split(/\\s+/);\n  if (words[0] !== \"publickey-credentials-get\") return false;\n  const list = words.slice(1);\n  return list.length === 0 || list.some(word => {\n    const lower = word.toLowerCase();\n    if (lower === \"*\" || lower === \"'src'\") return true;\n    try { return new URL(word).origin === origin; } catch (e) { return false; }\n  });\n});";
}

private struct CBOR
{
    public readonly List<byte> bytes;

    public long at = 0;

    public CBOR(List<byte> bytes)
    {
        this.bytes = bytes;
    }

    public byte? major
    {
        get
        {
            return ((at < bytes.count) ? (bytes[at] >> 5) : null);
        }
    }
}

internal sealed class PasskeyRelay : NSObject, WKScriptMessageHandlerWithReply
{
    public static readonly string name = "officePasskeys";

    public static readonly string asked = "search-passkeys-ask";

    public static readonly string answered = "search-passkeys-answer";
}
