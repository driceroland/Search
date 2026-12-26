// Generated from Sources/Search/ExtensionWorkerRecovery.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class ExtensionWorkerRecovery
{
    private Dictionary<string, Handler> handlers = new Dictionary<string, Handler> {  };

    private Dictionary<string, WeakContext> contexts = new Dictionary<string, WeakContext> {  };

    private Dictionary<string, Background> backgrounds = new Dictionary<string, Background> {  };

    private Dictionary<string, long> generations = new Dictionary<string, long> {  };

    private record struct Observation(Guid? lifetime, Action<long?> reply)
    {
        public Action<long?> reply { get; init; } = reply;
    }

    private Dictionary<string, Dictionary<string, Observation>> waiting = new Dictionary<string, Dictionary<string, Observation>> {  };

    public static readonly long observerLimit = 4096;

    private sealed class WeakContext
    {
        public WeakContext(WKWebExtensionContext value)
        {
            this.value = value;
        }
    }

    private sealed class Background
    {
        public Background(WKWebView view)
        {
            this.view = view;
        }
    }

    public long generation(string @for)
    {
        return generations(@for, @default: 0);
    }

    public void attach(WKUserContentController controller)
    {
        if (!((!controllers.contains)(controller)))
        {
            return;
        }
        controllers.add(controller);
        foreach (var handler in handlers.values)
        {
            handler.attach(controller);
        }
    }

    public async Task<long?> observe(string id, long generation, string token)
    {
        return await withCheckedContinuation((done) => observe(id, generation: generation, token: token, lifetime: lifetime(@for: id), (__swiftArg3_0) => done.resume(returning: __swiftArg3_0)));
    }

    public void cancel(string id, string token)
    {
        waiting[id]?.removeValue(forKey: token)?.reply(null);
        if ((waiting[id]?.isEmpty == true))
        {
            waiting[id] = null;
        }
    }

    private sealed class Sentinel
    {
        public readonly Action gone;

        public Sentinel(Action gone)
        {
            this.gone = gone;
        }
    }

    private sealed class Handler : NSObject, WKScriptMessageHandlerWithReply
    {
        public readonly string id;

        public readonly WKContentWorld world;

        public readonly ExtensionPageScript.Handler pageScript;

        public void attach(WKUserContentController controller)
        {
            controller.addScriptMessageHandler(this, contentWorld: world, name: "searchWorkerRecovery");
            pageScript.attach(controller);
        }

        public void detach(WKUserContentController controller)
        {
            controller.removeScriptMessageHandler(forName: "searchWorkerRecovery", contentWorld: world);
            pageScript.detach(controller);
        }
    }
}
