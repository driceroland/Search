// Generated from Tests/SearchTests/SleepPowerTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SleepPowerTests
{
    private Dictionary<string, Any?> saved = new Dictionary<string, Any?> {  };

    private Dictionary<SleepPace, TimeInterval> waits(bool switchOn, bool lowPower)
    {
        Store.settings.set(switchOn, forKey: Motion.lightKey);
        Motion.testLowPower = lowPower;
        Dictionary<SleepPace, TimeInterval> waits = new Dictionary<SleepPace, TimeInterval> {  };
        foreach (var pace in SleepPace.allCases)
        {
            Store.settings.set(pace.rawValue, forKey: SleepPace.key);
            waits[pace] = Browser.sleepAfter;
        }
        return waits;
    }
}
