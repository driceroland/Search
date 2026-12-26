namespace Search.Core;

public sealed class ExtensionPinDrag
{
    private (double X, double Y)? start;
    private bool dragged;

    public void Begin(double x, double y)
    {
        start = (x, y);
        dragged = false;
    }

    public bool Travel(double x, double y)
    {
        if (start is not { } origin) return false;
        var dx = x - origin.X;
        var dy = y - origin.Y;
        return dragged |= dx * dx + dy * dy >= 16;
    }

    public bool End()
    {
        start = null;
        var consumed = dragged;
        dragged = false;
        return consumed;
    }
}

public static class ExtensionPins
{
    public static string[] Ordered(string[] ids, string[] order)
    {
        var pinned = ids.ToHashSet(StringComparer.Ordinal);
        var seen = new HashSet<string>(StringComparer.Ordinal);
        return order.Concat(ids).Where(id => pinned.Contains(id) && seen.Add(id)).ToArray();
    }

    public static string[] Moving(string id, int index, string[] shown, string[] all)
    {
        var from = Array.IndexOf(shown, id);
        if (from < 0 || index < 0 || index >= shown.Length || index == from) return all;
        var moved = shown.ToHashSet(StringComparer.Ordinal);
        var now = shown.ToList();
        now.RemoveAt(from);
        now.Insert(index, id);
        var next = 0;
        return all.Select(old => moved.Contains(old) && next < now.Count ? now[next++] : old).ToArray();
    }

    public static string[] Pinning(string id, bool pin, string[] pinned)
    {
        var others = pinned.Where(item => item != id);
        return (pin ? others.Append(id) : others).ToArray();
    }
}
