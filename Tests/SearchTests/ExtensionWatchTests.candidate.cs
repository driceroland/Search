// Generated from Tests/SearchTests/ExtensionWatchTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionWatchTests
{
    private sealed class Context
    {
        public List<Dictionary<string, Any>> told = new List<Dictionary<string, Any>> {  };

        public bool alive = true;
    }

    private GroupWatch.Shape shape(long id, string name, bool collapsed = false)
    {
        return new GroupWatch.Shape(id: new UUID(uuid: (checked((byte)(id)), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)), name: name, collapsed: collapsed);
    }

    private sealed class Groups
    {
        public long reads = 0;

        public List<Action> deferred = new List<Action> {  };
    }

    private sealed class Idle
    {
        public List<(TimeInterval delay, Action work, bool cancelled)> scheduled = new List<(TimeInterval delay, Action work, bool cancelled)> {  };

        public long observing = 0;

        public long stoppedObserving = 0;

        public List<(TimeInterval delay, Action work, bool cancelled)> pending
        {
            get
            {
                return scheduled.filter((__swiftArg1_0) => (!__swiftArg1_0.cancelled));
            }
        }

        public void tick()
        {
            pending.last?.work();
        }
    }

    [global::Xunit.Fact]
    public void testNothingIsScheduledOrObservedForIdlenessWhileNobodyListens()
    {
        var idle = new Idle();
        global::Xunit.Assert.False(idle.watch.isRunning);
        global::Xunit.Assert.True(idle.scheduled.isEmpty);
        ((Action)(() => { var __swiftActual2 = idle.observing; var __swiftExpected2 = 0; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }
}
