// Generated from Tests/SearchTests/SharedPinsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SharedPinsTests
{
    private PinDef def(string letter, bool? listed = null)
    {
        return new PinDef(id: Guid.NewGuid(), letter: letter, home: $"https://{(letter.lowercased())}.example/", title: letter, name: null, listed: listed);
    }

    [global::Xunit.Fact]
    public void testWithSharedPinsHiddenARowSaysNothingAboutThem()
    {
        global::Xunit.Assert.Null(Pins.sharedToWrite(new[] { def("M") }, showing: false));
    }
}

public sealed class SharedPinLandingTests
{
    [global::Xunit.Fact]
    public async Task testAPreloadedEmptySpaceOpensOnItsFirstPinWithTheSettingOff()
    {
        await withSharedPin(reuse: false, (browser, pin) => { var front = await landing(@in: browser, preloadedWith: false); global::Xunit.Assert.NotNull(pin.pinID); ((Action)(() => { var __swiftActual2 = front?.pinID; var __swiftExpected2 = pin.pinID; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))(); });
    }

    private Space addSpace(string name, Browser to, bool sharesSignIns = true)
    {
        var space = new Space(id: Guid.NewGuid(), name: name, colour: 1, sharesSignIns: sharesSignIns);
        Spaces.known[space.id] = space;
        to.spaces.append(space);
        return space;
    }
}
