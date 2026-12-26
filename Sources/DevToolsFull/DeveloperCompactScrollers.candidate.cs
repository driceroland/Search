// Generated from Sources/DevToolsFull/DeveloperCompactScrollers.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperCompactScrollers(DeveloperPanel panel, bool drawer) : NSViewRepresentable
{
    public DeveloperPanel panel { get; init; } = panel;
    public bool drawer { get; init; } = drawer;
    public Probe makeNSView(Context context)
    {
        return new Probe();
    }

    public void updateNSView(Probe view, Context context)
    {
        view.update(key: $"{(panel)}|{(drawer)}");
    }

    public static void dismantleNSView(Probe view, void coordinator)
    {
        view.stop();
    }

    public sealed class Probe : NSView
    {
        private NSObjectProtocol? observer;

        private string? key;

        private bool pending = false;

        public void stop()
        {
            if ((observer is { } __swiftOptional1))
            {
                NotificationCenter.@default.removeObserver(__swiftOptional1);
            }
            observer = null;
        }

        public void update(string key)
        {
            if ((key != key))
            {
                key = key;
                burst();
            }
            else
            {
                coalesce();
            }
        }
    }
}
