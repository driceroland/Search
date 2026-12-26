using System.Text.Json;

namespace Search.Core;

public static partial class PageFind
{
    public const int Limit = 1000;

    public sealed record Spec(string Query, bool MatchCase = false, bool WholeWords = false);
    public sealed record Request(Spec Search, long Generation, int Steps);
    public sealed record Indicator(double X, double Y, double Width, double Height,
        double OffsetX, double OffsetY, double Scale, bool Gliding);

    public sealed record Result(int? Count = null, int? Index = null, bool More = false,
        bool Found = false, bool NativeFallback = false, bool Available = true,
        bool Stale = false, Indicator? Mark = null)
    {
        public bool Missed(bool wholeWords) => Available && !Found && !(NativeFallback && wholeWords);

        public string? Status(string? query, bool wholeWords)
        {
            if (Stale || string.IsNullOrWhiteSpace(query)) return null;
            if (!Available) return "Search unavailable";
            if (NativeFallback)
                return wholeWords ? "Whole words unavailable" : Found ? "Match found" : "No matches";
            if (Index == null || Count is not > 0) return "No matches";
            return $"{Index} of {Count}{(More ? "+" : "")}";
        }
    }

    public static readonly Result Unavailable = new(Available: false);
    public static readonly Result Stale = new(Available: false, Stale: true);

    public static Result Read(JsonElement value)
    {
        if (value.ValueKind != JsonValueKind.Object || !value.TryGetProperty("status", out var status) ||
            status.ValueKind != JsonValueKind.String) return Unavailable;
        switch (status.GetString())
        {
            case "stale": return Stale;
            case "cut" or "pdf": return new(NativeFallback: true);
            case "ok":
                if (!value.TryGetProperty("count", out var count) || count.ValueKind != JsonValueKind.Number ||
                    !count.TryGetInt32(out var total) || !value.TryGetProperty("index", out var index) ||
                    index.ValueKind != JsonValueKind.Number || !index.TryGetInt32(out var current) ||
                    current < 0 || current > total || current == 0 && total > 0) return Unavailable;
                return new(total, current == 0 ? null : current,
                    value.TryGetProperty("more", out var more) && more.ValueKind == JsonValueKind.True,
                    total > 0, Mark: ReadIndicator(value));
            default: return Unavailable;
        }
    }

    private static Indicator? ReadIndicator(JsonElement value)
    {
        if (!value.TryGetProperty("indicator", out var box) || box.ValueKind != JsonValueKind.Object) return null;
        double Number(string key) => box.TryGetProperty(key, out var item) && item.ValueKind == JsonValueKind.Number &&
            item.TryGetDouble(out var number) && double.IsFinite(number) ? number : double.NaN;
        var x = Number("x");
        var y = Number("y");
        var width = Number("width");
        var height = Number("height");
        var dx = Number("offsetX");
        var dy = Number("offsetY");
        var scale = Number("scale");
        if (!(width > 0 && height > 0 && scale > 0 && double.IsFinite((x - dx + width) * scale) &&
            double.IsFinite((y - dy + height) * scale))) return null;
        return new(x, y, width, height, dx, dy, scale, Number("gliding") == 1);
    }

    // Only the latest query waits behind the one in progress. Coalesce Next and Previous
    // with that query, preserving the number of steps even while a large document is scanned.
    public sealed class Requests
    {
        private static long serial;
        private Spec? spec;
        private int steps;
        private bool fresh;

        public long Generation { get; private set; }
        public bool Pending => fresh || steps != 0;

        public bool Set(Spec search)
        {
            if (spec == search) return false;
            spec = search;
            Generation = Interlocked.Increment(ref serial);
            fresh = true;
            steps = 0;
            return true;
        }

        public void Move(bool previous)
        {
            if (spec != null) steps += previous ? -1 : 1;
        }

        public Request? Take()
        {
            if (spec == null || !Pending) return null;
            var request = new Request(spec, Generation, steps);
            fresh = false;
            steps = 0;
            return request;
        }
    }
}

public static class FindBar
{
    public static bool Forward(bool? shift) => shift != true;

    public static bool Narrow(double availableWidth) => availableWidth < 290;
    public static double FieldWidth(double availableWidth) =>
        Math.Clamp(availableWidth - (Narrow(availableWidth) ? 80 : 130), 40, 160);
}
