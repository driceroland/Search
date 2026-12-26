// Generated from Sources/DevToolsFull/DeveloperGlobalListeners.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperGlobalListenersPane : View
{
    public DeveloperGlobalListenersPane() { }

    public DeveloperToolsSession session;

    private List<DeveloperToolsSession.EventListener> listeners = new List<DeveloperToolsSession.EventListener> {  };

    private long? revision;

    private long refresh = 0;
}
