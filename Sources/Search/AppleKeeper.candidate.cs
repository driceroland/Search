// Generated from Sources/Search/AppleKeeper.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class AppleKeeper
{
    private static AppleKeeper? kept;

    private readonly AppleLink helper;

    private readonly Func<int, bool> admits;

    private readonly Uri folder;

    private readonly Uri path;

    private readonly Action onEnd;

    private int listener = (-1);

    private DispatchSourceRead? accepting;

    private KeeperChannel? client;

    public bool keeping = false;

    private readonly TimeInterval waits;

    private DispatchSourceTimer? away;

    public bool waitsWithALimit
    {
        get
        {
            return (away != null);
        }
    }

    private readonly Func<bool> installed;

    private long missing = 0;

    private (dev_t dev, ino_t ino)? bound;

    private readonly TimeInterval nudgeEvery;

    private DispatchSourceTimer? nudging;

    private SymmetricKey? secret;

    public bool ended = false;

    public AppleKeeper(AppleLink helper, Func<int, bool> admits, Uri folder = AppleKeeper.folder, Uri socket = AppleKeeper.socket, TimeInterval waitsForSearch = AppleKeeper.waitsForSearch, TimeInterval nudgeEvery = ApplePasswords.keepAliveEvery, Func<bool> installed = () => true, Action onEnd = () => { HostPipe.stopAll(within: HostPipe.killGrace); exit(0); })
    {
        this.helper = helper;
        this.admits = admits;
        this.folder = folder;
        this.path = socket;
        this.waits = waitsForSearch;
        this.nudgeEvery = nudgeEvery;
        this.installed = installed;
        this.onEnd = onEnd;
    }
}

internal sealed class KeeperLink : AppleLink
{
    public Action? onMessage;

    public Action? onEnd;

    public string helperID = "";

    private readonly Uri path;

    private readonly Func<Func<bool>>? launch;

    private readonly Func<int, bool> admits;

    private KeeperChannel? channel;

    private List<CheckedContinuation<string?, Never>> waiting = new List<CheckedContinuation<string?, Never>> {  };

    private Data? proof;

    private bool closed = false;

    public KeeperLink(Uri socket = AppleKeeper.socket, Func<int, bool> admits = Signature.isSearch, Func<Func<bool>>? launch)
    {
        this.path = socket;
        this.admits = admits;
        this.launch = launch;
    }

    public void keep(Data? secret)
    {
        Dictionary<string, Any> message = new Dictionary<string, Any> { ["keeper"] = "keep" };
        if ((secret is { } __swiftOptional10))
        {
            message["secret"] = __swiftOptional10.base64EncodedString();
        }
        channel?.send(message);
    }

    public void close()
    {
        channel?.onEnd = null;
        channel?.close();
        channel = null;
    }
}

internal record struct KeptPairing(string helper, string tid, bool base64, Data secret, bool fillsCodes, Data keeper)
{
    public string helper { get; init; } = helper;
    public string tid { get; init; } = tid;
    public bool base64 { get; init; } = base64;
    public Data secret { get; init; } = secret;
    public bool fillsCodes { get; init; } = fillsCodes;
    public Data keeper { get; init; } = keeper;
}

internal sealed class KeychainPairings : PairingStore
{
    private readonly string service = "com.officecommun.search.apple-passwords-pairing";

    private Uri? @file
    {
        get
        {
            return ((Store.world == null) ? null : Store.@file("AppleKeeper").appendingPathComponent("pairing.json"));
        }
    }
}

internal sealed class KeeperChannel
{
    public Action? onMessage;

    public Action? onEnd;

    private readonly int fd;

    private DispatchSourceRead? reading;

    private bool closed = false;

    private void gone()
    {
        if (!((!closed)))
        {
            return;
        }
        close();
        onEnd();
    }

    public void close()
    {
        if (!((!closed)))
        {
            return;
        }
        closed = true;
        if ((reading is { } __swiftOptional15))
        {
            __swiftOptional15.cancel();
        }
        else
        {
            Darwin.close(fd);
        }
        reading = null;
    }
}
