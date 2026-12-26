// Generated from Tests/SearchTests/CrxLengthTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class CrxLengthTests
{
    private List<byte> field(long number, List<byte> bytes)
    {
        return ((varint(((number << 3) | 2)) + varint)(bytes.count) + bytes);
    }

    private string id(List<byte> of)
    {
        return Crx.letters(new Array(SHA256.hash(data: new Data(of)).prefix(16)));
    }
}
