// Generated from Tests/SearchTests/AddressTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AddressTests
{
    [global::Xunit.Fact]
    public void testAddressesAndSearchPhrasesKeepTheirMeaning()
    {
        ((Action)(() => { var __swiftActual4 = Address.url(from: "example.com")?.absoluteString; var __swiftExpected4 = "https://example.com"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = Address.url(from: "localhost:3000/test")?.absoluteString; var __swiftExpected5 = "http://localhost:3000/test"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = Address.url(from: "https://example.com/a?q=b#c")?.absoluteString; var __swiftExpected6 = "https://example.com/a?q=b#c"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        foreach (var text in new[] { "", "two words", "./report.pdf", "person@example.com", "javascript:alert(1)" })
        {
            global::Xunit.Assert.True((Address.url(from: text)) is null, text);
            global::Xunit.Assert.True((Address.@file(from: text)) is null, text);
        }
    }

    [global::Xunit.Fact]
    public void testLocalHostnamesIgnoreCase()
    {
        var addresses = new[] { "LOCALHOST:3000/Status?item=ABC#Top", "Dev.LocalHost:3000/Dashboard", "Printer.LOCAL:8080/Status" };
        foreach (var address in addresses)
        {
            ((Action)(() => { var __swiftActual7 = Address.url(from: address)?.absoluteString; var __swiftExpected7 = ("http://" + address); global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        }
        ((Action)(() => { var __swiftActual8 = Address.url(from: "https://LOCALHOST:3000")?.absoluteString; var __swiftExpected8 = "https://LOCALHOST:3000"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = Address.url(from: "Example.COM/Status")?.absoluteString; var __swiftExpected9 = "https://Example.COM/Status"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
    }
}
