// Generated from Tests/SearchTests/LocalDownloadServer.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

internal sealed class LocalDownloadServer
{
    private record struct Request(string path, string? range, string? cookie)
    {
        public string path { get; init; } = path;
        public string? range { get; init; } = range;
        public string? cookie { get; init; } = cookie;
    }

    private readonly int socket;

    private readonly DispatchSourceRead source;

    private List<Request> requests = new List<Request> {  };

    private List<string> completedPaths = new List<string> {  };

    private bool stopped = false;

    private readonly Data payload;

    public readonly ushort port;

    public long count(string path)
    {
        requestsLock.@lock();
        try
        {
            return requests.filter((__swiftArg2_0) => (__swiftArg2_0.path == path)).count;
        }
        finally
        {
            requestsLock.unlock();
        }
    }

    public long completed(string path)
    {
        requestsLock.@lock();
        try
        {
            return completedPaths.filter((__swiftArg5_0) => (__swiftArg5_0 == path)).count;
        }
        finally
        {
            requestsLock.unlock();
        }
    }

    public Data expectedBytes()
    {
        return payload;
    }

    public void stop()
    {
        requestsLock.@lock();
        var shouldStop = (!stopped);
        stopped = true;
        requestsLock.unlock();
        if (!(shouldStop))
        {
            return;
        }
        cancelTransferGate.signal();
        source.cancel();
        shutdown(socket, SHUT_RDWR);
        Darwin.close(socket);
    }
}
