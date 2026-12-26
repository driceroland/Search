// Generated from Sources/Search/ExtensionPageScript.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ExtensionPageScript
{
    public static readonly string handlerName = "searchPageScript";

    public record struct Refused(string why) : LocalizedError
    {
        public string why { get; init; } = why;
        public string? errorDescription
        {
            get
            {
                return why;
            }
        }
    }

    public sealed class Handler : NSObject, WKScriptMessageHandlerWithReply
    {
        public readonly string id;

        public readonly WKContentWorld world;

        public void attach(WKUserContentController controller)
        {
            controller.addScriptMessageHandler(this, contentWorld: world, name: ExtensionPageScript.handlerName);
        }

        public void detach(WKUserContentController controller)
        {
            controller.removeScriptMessageHandler(forName: ExtensionPageScript.handlerName, contentWorld: world);
        }
    }
}
