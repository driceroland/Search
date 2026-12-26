// Generated from Sources/Search/ApplePasswords.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class HelperLink : AppleLink
{
    public Action? onMessage;

    public Action? onEnd;

    private readonly HostPipe pipe;

    public void start()
    {
        started = DateTimeOffset.UtcNow;
        pipe.start();
    }

    public void send(Dictionary<string, Any> message)
    {
        pipe.write(message);
    }

    public void stop()
    {
        pipe.stop();
    }
}

internal static class AppleHelper
{
    public static readonly string origin = "chrome-extension://pejdijmoenmkgeppbflobdenhhabjlaj/";

    public static readonly string identifier = "com.apple.PasswordManagerBrowserExtensionHelper";

    public static Uri? program()
    {
        return places.lazy.compactMap((path) => { var bundle = new URL(fileURLWithPath: path); if (!(isApples(bundle))) {     return null; } var program = bundle.appendingPathComponent("Contents/MacOS/PasswordManagerBrowserExtensionHelper"); return (FileManager.@default.isExecutableFile(atPath: program.path) ? program : null); }).first;
    }
}

internal sealed class ApplePasswords : ObservableObject
{
    public enum State
    {
        idle,
        starting,
        code,
        checking,
        paired,
    }

    public State state = State.idle;

    public string? trouble;

    public bool connecting = false;

    public bool refused = false;

    private readonly bool entitled;

    private bool heard = false;

    private long startingSince = 0;

    private readonly Func<AppleLink> makeLink;

    private AppleLink? link;

    private readonly PairingStore? pairings;

    private readonly Func<KeptLink?>? findKept;

    private Task<void, Never>? resuming;

    private readonly Func<bool> keeps;

    private readonly TimeInterval pickUpRetryFor;

    private readonly TimeInterval identifyWithin;

    private long cancelledWhilePickingUp = 0;

    public bool kept = false;

    public AppleLink? standIn;

    private SRPClient? client;

    private (List<byte> serverKey, List<byte> salt)? numbers;

    private SymmetricKey? key;

    private long dropped = 0;

    private Dictionary<long, (long id, CheckedContinuation<Dictionary<string, Any>, Error> continuation)> waiters = new Dictionary<long, (long id, CheckedContinuation<Dictionary<string, Any>, Error> continuation)> {  };

    private long? savingTab;

    private long nextWaiter = 0;

    private bool busy = false;

    private List<CheckedContinuation<void, Never>> queue = new List<CheckedContinuation<void, Never>> {  };

    private Dictionary<Guid, long> tabNumbers = new Dictionary<Guid, long> {  };

    private bool fillsCodes = false;

    private readonly TimeInterval keepAliveEvery;

    private readonly TimeInterval connectingAfter;

    private readonly TimeInterval goneAtOnce;

    private Task<void, Never>? keepAlive;

    private DateTimeOffset? linkStarted;

    private DateTimeOffset? pairedAt;

    private DateTimeOffset? lastSleep;

    private DateTimeOffset? lastWake;

    private long? asking;

    private long lastTab = 1;

    public (string why, DateTimeOffset at)? lastEnd;

    public record struct Unavailable(string? errorDescription) : LocalizedError
    {
        public string? errorDescription { get; init; } = errorDescription;
    }

    public static AppleLink link(Uri to, bool kept)
    {
        return (kept ? new KeeperLink(launch: KeeperLink.launcher()) : new HelperLink(program: to));
    }

    public async Task reconnect()
    {
        if (!(keptFromNextConnect))
        {
            return;
        }
        disconnect(because: "connecting again to stay connected after Search quits");
        await connect();
    }

    public bool pickingUp
    {
        get
        {
            return (resuming != null);
        }
    }

    public async Task resume()
    {
        if (!((resuming == null)))
        {
            return;
        }
        var task = new Task(() => await pickUp());
        resuming = task;
        await task.value;
        resuming = null;
    }

    public enum SaveResult
    {
        saved,
        alreadyExists,
        accountChanged,
        unconfirmed,
    }

    private long number(Guid of)
    {
        var number = (tabNumbers[of] ?? (tabNumbers.count + 1));
        tabNumbers[of] = number;
        lastTab = number;
        return number;
    }
}

internal struct AppleFill
{
    public readonly string host;

    public readonly string user;

    private readonly Data mark;
}
