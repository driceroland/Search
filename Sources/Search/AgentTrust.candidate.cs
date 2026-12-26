// Generated from Sources/Search/AgentTrust.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct AgentLauncher(string path = "", string identifier = "", string team = "", string signer = "", string requirement = "", bool adhoc = false, bool signed = false, string? unrememberable = null)
{
    public static readonly Dictionary<string, string> allowed = new Dictionary<string, string> { ["com.anthropic.claude-code"] = "Q6L2SF6YDW" };

    public static readonly Dictionary<string, string> requirements = new Dictionary<string, string> { ["com.anthropic.claude-code"] = "identifier \"com.anthropic.claude-code\" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = \"Q6L2SF6YDW\"" };

    public string? allowlisted
    {
        get
        {
            return ((unrememberable == null) ? Self.requirements[identifier] : null);
        }
    }
}

internal record struct RememberedAgent(string client, string requirement, string team, string identifier, string signer, string path, DateTimeOffset added, DateTimeOffset used, bool? suspended = null, bool? simulated = null)
{
    public string id
    {
        get
        {
            return ((client + "\n") + requirement);
        }
    }

    public static readonly TimeInterval lasts = (30 * 86_400);

    public static readonly TimeInterval idleLasts = (7 * 86_400);

    public DateTimeOffset expires
    {
        get
        {
            return Math.Min(added.addingTimeInterval(Self.lasts), used.addingTimeInterval(Self.idleLasts));
        }
    }

    public bool expired(DateTimeOffset at)
    {
        return (at >= expires);
    }
}

internal record struct KeychainVault(string service, string account) : AgentVault
{
    public string service { get; init; } = service;
    public string account { get; init; } = account;
}

internal sealed class MemoryVault : AgentVault
{
    public Data? data;

    public bool usable = true;

    public bool refuses = false;

    public MemoryVault(Data? data = null)
    {
        this.data = data;
    }

    public Data? read()
    {
        return (usable ? data : null);
    }

    public bool write(Data data)
    {
        if (!(usable && (!refuses)))
        {
            return false;
        }
        this.data = data;
        return true;
    }

    public void erase()
    {
        data = null;
    }
}

internal sealed class AgentTrust : ObservableObject
{
    public List<RememberedAgent> remembered = new List<RememberedAgent> {  };

    private readonly AgentVault vault;

    public readonly bool usable;

    public void suspend(string client, RememberedAgent.ID? also = null)
    {
        var next = remembered.map((entry) => { var entry = entry; if (((entry.client == client) || (entry.id == also))) {     entry.suspended = true; } return entry; });
        if (!((next != remembered)))
        {
            return;
        }
        if ((!save)(next))
        {
            remembered = next;
            AgentIdentity.log.error("a stopped agent's suspension couldn't be kept in the keychain; it holds until Search quits");
        }
    }

    public bool rememberSimulated(string client, string requirement, DateTimeOffset added = DateTimeOffset.UtcNow)
    {
        if (!(Store.testing && usable))
        {
            return false;
        }
        return keep(new RememberedAgent(client: client, requirement: requirement, team: "TESTTEAM", identifier: "probe", signer: "a probe", path: "", added: added, used: added, simulated: true));
    }

    private bool keep(RememberedAgent entry)
    {
        var next = remembered.filter((__swiftArg5_0) => (__swiftArg5_0.id != entry.id));
        next.append(entry);
        return save(next);
    }

    public static RememberedAgent? match(string client, AgentLauncher? launcher, HashSet<string> passed, List<RememberedAgent> among, bool testing = Store.testing, DateTimeOffset now = DateTimeOffset.UtcNow)
    {
        if (!((launcher is { } __swiftOptional9)))
        {
            return null;
        }
        return among.first((entry) => { if (!((entry.client == client) && passed.contains(entry.requirement) && (entry.suspended != true) && (!entry.expired)(at: now))) {     return false; } if ((entry.simulated == true)) {     return testing; } return (__swiftOptional9.unrememberable == null); });
    }
}
