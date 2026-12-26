// Generated from Sources/DevToolsFull/DeveloperFilmstrip.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperFilmstripRecorder
{
    public List<(DateTimeOffset time, string jpeg)> images = new List<(DateTimeOffset time, string jpeg)> {  };

    private List<byte>? last;

    private Task<void, Never>? task;

    public readonly Duration interval;

    private readonly double imageWidth;

    private readonly long imageLimit;

    public void stop()
    {
        task?.cancel();
        task = null;
    }
}
