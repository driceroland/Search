namespace Search.Core;

public sealed class CrashCount
{
    private readonly Queue<DateTimeOffset> times = new();

    public bool GaveUp => times.Count > 2;

    public bool Another(DateTimeOffset now)
    {
        while (times.TryPeek(out var oldest) && (now - oldest).TotalSeconds >= 60) times.Dequeue();
        times.Enqueue(now);
        // Only the three most recent failures affect this or any later decision.
        if (times.Count > 3) times.Dequeue();
        return !GaveUp;
    }
}
