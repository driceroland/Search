// Generated from Sources/Search/ExtensionNative.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ExtensionNative
{
    public static string since(DateTimeOffset start, DateTimeOffset now = DateTimeOffset.UtcNow)
    {
        return new String(format: "%.2f s", now.timeIntervalSince(start));
    }

    public static Dictionary<string, (DateTimeOffset at, string why)> processEnds = new Dictionary<string, (DateTimeOffset at, string why)> {  };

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

    public static async Task<Any?> send(Any message, string to, string from)
    {
        var program = host(to, @for: from);
        var pipe = new HostPipe(program: program, origin: $"chrome-extension://{(from)}/", wholeGroup: false);
        pipe.start();
        try
        {
            return await pipe.request(message);
        }
        finally
        {
            pipe.stop();
        }
    }

    public static void stopAll()
    {
        HostPipe.stopAll();
    }

    private static class Live
    {
        public static void keep(HostPipe pipe, WKWebExtension.MessagePort @for, string of, string name, DateTimeOffset started)
        {
            pipes[new ObjectIdentifier(pipe)] = (pipe, @for, of, false, name, started);
            var previous = pipe.onExit;
            pipe.onExit = () => { previous(); DispatchQueue.main.async(() => { pipes[new ObjectIdentifier(pipe)] = null; }); };
        }
    }
}
