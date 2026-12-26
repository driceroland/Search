// Generated from Tests/SearchTests/HTTPSFirstLocalTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HTTPSFirstLocalTests
{
    [global::Xunit.Fact]
    public void testTypedLANNamesGetHTTP()
    {
        ((Action)(() => { var __swiftActual1 = Address.url(from: "Umbrel.local")?.absoluteString; var __swiftExpected1 = "http://Umbrel.local"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = Address.url(from: "umbrel.lan")?.absoluteString; var __swiftExpected2 = "http://umbrel.lan"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = Address.url(from: "nas.home:5000")?.absoluteString; var __swiftExpected3 = "http://nas.home:5000"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = Address.url(from: "router.home.arpa")?.absoluteString; var __swiftExpected4 = "http://router.home.arpa"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = Address.url(from: "homework.com")?.absoluteString; var __swiftExpected5 = "https://homework.com"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = Address.url(from: "lan.example.com")?.absoluteString; var __swiftExpected6 = "https://lan.example.com"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }
}
