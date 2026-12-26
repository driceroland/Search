// Generated from Sources/Search/AgentControl.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct AgentConsent
{
    public AgentConsent() { }

    public enum State
    {
        connected,
        asking,
        allowed,
        refused,
        ended,
    }

    public enum Use
    {
        read,
        drive,
    }

    public State state = State.connected;

    public bool seesTabs = false;
}

internal static class AgentRules
{
    public static bool mayLoad(Uri url)
    {
        return new[] { "http", "https", "about", "blob", "data" }.contains((url.scheme?.lowercased() ?? ""));
    }

    public record struct Condition(Dictionary<string, Any> page, string? url = null, string? title = null, bool gone = false)
    {
        public bool none
        {
            get
            {
                return ((page.isEmpty && (url == null)) && (title == null));
            }
        }

        public bool met(bool page, string url, string title)
        {
            var all = page;
            if ((url is { } __swiftOptional2))
            {
                all = (all && AgentRules.url(url).contains(__swiftOptional2));
            }
            if ((title is { } __swiftOptional3))
            {
                all = (all && title.contains(__swiftOptional3));
            }
            return (gone ? (!all) : all);
        }
    }

    public static bool typeable(string text)
    {
        return (!text.unicodeScalars.contains)((__swiftArg4_0) => (CharacterSet.controlCharacters.contains(__swiftArg4_0) && (!"\t\n\r".unicodeScalars.contains)(__swiftArg4_0)));
    }

    public static string? refusal(Tab @for, bool own, AgentConsent consent, AgentConsent.Use use)
    {
        if (@for.shy)
        {
            return "stale_page";
        }
        return (consent.may(use, own: own) ? null : "not_yours");
    }

    public static string place(Space? space, string named, string profile)
    {
        if ((space is { } __swiftOptional11))
        {
            var profile = Profiles.shared.profile(__swiftOptional11.profileID).name;
            return ($"the space “{(__swiftOptional11.name)}”" + ((Profiles.shared.several ? $" of profile “{(profile)}”" : "")));
        }
        var of = (profile.isEmpty ? "" : $"profile “{(clientName(profile))}”");
        return (named.isEmpty ? ("the " + of) : ($"the space “{(clientName(named))}”" + ((of.isEmpty ? "" : (" of " + of)))));
    }
}

internal record struct AgentPace(double burst = 8.0, double perSecond = 5.0)
{
    private double? tokens;

    private TimeInterval? last;

    public TimeInterval delay(TimeInterval at)
    {
        var have = (tokens ?? burst);
        if ((last is { } __swiftOptional12))
        {
            have = Math.Min(burst, ((have + max)(0, (at - __swiftOptional12)) * perSecond));
        }
        last = at;
        have -= 1;
        tokens = have;
        return ((have >= 0) ? 0 : (-(have / perSecond)));
    }
}

internal record struct AgentRefusal(string code, string message, string hint = "") : Error
{
    public string code { get; init; } = code;
    public string message { get; init; } = message;
}

internal sealed class AgentSession : ObservableObject, Identifiable
{
    private readonly int fd;

    public readonly string program;

    public string client = "";

    public string? askedFor;

    private Space? wanted;

    public TimeInterval askedUptime = 0;

    public bool wantsTabs = false;

    public bool wantsAlways = false;

    public bool auto = false;

    private RememberedAgent.ID? admittedBy;

    public bool justAdmitted = false;

    public AgentLauncher? launcher;

    private audit_token_t? token;

    private bool greeted = false;

    private bool simulated = false;

    public bool busy = true;

    private bool waiting = false;

    public string? noAlways
    {
        get
        {
            if (!(AgentTrust.shared.usable))
            {
                return "this copy of Search has nowhere safe to keep it";
            }
            if (!((launcher is { } __swiftOptional13)))
            {
                return "Search couldn't tell which program started it";
            }
            return __swiftOptional13.unrememberable;
        }
    }

    private DispatchSourceRead? source;

    private DispatchSourceWrite? writer;

    private NSObjectProtocol? closing;

    private List<Dictionary<string, Any>> inbox = new List<Dictionary<string, Any>> {  };

    private bool working = false;

    private Action? hello;

    private Dictionary<string, Tab.ID> pages = new Dictionary<string, Tab.ID> {  };

    private Dictionary<string, long> snaps = new Dictionary<string, long> {  };

    private long counter = 0;

    private AgentSession(int fd, string program)
    {
        this.fd = fd;
        this.program = program;
    }

    private void forget(string handle)
    {
        pages[handle] = null;
        snaps[handle] = null;
    }
}

internal sealed class AgentControl : ObservableObject
{
    public static readonly TimeInterval quiet = 10;

    public static readonly long mostAgents = 16;

    public static readonly TimeInterval idle = 8;

    public static readonly TimeInterval letGo = 300;

    private static readonly string key = "__searchAgent";

    public List<AgentSession> sessions = new List<AgentSession> {  };

    public List<AgentSession> allowed = new List<AgentSession> {  };

    public bool running = false;

    private int listener = (-1);

    private DispatchSourceRead? accepting;

    private Timer? watch;

    public void stop()
    {
        foreach (var session in sessions)
        {
            end(session, "the setting was turned off");
        }
        if (!(running))
        {
            return;
        }
        accepting?.cancel();
        accepting = null;
        close(listener);
        listener = (-1);
        unlink(Self.socket.path);
        running = false;
        Self.log.notice("closed");
    }

    public void stopSession(AgentSession? one = null)
    {
        foreach (var session in (one.map((__swiftArg22_0) => new[] { __swiftArg22_0 }) ?? sessions))
        {
            end(session, "stopped from the window");
        }
    }

    private void question(AgentSession session)
    {
        session.consent.hello();
        session.asked = DateTimeOffset.UtcNow;
        session.askedUptime = ProcessInfo.processInfo.systemUptime;
    }

    private bool clicked(NSEvent? @event, NSView? on, AgentSession session)
    {
        var ok = AgentRules.isClick(@event, on: on, @in: session.browser?.window, after: (session.askedUptime + 0.5));
        if ((!ok))
        {
            Self.log.notice("a press that was no fresh click on the question was ignored");
        }
        return ok;
    }

    private static string profileName(AgentSession session)
    {
        return (session.browser.map((__swiftArg29_0) => Profiles.shared.profile(__swiftArg29_0.profileID).name) ?? "");
    }

    public long admissions = 0;

    public TimeInterval? idleForTest;

    public TimeInterval? letGoForTest;
}
