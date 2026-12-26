// Generated from Tests/SearchTests/ApplePasswordsRowTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ApplePasswordsRowTests
{
    [global::Xunit.Fact]
    public void testConnectedDetailNamesTheSettingWhenSuggestionsAreOff()
    {
        var setting = (SettingsIndex.item("passwords.fill") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).title;
        var off = ApplePasswordsCard.connectedDetail(kept: true, fillsPasswords: false);
        global::Xunit.Assert.True(off.contains(setting));
        global::Xunit.Assert.True(off.hasPrefix("Until you disconnect or restart your Mac."));
        var on = ApplePasswordsCard.connectedDetail(kept: false, fillsPasswords: true);
        global::Xunit.Assert.True(on.contains("Accounts show under sign-in boxes"));
        global::Xunit.Assert.True(on.hasPrefix("Until Search quits."));
    }
}

private sealed class KilledHelper : AppleLink
{
    public Action? onMessage;

    public Action? onEnd;

    public void start()
    {
        DispatchQueue.main.async(() => this.onEnd());
    }

    public void send(Dictionary<string, Any> message)
    {
    }

    public void stop()
    {
    }
}

private sealed class SlowHelper : AppleLink
{
    public Action? onMessage;

    public Action? onEnd;

    public void start()
    {
    }

    public void send(Dictionary<string, Any> message)
    {
    }

    public void stop()
    {
    }
}
