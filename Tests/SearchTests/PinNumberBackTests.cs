using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinNumberBackTests
{
    [Fact]
    public void ASecondPressGoesBackOnlyForPinsUnlessNumbersStay()
    {
        var prefs = new Preferences();
        Assert.False(prefs.TabNumberStays);
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var pin = browser.Active!;
        pin.Url = "https://example.test/";
        pin.SetPin(true);
        var other = browser.Open();
        var reading = browser.Open();
        browser.Open(select: false);
        browser.Select(pin);
        Assert.Same(reading, browser.PreviousForNumber(pin));
        prefs.TabNumberStays = true;
        Assert.Null(browser.PreviousForNumber(pin));
        prefs.TabNumberStays = false;
        browser.Select(browser.PreviousForNumber(pin)!);
        Assert.Same(reading, browser.Active);
        browser.Select(other);
        Assert.Null(browser.PreviousForNumber(other));
    }
}
