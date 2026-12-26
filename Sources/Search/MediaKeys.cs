namespace Search.Core;

/// The last audible page has first claim on Search's transport controls.
/// Once every page is quiet, the most recently paused one gets ten seconds.
/// A single Windows media session means an older pause needs no timer of its own.
public sealed class MediaKeysKeeper<T> where T : class
{
    public const int WaitMilliseconds = 10_000;
    private readonly List<T> sounding = [];
    public T? Paused { get; private set; }
    public long? Deadline { get; private set; }
    public bool Keeping => Paused != null && Deadline == null;
    public bool Playing => sounding.Count > 0;
    public T? Target => Playing ? sounding[^1] : Paused;

    public void Heard(T tab, bool playing, long now)
    {
        if (playing)
        {
            Forget(tab);
            sounding.Add(tab);
        }
        else if (sounding.Remove(tab))
        {
            Paused = tab;
            Deadline = now + WaitMilliseconds;
        }
    }

    // now uses a monotonic millisecond clock. Reevaluate on timer expiry,
    // app deactivation, preference changes, and leaving picture in picture.
    public void Refresh(long now, bool active, bool keepsInBackground, bool inPicture = false)
    {
        if (Deadline is long end && now >= end) Deadline = null;
        if (Keeping && !active && !keepsInBackground && !inPicture) Paused = null;
    }

    public void Forget(T tab)
    {
        sounding.Remove(tab);
        if (!ReferenceEquals(Paused, tab)) return;
        Paused = null;
        Deadline = null;
    }
}
