// Generated from Tests/SearchTests/MediaKeysKeeperTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class MediaKeysKeeperTests
{
    public sealed class FakeTab : HandsKeysBack
    {
        public long handed = 0;

        public void handBack()
        {
            handed += 1;
        }
    }

    private (MediaKeysKeeper, Action) keeper(bool active, bool keepsInBackground = false)
    {
        var on = active;
        var keeper = new MediaKeysKeeper(watching: false);
        keeper.active = () => on;
        keeper.keepsInBackground = () => keepsInBackground;
        return (keeper, () => on.toggle());
    }
}
