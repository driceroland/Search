// Generated from Tests/SearchTests/EmailTypoTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class EmailTypoTests
{
    [global::Xunit.Fact]
    public void testRealAddressesGiveNothing()
    {
        var fine = new[] { "name@gmail.com", "name@icloud.com", "name@me.com", "name@mac.com", "name@proton.me", "name@pm.me", "name@hey.com", "name@web.de", "name@qq.com", "name@163.com", "jlyons@jlyons.co", "hello@officecommun.com", "hi@office-commun.studio", "team@studio.design", "name@studio.fr", "name@company.co.uk", "name@company.com.au", "name@startup.ai", "name@agency.io", "name@site.be", "name@site.ch", "name@site.nl", "name@lab.tech", "name@mail.com", "name@ymail.com", "name@foxmail.com", "name@gmx.de", "name@gmx.net", "name@126.com", "name@msn.com", "name@yahoo.fr", "name@hotmail.fr", "name@orange.fr", "name@university.edu", "name@city.gov", "name@example.org", "name@me.dev", "name@x.app", "", "name", "name@", "@gmail.con", "name@localhost" };
        foreach (var typed in fine)
        {
            global::Xunit.Assert.True((EmailTypo.suggestion(@for: typed)) is null, typed);
        }
    }

    [global::Xunit.Fact]
    public void testDistanceCountsASwapAsOne()
    {
        ((Action)(() => { var __swiftActual1 = EmailTypo.distance("gmial", "gmail"); var __swiftExpected1 = 1; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = EmailTypo.distance("gmal", "gmail"); var __swiftExpected2 = 1; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = EmailTypo.distance("gamil", "gmail"); var __swiftExpected3 = 1; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = EmailTypo.distance("abc", "abc"); var __swiftExpected4 = 0; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = EmailTypo.distance("", "com"); var __swiftExpected5 = 3; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    [global::Xunit.Fact]
    public void testTheLineShowsOnceThenTheAddressGoesAsTyped()
    {
        ((Action)(() => { var __swiftActual6 = EmailTypo.hold("name@gmail.con", shownFor: null); var __swiftExpected6 = "name@gmail.com"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        global::Xunit.Assert.Null(EmailTypo.hold("name@gmail.con ", shownFor: "name@gmail.con"));
        ((Action)(() => { var __swiftActual7 = EmailTypo.hold("name@gnail.com", shownFor: "name@gmail.con"); var __swiftExpected7 = "name@gmail.com"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        global::Xunit.Assert.Null(EmailTypo.hold("name@gmail.com", shownFor: null));
    }
}
