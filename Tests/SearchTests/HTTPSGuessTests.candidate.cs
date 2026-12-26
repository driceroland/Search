// Generated from Tests/SearchTests/HTTPSGuessTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HTTPSGuessTests
{
    [global::Xunit.Fact]
    public void testABrokenHandshakeOrARefusalFallsBackToHTTP()
    {
        foreach (var code in new[] { NSURLErrorSecureConnectionFailed, NSURLErrorCannotConnectToHost })
        {
            ((Action)(() => { var __swiftActual1 = HTTPSGuess.fallback(failing: guess, guess: guess, domain: NSURLErrorDomain, code: code)?.absoluteString; var __swiftExpected1 = "http://httpforever.com/a?b=1"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        }
    }
}
