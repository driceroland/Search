// Generated from Sources/DevToolsFull/DeveloperToolsWindow.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperToolsWindow : NSObject, NSWindowDelegate
{
    private NSWindow? window;

    private bool dismissing = false;

    public void show(AnyView content, DeveloperToolsContext context)
    {
        host.context = context;
        host.hosting.rootView = content;
        var window = (this.window ?? make());
        var session = context.session;
        window.title = ("DevTools - " + ((session.address?.absoluteString ?? session.host)));
        if ((!window.isVisible))
        {
            window.makeKeyAndOrderFront(null);
        }
    }

    public void dismiss()
    {
        if (!((window is { } __swiftOptional2)))
        {
            return;
        }
        dismissing = true;
        __swiftOptional2.close();
        dismissing = false;
        __swiftOptional2.@delegate = null;
        this.window = null;
        host.context = null;
        host.hosting.rootView = new AnyView(new EmptyView());
    }
}
