// Generated from Tests/SearchTests/ProfilesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ProfilesTests
{
    private PinDef def(string letter)
    {
        return new PinDef(id: Guid.NewGuid(), letter: letter, home: $"https://{(letter.lowercased())}.example/", title: letter);
    }
}
