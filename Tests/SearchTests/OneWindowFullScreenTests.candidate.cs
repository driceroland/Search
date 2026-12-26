// Generated from Tests/SearchTests/OneWindowFullScreenTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class OneWindowFullScreenTests
{
    public sealed class Stand : NSWindow
    {
        public bool full = false;

        public bool shown = false;

        public bool outWhileFull = false;

        public List<bool> turns = new List<bool> {  };

        public bool holding = false;

        private Action? held;

        public void finish()
        {
            var run = held;
            held = null;
            run();
        }
    }
}
