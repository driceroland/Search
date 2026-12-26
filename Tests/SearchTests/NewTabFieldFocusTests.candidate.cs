// Generated from Tests/SearchTests/NewTabFieldFocusTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class NewTabFieldFocusTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private NSApplication.ActivationPolicy? activationPolicy;

    private Action? restorePrefs;

    [global::Xunit.Fact]
    public async Task testSwipingPastNewTabFromNewSpaceLeavesNoFieldFocused()
    {
        await withBlankInLastSpace((browser, window, blank) => { var home = browser.spaceID; stroke((-160)); await until(() => ((browser.activeID == blank.id) && fieldHasTheKeys(window))); await openNewSpace(browser, @in: window); stroke(160); stroke(160); var content = (window.contentView ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")); await until(() => ((browser.spaceID == home) && (findField(@in: content) == null))); global::Xunit.Assert.False(fieldHasTheKeys(window)); });
    }

    private void stroke(double distance)
    {
        var swipe = SpaceSwipe.shared;
        swipe.began();
        swipe.moved(along: distance);
        swipe.ended();
    }

    private AddressField.Field? findField(NSView @in)
    {
        return findFields(@in: @in).first;
    }
}
