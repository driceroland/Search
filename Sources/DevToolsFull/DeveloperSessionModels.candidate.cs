// Generated from Sources/DevToolsFull/DeveloperSessionModels.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperSessionModels
{
    private record struct Key(ObjectIdentifier session, ObjectIdentifier model)
    {
        public ObjectIdentifier session { get; init; } = session;
        public ObjectIdentifier model { get; init; } = model;
    }

    private record struct Entry(AnyObject model)
    {
        public AnyObject model { get; init; } = model;
    }

    private static Dictionary<Key, Entry> entries = new Dictionary<Key, Entry> {  };
}
