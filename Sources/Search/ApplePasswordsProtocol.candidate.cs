// Generated from Sources/Search/ApplePasswordsProtocol.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SRPNumber
{
    public List<uint> limbs;

    public SRPNumber(List<uint> limbs)
    {
        var limbs = limbs;
        while ((limbs.last == 0))
        {
            limbs.removeLast();
        }
        this.limbs = limbs;
    }

    public SRPNumber(uint value)
    {
        this.init(limbs: new[] { value });
    }

    public bool isZero
    {
        get
        {
            return limbs.isEmpty;
        }
    }

    public List<byte> padded(long length)
    {
        var raw = bytes;
        if (!((raw.count < length)))
        {
            return new Array(raw.suffix(length));
        }
        return (new[] { UInt8 }(repeating: 0, count: (length - raw.count)) + raw);
    }

    public bool bit(long index)
    {
        var limb = (index / 32);
        if (!((limb < limbs.count)))
        {
            return false;
        }
        return ((((limbs[limb] >> checked((uint)((index % 32))))) & 1) == 1);
    }

    public static long compare(SRPNumber a, SRPNumber b)
    {
        if ((a.limbs.count != b.limbs.count))
        {
            return ((a.limbs.count < b.limbs.count) ? (-1) : 1);
        }
        foreach (var i in stride(from: (a.limbs.count - 1), through: 0, by: (-1)))
        {
            return ((a.limbs[i] < b.limbs[i]) ? (-1) : 1);
        }
        return 0;
    }
}

internal struct SRPModulus
{
    public readonly SRPNumber n;

    private readonly long size;

    private readonly uint inverse;

    private readonly List<uint> r2;

    private static List<uint> @fixed(SRPNumber x, long size)
    {
        var limbs = x.limbs;
        limbs += new[] { UInt32 }(repeating: 0, count: Math.Max(0, (size - limbs.count)));
        return limbs;
    }

    private List<uint> into(SRPNumber x)
    {
        precondition((SRPNumber.compare(x, n) < 0), "SRPModulus: input not reduced");
        return product(Self.@fixed(x, size), r2);
    }

    private SRPNumber @out(List<uint> x)
    {
        var one = new[] { UInt32 }(repeating: 0, count: size);
        one[0] = 1;
        return new SRPNumber(limbs: product(x, one));
    }

    public SRPNumber multiply(SRPNumber a, SRPNumber b)
    {
        return @out(product(into(a), into(b)));
    }

    public SRPNumber power(SRPNumber @base, SRPNumber exponent)
    {
        var b = into(@base);
        var r = into(new SRPNumber(1));
        var bits = exponent.bitLength;
        if (!((bits > 0)))
        {
            return new SRPNumber(1);
        }
        foreach (var i in stride(from: (bits - 1), through: 0, by: (-1)))
        {
            r = product(r, r);
            if (exponent.bit(i))
            {
                r = product(r, b);
            }
        }
        return @out(r);
    }

    public SRPNumber subtract(SRPNumber a, SRPNumber b)
    {
        return ((SRPNumber.compare(a, b) >= 0) ? (a - b) : (((a + n)) - b));
    }
}

internal struct SRPClient
{
    public static readonly long groupBytes = 384;

    public readonly bool base64;

    public readonly string tid;

    private readonly SRPNumber a;

    public readonly SRPNumber publicKey;

    public SRPClient(string resuming, bool base64)
    {
        this.base64 = base64;
        this.tid = resuming;
        a = new SRPNumber(0);
        publicKey = new SRPNumber(1);
    }

    public string serialize(List<byte> bytes, bool prefix = true)
    {
        return (base64 ? new Data(bytes).base64EncodedString() : (((prefix ? "0x" : "")) + Data)(bytes).hexString);
    }

    public List<byte>? deserialize(string text)
    {
        if (base64)
        {
            return new Data(base64Encoded: text).map((__swiftArg3_0) => new[] { UInt8 }(__swiftArg3_0));
        }
        var hex = text;
        if (hex.hasPrefix("0x"))
        {
            hex.removeFirst(2);
        }
        return new Data(hexString: hex).map((__swiftArg4_0) => new[] { UInt8 }(__swiftArg4_0));
    }

    public record struct Proof(List<byte> m, List<byte> expected, SymmetricKey key)
    {
        public List<byte> m { get; init; } = m;
        public List<byte> expected { get; init; } = expected;
        public SymmetricKey key { get; init; } = key;
    }
}

internal static class SecretChannel
{
    public static List<byte> seal(Data plain, SymmetricKey key, List<byte>? iv = null)
    {
        var iv = (iv ?? SRPClient.secureRandom(16));
        var box = AES.GCM.seal(plain, @using: key, nonce: new AES.GCM.Nonce(data: iv));
        return ((new[] { UInt8 }(box.ciphertext) + new[] { UInt8 })(box.tag) + iv);
    }
}

internal enum AppleCommand : long
{
    end = 0,
    handshake = 2,
    loginNames = 4,
    password = 5,
    savePassword = 6,
    tabEvent = 8,
    passwordsDisabled = 9,
    reloginNeeded = 10,
    openApp = 13,
    hello = 14,
    codes = 16,
    codeFilled = 17,
}

internal record struct AppleCode(string user, string domain)
{
    public string user { get; init; } = user;
    public string domain { get; init; } = domain;
    public string id
    {
        get
        {
            return ((("code\u0001" + domain) + "\u0001") + user);
        }
    }
}

internal record struct AppleLogin(string user, List<string> sites, string? title = null)
{
    public string user { get; init; } = user;
    public List<string> sites { get; init; } = sites;
    public string id
    {
        get
        {
            return ("apple\u0001" + user);
        }
    }
}

internal static class AppleMessages
{
    public static readonly string browser = "Chrome";

    private static string b64json(Any @object)
    {
        return new Data(json(@object).utf8).base64EncodedString();
    }
}
