// Generated from Tests/SearchTests/SmartZoomTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SmartZoomTests
{
    [global::Xunit.Fact]
    public async Task testPageZoomAndTakingThePageOutOfItsWindow()
    {
        await withPage(zoom: 1.25, (page) => { await move(page, from: new CGRect(x: 0, y: 0, width: 1, height: 1), to: new CGRect(x: 0.1875, y: 0.09375, width: 0.625, height: 0.625)); ((Action)(() => { var __swiftActual3 = page.magnification; var __swiftExpected3 = 1.6; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3, 0.001); }))(); ((Action)(() => { var __swiftActual4 = page.pageZoom; var __swiftExpected4 = 1.25; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))(); page.removeFromSuperview(); global::Xunit.Assert.Null(animation(page)); });
    }
}
