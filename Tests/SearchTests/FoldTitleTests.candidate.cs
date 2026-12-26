// Generated from Tests/SearchTests/FoldTitleTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FoldTitleTests
{
    [global::Xunit.Fact]
    public void testColumn()
    {
        ((Action)(() => { var __swiftActual1 = Browser.foldTitle(sidebar: true, folded: false, shrinks: false, icons: false); var __swiftExpected1 = "Hide Sidebar"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = Browser.foldTitle(sidebar: true, folded: true, shrinks: false, icons: false); var __swiftExpected2 = "Show Sidebar"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testTabBar()
    {
        ((Action)(() => { var __swiftActual3 = Browser.foldTitle(sidebar: false, folded: false, shrinks: false, icons: false); var __swiftExpected3 = "Hide Tab Bar"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = Browser.foldTitle(sidebar: false, folded: true, shrinks: false, icons: false); var __swiftExpected4 = "Show Tab Bar"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testIconsOnlyInsteadOfHiding()
    {
        ((Action)(() => { var __swiftActual5 = Browser.foldTitle(sidebar: true, folded: false, shrinks: true, icons: false); var __swiftExpected5 = "Show Sidebar as Icons Only"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = Browser.foldTitle(sidebar: true, folded: false, shrinks: true, icons: true); var __swiftExpected6 = "Show Sidebar Titles"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = Browser.foldTitle(sidebar: true, folded: true, shrinks: true, icons: true); var __swiftExpected7 = "Show Sidebar"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }
}
