// Generated from Tests/SearchTests/AccountListKeysTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AccountListKeysTests
{
    private string suite = "";

    private UserDefaults store;

    private Browser browser()
    {
        var browser = new Browser(@record: new WindowRecord());
        browser.applePasswordsOffer = new ApplePasswordsOffer(store: store);
        var link = new StandInLink();
        browser.applePasswords = new ApplePasswords(makeLink: () => link);
        browser.applePasswords.standIn = link;
        return browser;
    }

    private Browser.Suggesting list(Guid on, bool offer = false)
    {
        var list = new Browser.Suggesting(tab: on, spot: new CGRect(x: 40, y: 120, width: 280, height: 30), logins: new[] { new Kept(host: "mail.example.com", user: "ann"), new Kept(host: "example.com", user: "bob") }, host: "mail.example.com", clear: false, appleOffer: (offer ? "example.com" : null));
        list.shown = DateTimeOffset.UtcNow.addingTimeInterval((-1));
        return list;
    }

    [global::Xunit.Fact]
    public void testOnlyTheTabInFront()
    {
        var browser = browser();
        try
        {
            browser.activeID = Guid.NewGuid();
            browser.testSuggest(list(on: Guid.NewGuid()));
            global::Xunit.Assert.False(browser.moveChoice(by: 1));
            global::Xunit.Assert.Null(browser.suggesting?.lit);
        }
        finally
        {
            browser.closeAll();
        }
    }

    [global::Xunit.Fact]
    public void testNoRowLeftHidesTheListUntilALetterGoes()
    {
        var browser = browser();
        try
        {
            var tab = Guid.NewGuid();
            browser.activeID = tab;
            var up = list(on: tab);
            up.typed = "zed";
            browser.testSuggest(up);
            global::Xunit.Assert.True((browser.suggesting) is not null, "kept, so a letter taken away brings it back");
            global::Xunit.Assert.True((browser.suggestionShown) is null, "but not drawn");
            global::Xunit.Assert.False((browser.moveChoice(by: 1)), "↓ is the page's with nothing drawn");
            up.typed = "";
            browser.testSuggest(up);
            global::Xunit.Assert.NotNull(browser.suggestionShown);
        }
        finally
        {
            browser.closeAll();
        }
    }
}

private sealed class OpenRecorder : AppleLink
{
    public Action? onMessage;

    public Action? onEnd;

    public List<Dictionary<string, Any>> opened = new List<Dictionary<string, Any>> {  };

    public void start()
    {
    }

    public void stop()
    {
    }
}
