using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class TabKeysPinsTests
{
    [Fact]
    public void NumberingAndCyclingPassOverTheSamePins()
    {
        var prefs = new Preferences { ListPins = true };
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var first = browser.Active!;
        first.SetPin(true);
        var second = browser.Open();
        second.SetPin(true, true);
        var third = browser.Open();
        third.SetPin(true, true, Guid.NewGuid());
        var a = browser.Open();
        var b = browser.Open();
        var c = browser.Open();
        Tab[] Counted() => browser.TabKeyOrder().Where(prefs.CountsForTabKeys).ToArray();
        Assert.Equal([first, second, third, a, b, c], Counted());
        prefs.TabKeyPins = TabKeyPins.Squares;
        Assert.Equal([first, a, b, c], Counted());
        browser.Select(first);
        Assert.Same(a, browser.StepTab(1));
        browser.Select(third);
        Assert.Same(first, browser.StepTab(-1));
        browser.Select(first);
        Assert.Same(c, browser.StepTab(-1));
        prefs.ListPins = false;
        Assert.Equal([first, second, third, a, b, c], Counted());
        prefs.ListPins = true;
        prefs.TabKeyPins = TabKeyPins.None;
        Assert.Equal([a, b, c], Counted());
        browser.Select(c);
        Assert.Same(a, browser.StepTab(1));
        browser.Select(a);
        Assert.Same(c, browser.StepTab(-1));
        browser.Select(second);
        Assert.Same(a, browser.StepTab(1));
        browser.Select(first);
        Assert.Same(c, browser.StepTab(-1));
    }
}
