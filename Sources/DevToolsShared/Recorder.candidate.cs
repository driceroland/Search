// Generated from Sources/DevToolsShared/Recorder.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsShared;

public record struct RecordedStep
{
    public enum Kind
    {
        setViewport,
        navigate,
        click,
        doubleClick,
        change,
        keyDown,
        keyUp,
        scroll,
        waitForElement,
    }

    public static class KindRawValues
    {
        public static string RawValue(Kind value) => value switch
        {
            Kind.setViewport => "setViewport",
            Kind.navigate => "navigate",
            Kind.click => "click",
            Kind.doubleClick => "doubleClick",
            Kind.change => "change",
            Kind.keyDown => "keyDown",
            Kind.keyUp => "keyUp",
            Kind.scroll => "scroll",
            Kind.waitForElement => "waitForElement",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public Kind kind;

    public List<List<string>> selectors = new List<List<string>> {  };

    public string? url;

    public string? title;

    public string? value;

    public string? key;

    public double? offsetX;

    public double? offsetY;

    public double? x;

    public double? y;

    public long? width;

    public long? height;

    public string? button;

    public bool navigates = false;

    public RecordedStep(Kind kind)
    {
        this.kind = kind;
    }
}

public record struct Recording
{
    public string title;

    public List<RecordedStep> steps;

    public static readonly long largestFile = 5_000_000;

    public static readonly long mostSteps = 2_000;

    public Recording(string title, List<RecordedStep> steps)
    {
        this.title = title;
        this.steps = steps;
    }
}

public sealed class RecorderModel : ObservableObject
{
    public string? notice;

    private Task<void, Never>? playback;

    public void end()
    {
        stop();
        playback?.cancel();
    }

    public void remove(RecordedStep step)
    {
        recording.steps.removeAll((__swiftArg4_0) => (__swiftArg4_0.id == step.id));
    }
}
