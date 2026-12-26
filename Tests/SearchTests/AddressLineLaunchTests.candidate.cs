// Generated from Tests/SearchTests/AddressLineLaunchTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AddressLineLaunchTests
{
    private void clickLine(Browser browser)
    {
        browser.edit(inAddressLine: true);
        global::Xunit.Assert.True(browser.editingInline);
    }
}
