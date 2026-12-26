// Generated from Tests/SearchTests/SidePanelPrivacyTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SidePanelPrivacyTests
{
    [global::Xunit.Fact]
    public void testThePrivateTabAndTheSwitchDecideIt()
    {
        global::Xunit.Assert.True((Browser.holdsPanel(shy: true, letIn: false)), "a private tab, an extension not let in: held back");
        global::Xunit.Assert.False((Browser.holdsPanel(shy: true, letIn: true)), "let into private tabs: the panel shows");
        global::Xunit.Assert.False(Browser.holdsPanel(shy: false, letIn: false));
        global::Xunit.Assert.False(Browser.holdsPanel(shy: false, letIn: true));
    }

    [global::Xunit.Fact]
    public void testAPrivateTabInFrontHoldsThePanelBack()
    {
        var browser = new Browser(@record: new WindowRecord());
        panelUp(@in: browser);
        browser.receive(new Tab());
        global::Xunit.Assert.False((browser.sidePanelHeld), "an ordinary tab: the panel stays");
        browser.receive(new Tab(shy: true));
        global::Xunit.Assert.True((browser.sidePanelHeld), "a private tab in front: the panel is held back");
        global::Xunit.Assert.True((browser.sidePanel) is not null, "held back, not closed");
        global::Xunit.Assert.True((browser.sidePanelShown), "the panel is still the one you opened");
    }

    [global::Xunit.Fact]
    public void testBackOnAnOrdinaryTabThePanelComesThrough()
    {
        var browser = new Browser(@record: new WindowRecord());
        panelUp(@in: browser);
        var plain = new Tab();
        browser.receive(plain);
        browser.receive(new Tab(shy: true));
        global::Xunit.Assert.True(browser.sidePanelHeld);
        browser.select(plain);
        global::Xunit.Assert.False((browser.sidePanelHeld), "the tab it may see is in front again");
    }

    [global::Xunit.Fact]
    public void testNoPanelIsNeverHeldBack()
    {
        var browser = new Browser(@record: new WindowRecord());
        browser.receive(new Tab(shy: true));
        global::Xunit.Assert.Null(browser.sidePanel);
        global::Xunit.Assert.False((browser.sidePanelHeld), "nothing to hold back");
    }

    [global::Xunit.Fact]
    public void testClosingThePanelLetsTheHoldGo()
    {
        var browser = new Browser(@record: new WindowRecord());
        panelUp(@in: browser);
        browser.receive(new Tab(shy: true));
        global::Xunit.Assert.True(browser.sidePanelHeld);
        browser.closeSidePanel();
        global::Xunit.Assert.False(browser.sidePanelHeld);
        global::Xunit.Assert.Null(browser.sidePanel);
    }
}
