// Generated from Sources/Search/AIEngine.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class AIEngine : ObservableObject
{
    public record struct Pin(string name, Uri url, string sha256, long size)
    {
        public string name { get; init; } = name;
        public Uri url { get; init; } = url;
        public string sha256 { get; init; } = sha256;
        public long size { get; init; } = size;
    }

    public record struct Offer(long version, Uri url, string sha256, long size)
    {
        public long version { get; init; } = version;
        public Uri url { get; init; } = url;
        public string sha256 { get; init; } = sha256;
        public long size { get; init; } = size;
    }

    public Offer? offered;

    public State state = State.absent;

    private static Uri folder
    {
        get
        {
            return Store.folder.appendingPathComponent("AI", isDirectory: true);
        }
    }

    private static Uri modelFile
    {
        get
        {
            return models.appendingPathComponent($"{(model.sha256)}.gguf");
        }
    }

    private static Uri engines
    {
        get
        {
            return folder.appendingPathComponent("Engine", isDirectory: true);
        }
    }

    private long? installedVersion
    {
        get
        {
            return engineFile.flatMap((__swiftArg3_0) => checked((long)(__swiftArg3_0.deletingLastPathComponent().lastPathComponent)));
        }
    }

    public bool available
    {
        get
        {
            return (AIEngine.supported && ((((offered != null) || (engineFile != null)) || ((Store.testing && (AIEngine.testEngine != null))))));
        }
    }

    private AIEngine()
    {
        refreshState();
    }

    private Task<void, Never>? installing;

    public long downloadSize
    {
        get
        {
            var modelNeeded = (FileManager.@default.fileExists(atPath: AIEngine.modelFile.path) ? 0 : AIEngine.model.size);
            var engineNeeded = (((offered.map((__swiftArg4_0) => (__swiftArg4_0.version > ((installedVersion ?? 0)))) ?? false)) ? ((offered?.size ?? 0)) : 0);
            return (modelNeeded + engineNeeded);
        }
    }

    public void cancelInstall()
    {
        installing?.cancel();
    }

    private pid_t pid = 0;

    private FileHandle? input;

    private FileHandle? output;

    private List<CheckedContinuation<void, Error>> readyWaiters = new List<CheckedContinuation<void, Error>> {  };

    private bool ready = false;

    private long nextID = 1;

    private Timer? idle;

    public record struct Stopped(string why) : LocalizedError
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

    private Task<void, Error>? starting;

    private long generation = 0;

    public void stop()
    {
        idle?.invalidate();
        if (!((pid != 0)))
        {
            return;
        }
        ended("Stopped.");
    }

    public (int pid, bool ready) running
    {
        get
        {
            return (pid, ready);
        }
    }
}

internal static class AIDownload
{
    public struct Failure : LocalizedError
    {
        public readonly string why;

        public Failure(string why)
        {
            this.why = why;
        }

        public string? errorDescription
        {
            get
            {
                return why;
            }
        }
    }
}
