// Generated from Tests/SearchTests/OneWindowGlideTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class OneWindowGlideTests
{
    private List<Browser> opened = new List<Browser> {  };

    private bool? motion;

    [global::Xunit.Fact]
    public void testGoToThePreviousProfilesSpaceSlidesItsRowsInFromTheLeft()
    {
        var next = goToAnotherProfile(reduced: false, back: true);
        ((Action)(() => { var __swiftActual2 = next.spaceSwipe; var __swiftExpected2 = ((-SpaceSwipe.page)(next) * SpaceSwipe.profileGap); global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testGoToAnotherProfilesSpaceWithReducedMotionDoesNotSlide()
    {
        var next = goToAnotherProfile(reduced: true);
        ((Action)(() => { var __swiftActual3 = next.spaceSwipe; var __swiftExpected3 = 0; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }
}
