// Generated from Tests/SearchTests/SameSiteFrameSignInTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SameSiteFrameSignInTests
{
    private readonly Func<string, bool> suffix = (s) => new[] { "com", "co.uk", "org", "github.io" }.contains(s);

    [global::Xunit.Fact]
    public void testAccountsAreLookedUpByTheSignInFramesOwnHost()
    {
        ((Action)(() => { var __swiftActual1 = FormRelay.accountsHost(page: "appstoreconnect.apple.com", frame: "idmsa.apple.com", signInFrame: true); var __swiftExpected1 = "idmsa.apple.com"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = FormRelay.accountsHost(page: "appstoreconnect.apple.com", frame: "IDMSA.apple.com", signInFrame: true); var __swiftExpected2 = "idmsa.apple.com"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = FormRelay.accountsHost(page: "shop.example.com", frame: "js.stripe.com", signInFrame: false); var __swiftExpected3 = "shop.example.com"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = FormRelay.accountsHost(page: "example.com", frame: null, signInFrame: true); var __swiftExpected4 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = FormRelay.accountsHost(page: "example.com", frame: "", signInFrame: true); var __swiftExpected5 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }
}
