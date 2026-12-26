// Generated from Sources/DevToolsFull/DeveloperServiceWorkers.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperServiceWorkers
{
}

internal record struct DeveloperWorkerRegistration
{
    public record struct Worker(string role, string state, string scriptURL)
    {
        public string role { get; init; } = role;
        public string state { get; init; } = state;
        public string scriptURL { get; init; } = scriptURL;
    }

    public readonly string scope;

    public readonly List<Worker> workers;

    public readonly bool controlsPage;

    public readonly string updateViaCache;

    public readonly bool subscribed;

    public readonly bool syncSupported;

    public string id
    {
        get
        {
            return scope;
        }
    }

    public Worker? active
    {
        get
        {
            return workers.first((__swiftArg1_0) => (__swiftArg1_0.role == "active"));
        }
    }

    public Worker? waiting
    {
        get
        {
            return workers.first((__swiftArg2_0) => (__swiftArg2_0.role == "waiting"));
        }
    }

    public Worker? installing
    {
        get
        {
            return workers.first((__swiftArg3_0) => (__swiftArg3_0.role == "installing"));
        }
    }
}

internal sealed class DeveloperServiceWorkerReloads : ObservableObject
{
    private static readonly string key = "developerTools.serviceWorkers.updateOnReload";

    private NSKeyValueObservation? observation;
}
