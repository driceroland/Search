// Generated from Sources/DevToolsFull/DeveloperNetworkFilmstrip.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperNetworkFilmstrip : ObservableObject
{
    public record struct Frame(long id, double time, NSImage image)
    {
        public long id { get; init; } = id;
        public double time { get; init; } = time;
        public NSImage image { get; init; } = image;
    }

    public List<Frame> frames = new List<Frame> {  };

    private long nextID = 0;

    private bool capturing = false;

    public void append(NSImage image, double at)
    {
        if (!((frames.count < Self.limit)))
        {
            return;
        }
        frames.append(new Frame(id: nextID, time: at, image: image));
        nextID += 1;
    }
}

internal record struct DeveloperNetworkFilmstripView(double origin) : View
{
    public double origin { get; init; } = origin;
    public DeveloperNetworkFilmstrip filmstrip;

    public double? selected;

    private long? hovered;

    public static readonly double height = 84;

    private string label(DeveloperNetworkFilmstrip.Frame frame)
    {
        return DeveloperNetworkFilmstripView.seconds(Math.Max(0, (((frame.time - origin)) * 1_000)));
    }
}
