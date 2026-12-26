// Generated from Sources/DevToolsFull/DeveloperWorkers.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperWorker
{
    public record struct Script(string id, string url)
    {
        public string id { get; init; } = id;
        public string url { get; init; } = url;
    }

    public readonly string id;

    public readonly string url;

    public readonly string name;

    public readonly string? parentID;

    public readonly bool paused;

    public readonly List<Script> scripts;

    public DeveloperWorker(string id, string url, string name = "", string? parentID = null, bool paused = false, List<Script> scripts = new List<Script> {  })
    {
        this.id = id;
        this.url = url;
        this.name = name;
        this.parentID = parentID;
        this.paused = paused;
        this.scripts = scripts;
    }

    public static string resourceFrame(string target, string script)
    {
        return ((target + "|") + script);
    }

    public static readonly string scriptType = "WorkerScript";
}

partial class DeveloperToolsSession
{
    public DeveloperWorker? worker(string? targetID)
    {
        if (!((targetID is { } __swiftOptional3)))
        {
            return null;
        }
        return workers.first((__swiftArg4_0) => (__swiftArg4_0.id == __swiftOptional3));
    }
}
