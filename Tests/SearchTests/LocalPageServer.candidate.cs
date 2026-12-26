// Generated from Tests/SearchTests/LocalPageServer.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

internal sealed class LocalPageServer
{
    public record struct Page(string status, string type, string body, bool withoutLength, bool slowly, Data? bytes, string? authorization, string realm, Dictionary<string, string> headers, DispatchSemaphore? beforeHeaders);

    private readonly int socket;

    private readonly DispatchSourceRead source;

    private List<string> asked = new List<string> {  };

    private Dictionary<string, string> heads = new Dictionary<string, string> {  };

    private Dictionary<string, long> sentBodies = new Dictionary<string, long> {  };

    private bool stopped = false;

    private readonly Dictionary<string, Page> pages;

    public readonly ushort port;

    public List<string> requests
    {
        get
        {
            @lock.@lock();
            try
            {
                return asked;
            }
            finally
            {
                @lock.unlock();
            }
        }
    }

    public long bytesSent(string path)
    {
        @lock.@lock();
        try
        {
            return (sentBodies[path] ?? 0);
        }
        finally
        {
            @lock.unlock();
        }
    }

    public void stop()
    {
        @lock.@lock();
        var first = (!stopped);
        stopped = true;
        @lock.unlock();
        if (!(first))
        {
            return;
        }
        source.cancel();
        shutdown(socket, SHUT_RDWR);
        Darwin.close(socket);
    }
}
