// Generated from Sources/DevToolsShared/LighthouseRun.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsShared;

internal sealed class LighthouseModel : ObservableObject
{
    public bool running = false;

    public string stage = "";

    public LighthouseReport? report;

    public string? notice;

    private bool observing = false;

    private Task<void, Never>? task;

    public static readonly string key = "lighthouse";

    private bool restoring = false;

    public void cancel()
    {
        task?.cancel();
        task = null;
        if ((session is { } __swiftOptional4))
        {
            finish(__swiftOptional4);
        }
        running = false;
    }

    private bool lent = false;

    private void finish(DevToolsSession session)
    {
        if (observing)
        {
            observing = false;
            session.rearm();
        }
        if (lent)
        {
            lent = false;
            session.device.on = false;
        }
    }
}

internal record struct Robots(long status, string body)
{
}

internal record struct LighthouseInput(LighthouseMode mode, LighthouseFormFactor form, Dictionary<string, Any> page, Dictionary<string, Any>? metrics = null, double? speedIndex = null, HTTPURLResponse? response = null, Robots? robots = null);

internal static class LighthouseAudits
{
    public struct Resource
    {
        public readonly string url;

        public readonly string type;

        public readonly double start;

        public readonly double end;

        public readonly double transfer;

        public readonly double encoded;

        public readonly double decoded;

        public double bytes
        {
            get
            {
                return Math.Max(transfer, encoded);
            }
        }
    }
}
