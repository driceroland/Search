// Generated from Tests/SearchTests/UpdaterPostQuantumTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class UpdaterPostQuantumTests
{
    private Uri folder;

    private (MLDSA65.PrivateKey, string) keyPair()
    {
        var key = new MLDSA65.PrivateKey();
        return (key, key.publicKey.rawRepresentation.base64EncodedString());
    }

    private Data sign(Data data, MLDSA65.PrivateKey with)
    {
        return with.signature(@for: data, context: Updater.postQuantumContext);
    }

    private Uri unpacked(Data data, Data? signature)
    {
        var @file = folder.appendingPathComponent("appcast.json");
        data.write(to: @file);
        if ((signature is { } __swiftOptional1))
        {
            __swiftOptional1.write(to: folder.appendingPathComponent(Updater.postQuantumFile));
        }
        return @file;
    }
}
