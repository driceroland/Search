// Generated from Tests/SearchTests/HostPipeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HostPipeTests
{
    private Uri folder;

    private List<Uri> pids = new List<Uri> {  };

    private bool settle(TimeInterval seconds = 5, Func<bool> until)
    {
        var end = DateTimeOffset.UtcNow.addingTimeInterval(seconds);
        while ((DateTimeOffset.UtcNow < end))
        {
            if (until())
            {
                return true;
            }
            Thread.sleep(forTimeInterval: 0.02);
        }
        return until();
    }

    private HostPipe pipe(Uri script, Counter exits, Counter? messages = null)
    {
        var pipe = new HostPipe(program: script, origin: "chrome-extension://madeupmadeupmadeupmadeupmadeupma/");
        pipe.onExit = () => exits.bump();
        if ((messages is { } __swiftOptional3))
        {
            pipe.onMessage = (__swiftArg4_0) => __swiftOptional3.add(__swiftArg4_0);
        }
        return pipe;
    }

    private async Task<Task<Any?, Error>> waiting(HostPipe pipe)
    {
        var task = new Task(() => await pipe.readOne());
        await Task.sleep(nanoseconds: 100_000_000);
        return task;
    }

    private long baseline = 0;
}
