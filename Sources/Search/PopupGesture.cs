namespace Search.Core;

public sealed class PopupGesture
{
    private string? origin;
    private double time = double.NegativeInfinity;
    private bool input, consumed, handed, onPage, menu;
    private Guid? made;

    public bool Middle { get; private set; }
    public bool Command { get; private set; }
    public bool Shift { get; private set; }
    public bool Pointer { get; private set; }
    public Uri? Link { get; private set; }
    public bool Behind => (Middle || Command) && !Shift;
    public bool Held => Command || Shift;
    public static double Now => Environment.TickCount64 / 1000d;

    public static string? OriginKey(string scheme, string host, int port) =>
        scheme.Length == 0 || host.Length == 0 ? null : $"{scheme}://{host}:{port}";

    public static string? Origin(Uri? url) =>
        url is { Scheme: "http" or "https" } ? OriginKey(url.Scheme, url.IdnHost, url.Port) : null;

    public void Record(string? origin, string kind, double now, bool mainFrame = false, bool command = false,
        bool shift = false, bool pointer = false, Uri? link = null)
    {
        var middle = kind == "middle";
        if (middle) kind = "input";
        if (kind != "input" && input && this.origin == origin && Recent(now))
        {
            if (kind == "menu") { menu = true; Pointer = false; }
            Link ??= link;
            return;
        }
        this.origin = origin;
        time = now;
        made = null;
        consumed = handed = false;
        onPage = mainFrame;
        menu = kind == "menu";
        input = kind != "click";
        Middle = middle;
        Command = command;
        Shift = shift;
        Pointer = pointer && !menu;
        Link = link;
    }

    public bool Recent(double now) => now >= time && now - time <= 5;
    public bool Spent(double now) => consumed && Recent(now);

    public bool Take(string? origin, double now, bool mainFrame = false)
    {
        if (consumed || !Recent(now) || !mainFrame && (origin == null || this.origin != origin)) return false;
        consumed = true;
        return true;
    }

    public bool TakeHandOff(string? origin, double now)
    {
        if (handed || !Recent(now) || origin == null || !onPage && this.origin != origin) return false;
        handed = true;
        return true;
    }

    public void Opened(Guid tab) => made = tab;

    public Guid? Claim(double now)
    {
        if (!Recent(now)) return null;
        if (consumed && made.HasValue) return made;
        consumed = true;
        return null;
    }

    public void MenuClosed(double now)
    {
        if (!menu) return;
        menu = false;
        if (!consumed && time <= now) time = now;
    }

    public void Clear()
    {
        origin = null;
        Link = null;
        made = null;
        time = double.NegativeInfinity;
        consumed = input = onPage = menu = handed = false;
        Middle = Command = Shift = Pointer = false;
    }

    public static bool LeavesDocument(Uri? to, Uri? from, bool reload, string? method)
    {
        if (reload || !(method ?? "GET").Equals("GET", StringComparison.OrdinalIgnoreCase) ||
            to == null || from == null || to.Fragment.Length == 0) return true;
        return to.GetLeftPart(UriPartial.Query) != from.GetLeftPart(UriPartial.Query);
    }
}

public static partial class PopupGestureRelay
{
    public sealed record Press(string Kind, bool Command, bool Shift, bool Mouse, Uri? Link);

    public static Press? Read(string body)
    {
        if (body.Length > 2048) return null;
        var lines = body.Split('\n', 2);
        var parts = lines[0].Split('+');
        if (parts[0] is not ("input" or "middle" or "click" or "menu") ||
            parts.Skip(1).Any(part => part is not ("cmd" or "shift" or "mouse"))) return null;
        var link = lines.Length == 2 && Uri.TryCreate(lines[1], UriKind.Absolute, out var address) ? address : null;
        return new Press(parts[0], parts.Contains("cmd"), parts.Contains("shift"), parts.Contains("mouse"), link);
    }
}
