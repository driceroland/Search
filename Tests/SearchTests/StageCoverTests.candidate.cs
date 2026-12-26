// Generated from Tests/SearchTests/StageCoverTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class StageCoverTests
{
    private sealed class Shown : ObservableObject
    {
        public Search.Tab tab;

        public Shown(Search.Tab tab)
        {
            this.tab = tab;
        }
    }

    private struct Stage : View
    {
        public Shown shown;

        public View body
        {
            get
            {
                return new Page(tab: shown.tab, holdsPage: false).frame(width: 200, height: 150);
            }
        }
    }
}
