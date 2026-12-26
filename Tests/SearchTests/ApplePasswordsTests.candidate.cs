// Generated from Tests/SearchTests/ApplePasswordsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ApplePasswordsTests
{
    private record struct Vectors(List<SRP> srp, List<PowMod> powmods) : Decodable
    {
        public List<SRP> srp { get; init; } = srp;
        public List<PowMod> powmods { get; init; } = powmods;
        public record struct SRP(bool base64) : Decodable
        {
            public bool base64 { get; init; } = base64;
        }
    }

    [global::Xunit.Fact]
    public void testGroupIsRFC5054()
    {
        ((Action)(() => { var __swiftActual1 = SRPClient.group.bitLength; var __swiftExpected1 = 3072; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = SRPClient.group.bytes.count; var __swiftExpected2 = 384; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = new Data(SRPClient.group.bytes.prefix(8)).hexString; var __swiftExpected3 = "ffffffffffffffff"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = new Data(SRPClient.group.bytes.suffix(8)).hexString; var __swiftExpected4 = "ffffffffffffffff"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testPowersMatchReference()
    {
        foreach (var vector in vectors.powmods)
        {
            var @out = SRPClient.modulus.power(new SRPNumber(bytes: bytes(vector.@base)), new SRPNumber(bytes: bytes(vector.exp)));
            ((Action)(() => { var __swiftActual5 = new Data(@out.bytes).hexString; var __swiftExpected5 = vector.@out; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        }
    }

    [global::Xunit.Fact]
    public void testSaltWithLeadingZeroKeepsItsZero()
    {
        var vector = vectors.srp[2];
        global::Xunit.Assert.True(vector.salt.hasPrefix("00"));
        var proof = client(@for: vector).prove(serverKey: bytes(vector.B), salt: bytes(vector.salt), code: vector.pin);
        ((Action)(() => { var __swiftActual13 = new Data(proof.m).hexString; var __swiftExpected13 = vector.M; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
    }

    [global::Xunit.Fact]
    public void testOffersOnlyHttpsInOrdinaryTabs()
    {
        ((Action)(() => { var __swiftActual20 = ApplePasswords.offers(on: new URL(@string: "https://Accounts.Example.com/login"), privateTab: false); var __swiftExpected20 = "accounts.example.com"; global::Xunit.Assert.Equal(__swiftExpected20, __swiftActual20); }))();
        global::Xunit.Assert.Null(ApplePasswords.offers(on: new URL(@string: "https://example.com/"), privateTab: true));
        global::Xunit.Assert.Null(ApplePasswords.offers(on: new URL(@string: "http://example.com/"), privateTab: false));
        global::Xunit.Assert.Null(ApplePasswords.offers(on: new URL(@string: "file:///tmp/login.html"), privateTab: false));
        global::Xunit.Assert.Null(ApplePasswords.offers(on: new URL(@string: "chrome-extension://abc/popup.html"), privateTab: false));
        global::Xunit.Assert.Null(ApplePasswords.offers(on: null, privateTab: false));
    }

    [global::Xunit.Fact]
    public void testCodesGoToTheirHostAndTheHostsUnderIt()
    {
        HashSet<string> suffixes = new[] { "com", "edu", "co.uk", "uk", "github.io", "io", "test" };
        bool code(string domain, string host, bool wide = true)
        {
            return ApplePasswords.codeBelongs(domain, to: host, wide: wide, isSuffix: (__swiftArg21_0) => suffixes.contains(__swiftArg21_0));
        }
        global::Xunit.Assert.True(code("udg.edu", "adas.udg.edu"));
        global::Xunit.Assert.False((code("udg.edu", "adas.udg.edu", wide: false)), "a guess: this host's codes alone");
        global::Xunit.Assert.True(code("udg.edu", "udg.edu", wide: false));
        global::Xunit.Assert.True(code("www.example.com", "example.com", wide: false));
        global::Xunit.Assert.True(code("https://example.com/login", "sso.example.com"));
        global::Xunit.Assert.False(code("company.okta.com", "evil.okta.com"));
        global::Xunit.Assert.False(code("accounts.example.com", "example.com"));
        global::Xunit.Assert.False(code("alice.github.io", "mallory.github.io"));
        global::Xunit.Assert.False(code("github.io", "mallory.github.io"));
        global::Xunit.Assert.False(code("co.uk", "bbc.co.uk"));
        global::Xunit.Assert.False(code("example.com", "evil-example.com"));
        global::Xunit.Assert.False(code("example.com", "example.com.evil.test"));
        global::Xunit.Assert.False(code("0.1", "10.0.0.1"));
        global::Xunit.Assert.False(code("", "example.com"));
        global::Xunit.Assert.False(ApplePasswords.codeBelongs("udg.edu", to: "adas.udg.edu", isSuffix: null));
    }

    [global::Xunit.Fact]
    public void testFillIsRecognisedWithoutKeepingThePassword()
    {
        var fill = new AppleFill(host: "accounts.example.test", user: "ada", password: "made-up-secret");
        global::Xunit.Assert.True(fill.matches(host: "accounts.example.test", user: "ada", password: "made-up-secret"));
        global::Xunit.Assert.False(fill.matches(host: "accounts.example.test", user: "ada", password: "changed"));
        global::Xunit.Assert.False(fill.matches(host: "accounts.example.test", user: "bob", password: "made-up-secret"));
        global::Xunit.Assert.False(fill.matches(host: "elsewhere.test", user: "ada", password: "made-up-secret"));
        global::Xunit.Assert.False(new String(describing: fill).contains("made-up-secret"));
    }

    [global::Xunit.Fact]
    public void testSaveOriginUsesOnlyTheExactHTTPSOrigin()
    {
        ((Action)(() => { var __swiftActual32 = ApplePasswords.saveOrigin(@for: new URL(@string: "https://WWW.example.test:8443/new?secret=value")); var __swiftExpected32 = "https://www.example.test:8443"; global::Xunit.Assert.Equal(__swiftExpected32, __swiftActual32); }))();
        global::Xunit.Assert.Null(ApplePasswords.saveOrigin(@for: new URL(@string: "http://example.test")));
        global::Xunit.Assert.Null(ApplePasswords.saveOrigin(@for: new URL(@string: "https://example.test:65536")));
    }

    private sealed class Pairings : PairingStore
    {
        public KeptPairing? kept;

        public bool keychain = true;

        public KeptPairing? load()
        {
            return kept;
        }

        public bool save(KeptPairing pairing)
        {
            if (!(keychain))
            {
                return false;
            }
            kept = pairing;
            return true;
        }

        public void clear()
        {
            kept = null;
        }
    }

    private sealed class Keeping
    {
        public Uri socket
        {
            get
            {
                return folder.appendingPathComponent("k.sock");
            }
        }

        public bool ended = false;

        public AppleKeeper keeper;

        public ApplePasswords apple(Pairings pairings, Func<bool> keeps = () => true)
        {
            return new ApplePasswords(makeLink: () => this.link(), pairings: pairings, findKept: () => await this.found(), keeps: keeps);
        }
    }

    [global::Xunit.Fact]
    public async Task testAKeeperNoSearchReachesEnds()
    {
        var fake = new FakeHelper(code: "246810");
        var kept = new Keeping(fake, waits: 0.3);
        var started = await kept.keeper.start();
        global::Xunit.Assert.True(started);
        var ended = await settle(() => kept.ended);
        global::Xunit.Assert.True(ended);
        global::Xunit.Assert.True(fake.stopped);
    }
}

public sealed class ApplePairingTests
{
    private enum PasswordFlow
    {
        signup,
        change,
        choose,
        autofill,
        enterNew,
        enterExisting,
    }

    private (Tab, CGRect) page(Browser @in, string address)
    {
        var url = (new URL(@string: address) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        @in.newTab();
        var tab = (@in.tabs.last ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        tab.restore(url: url, title: "Code");
        @in.activeID = tab.id;
        return (tab, new CGRect(x: 40, y: 120, width: 280, height: 30));
    }
}

private sealed class FakeHelper : AppleLink
{
    public Action? onMessage;

    public Action? onEnd;

    public readonly string code;

    public long sessionVersion = 1;

    public bool lieAboutProof = false;

    public bool fillsCodes = true;

    public List<long> commands = new List<long> {  };

    public long handshakes = 0;

    public long verifications = 0;

    public List<Dictionary<string, Any>> asked = new List<Dictionary<string, Any>> {  };

    public Dictionary<string, Any>? saveMessage;

    public bool ended = false;

    public bool stopped = false;

    public List<Dictionary<string, Any>> tabEvents = new List<Dictionary<string, Any>> {  };

    public List<Dictionary<string, Any>> opened = new List<Dictionary<string, Any>> {  };

    public long? status;

    public bool mute = false;

    private string tid = "";

    private List<byte> salt = new List<byte> {  };

    private SymmetricKey? key;

    public FakeHelper(string code)
    {
        this.code = code;
    }

    public void start()
    {
    }

    public void stop()
    {
        stopped = true;
    }

    private void answer(Dictionary<string, Any> reply)
    {
        DispatchQueue.main.async(() => this.onMessage(reply));
    }
}

private static class NodeHelper
{
    public static readonly string source = "const crypto = require(\"node:crypto\");\nconst B64 = process.env.APW_FAKE_BASE64 === \"1\";\nconst N = BigInt(\"0xFFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3BE39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF6955817183995497CEA956AE515D2261898FA051015728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200CBBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF\");\nconst g = 5n, CODE = \"314159\";\nconst hex = (b) => Buffer.from(b).toString(\"hex\");\nconst big = (b) => BigInt(\"0x\" + (hex(b) || \"0\"));\nconst bytes = (n) => { let h = n.toString(16); if (h.length % 2) h = \"0\" + h; return Buffer.from(h, \"hex\"); };\nconst pad = (b) => Buffer.concat([Buffer.alloc(384 - b.length), b]);\nconst H = (...p) => crypto.createHash(\"sha256\").update(Buffer.concat(p.map((x) => typeof x === \"string\" ? Buffer.from(x) : x))).digest();\nconst pow = (b, e, m) => { let r = 1n; b %= m; while (e > 0n) { if (e & 1n) r = r * b % m; b = b * b % m; e >>= 1n; } return r; };\nconst ser = (b, prefix = true) => B64 ? Buffer.from(b).toString(\"base64\") : (prefix ? \"0x\" : \"\") + hex(b);\nconst de = (s) => B64 ? Buffer.from(s, \"base64\") : Buffer.from(s.replace(/^0x/, \"\"), \"hex\");\nlet st = {};\nfunction send(o) { const d = Buffer.from(JSON.stringify(o)); const h = Buffer.alloc(4); h.writeUInt32LE(d.length); process.stdout.write(Buffer.concat([h, d])); }\nfunction handle(m) {\n  if (m.cmd === 14) return send({ cmd: 14, capabilities: { shouldUseBase64: B64, secretSessionVersion: 1, canFillOneTimeCodes: true } });\n  if (m.cmd === 0) return process.exit(0);\n  if (m.cmd === 2) {\n    const msg = JSON.parse(m.msg), p = JSON.parse(Buffer.from(msg.PAKE, \"base64\").toString());\n    if (msg.QID === \"m0\") {\n      if (msg.HSTBRSR !== \"Chrome\" || JSON.stringify(p.PROTO) !== \"[1]\") return send({ cmd: 2, payload: { QID: \"m0\", PAKE: Buffer.from(JSON.stringify({ TID: p.TID, ErrCode: 9 })).toString(\"base64\") } });\n      st = { TID: p.TID, A: big(de(p.A)), salt: crypto.randomBytes(16), b: big(crypto.randomBytes(32)) };\n      const x = big(H(st.salt, H(st.TID + \":\" + CODE)));\n      st.v = pow(g, x, N);\n      const k = big(H(bytes(N), pad(bytes(g))));\n      st.B = (k * st.v + pow(g, st.b, N)) % N;\n      return send({ cmd: 2, payload: { QID: \"m0\", PAKE: Buffer.from(JSON.stringify({ TID: st.TID, MSG: 1, B: ser(bytes(st.B)), s: ser(st.salt), PROTO: 1, VER: \"1.0\" })).toString(\"base64\") } });\n    }\n    const u = big(H(pad(bytes(st.A)), pad(bytes(st.B))));\n    const S = pow(st.A * pow(st.v, u, N) % N, st.b, N), K = H(bytes(S));\n    const hNg = Buffer.from(H(bytes(N)).map((c, i) => c ^ H(pad(bytes(g)))[i]));\n    const M = H(hNg, H(st.TID), st.salt, bytes(st.A), bytes(st.B), K);\n    if (hex(de(p.M)) !== hex(M)) return send({ cmd: 2, payload: { QID: \"m2\", PAKE: Buffer.from(JSON.stringify({ TID: st.TID, MSG: 3, ErrCode: 1 })).toString(\"base64\") } });\n    st.key = K.subarray(0, 16);\n    return send({ cmd: 2, payload: { QID: \"m2\", PAKE: Buffer.from(JSON.stringify({ TID: st.TID, MSG: 3, ErrCode: 0, HAMK: ser(H(bytes(st.A), M, K), false) })).toString(\"base64\") } });\n  }\n  if ([4, 5, 16, 17].includes(m.cmd)) {\n    const payload = JSON.parse(m.payload), smsg = JSON.parse(payload.SMSG), sealed = de(smsg.SDATA);\n    const iv = sealed.subarray(sealed.length - 16), body = sealed.subarray(0, sealed.length - 16);\n    const d = crypto.createDecipheriv(\"aes-128-gcm\", st.key, iv); d.setAuthTag(body.subarray(body.length - 16));\n    const q = JSON.parse(Buffer.concat([d.update(body.subarray(0, body.length - 16)), d.final()]).toString());\n    let r = { STATUS: 3 };\n    if (m.cmd === 4 && q.ACT === 5 && q.URL === \"www.example.test\") r = { STATUS: 0, Entry_0: { USR: \"ada@example.test\", sites: [\"example.test\"] }, Entry_1: { USR: \"bob@example.test\", sites: [\"www.example.test\"] } };\n    if (m.cmd === 5 && q.ACT === 2 && q.USR === \"bob@example.test\") r = { STATUS: 0, Entries: [{ USR: \"bob@example.test\", PWD: \"another-made-up-one\", sites: [\"www.example.test\"] }] };\n    const codes = { username: \"ada@example.test\", domain: \"example.test\", source: \"totp\" };\n    if (m.cmd === 16 && q.ACT === 5 && q.TYPE === \"oneTimeCodes\" && q.frameURLs[0] === \"https://www.example.test/\") r = { STATUS: 0, Entry_0: codes };\n    if (m.cmd === 17 && q.ACT === 2 && q.TYPE === \"oneTimeCodes\") r = { STATUS: 0, Entries: [{ ...codes, code: \"135790\" }] };\n    const riv = crypto.randomBytes(16), c = crypto.createCipheriv(\"aes-128-gcm\", st.key, riv);\n    const ct = Buffer.concat([c.update(JSON.stringify(r)), c.final(), c.getAuthTag()]);\n    return send({ cmd: m.cmd, tabId: m.tabId, payload: { QID: payload.QID, SMSG: JSON.stringify({ TID: st.TID, SDATA: ser(Buffer.concat([riv, ct]), false) }) } });\n  }\n}\nlet buf = Buffer.alloc(0);\nprocess.stdin.on(\"data\", (c) => { buf = Buffer.concat([buf, c]); while (buf.length >= 4) { const n = buf.readUInt32LE(0); if (buf.length < 4 + n) break; const m = JSON.parse(buf.subarray(4, 4 + n)); buf = buf.subarray(4 + n); handle(m); } });\nprocess.stdin.on(\"end\", () => process.exit(0));";
}
