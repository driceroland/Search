// Generated from Sources/Search/PageQuestions.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct CaptureQuestion(Browser.CaptureAsk ask) : View
{
    public Browser.CaptureAsk ask { get; init; } = ask;
    public Browser browser;

    private View actions
    {
        get
        {
            return new HStack(spacing: 12, () => buttons);
        }
    }
}

internal record struct ScreenQuestion(Browser.CaptureAsk ask) : View
{
    public Browser.CaptureAsk ask { get; init; } = ask;
    public Browser browser;
}

internal struct PasswordOffer : View
{
    public Browser browser;

    private ApplePasswords apple;

    public readonly Browser.Offer offer;

    private string username = "";

    public PasswordOffer(Browser browser, Browser.Offer offer)
    {
        this.browser = browser;
        this.apple = browser.applePasswords;
        this.offer = offer;
    }

    private View actions
    {
        get
        {
            return new HStack(spacing: 12, () => buttons);
        }
    }
}
