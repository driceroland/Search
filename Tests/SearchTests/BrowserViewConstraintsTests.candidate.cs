// Generated from Tests/SearchTests/BrowserViewConstraintsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class BrowserViewConstraintsTests
{
    private BrowserView view()
    {
        var slot = new WindowSlot(new Browser(@record: new WindowRecord()));
        var view = (slot.shown.first ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        view.updateConstraintsForSubtreeIfNeeded();
        return view;
    }

    private void nextTurn()
    {
        var done = expectation(description: "one turn");
        DispatchQueue.main.async(() => done.fulfill());
        wait(@for: new[] { done }, timeout: 2);
    }

    [global::Xunit.Fact]
    public void testOutsideLayoutItIsMarkedAtOnce()
    {
        var view = view();
        view.needsUpdateConstraints = false;
        view.needsUpdateConstraints = true;
        global::Xunit.Assert.True(view.needsUpdateConstraints);
    }

    [global::Xunit.Fact]
    public void testInsideLayoutItWaitsForTheNextTurn()
    {
        var view = view();
        view.needsUpdateConstraints = false;
        view.duringLayout(() => { view.needsUpdateConstraints = true; view.needsUpdateConstraints = true; });
        global::Xunit.Assert.False(view.needsUpdateConstraints);
        nextTurn();
        global::Xunit.Assert.True(view.needsUpdateConstraints);
    }
}
