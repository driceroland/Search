// Generated from Tests/SearchTests/ScriptProfilesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ScriptProfilesTests
{
    [global::Xunit.Fact]
    public void testAProfileIsFoundByItselfItsIdOrItsName()
    {
        var work = Profiles.shared.add(named: "Script Lookup");
        try
        {
            ((Action)(() => { var __swiftActual1 = Scripting.profileID(@for: new ScriptProfile(work.id)); var __swiftExpected1 = work.id; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
            ((Action)(() => { var __swiftActual2 = Scripting.profileID(@for: work.id.uuidString); var __swiftExpected2 = work.id; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
            ((Action)(() => { var __swiftActual3 = Scripting.profileID(@for: "Script Lookup"); var __swiftExpected3 = work.id; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
            ((Action)(() => { var __swiftActual4 = Scripting.profileID(@for: "script lookup"); var __swiftExpected4 = work.id; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
            ((Action)(() => { var __swiftActual5 = Scripting.profileID(@for: "Personal"); var __swiftExpected5 = Profile.personalID; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
            global::Xunit.Assert.Null(Scripting.profileID(@for: "No Such Profile"));
            global::Xunit.Assert.Null(Scripting.profileID(@for: Guid.NewGuid().uuidString));
            global::Xunit.Assert.Null(Scripting.profileID(@for: new ScriptProfile(Guid.NewGuid())));
            global::Xunit.Assert.Null(Scripting.profileID(@for: ""));
            global::Xunit.Assert.Null(Scripting.profileID(@for: null));
            global::Xunit.Assert.Null(Scripting.profileID(@for: 3));
        }
        finally
        {
            Profiles.shared.delete(work.id);
        }
    }
}
