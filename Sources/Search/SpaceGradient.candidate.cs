// Generated from Sources/Search/SpaceGradient.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SpaceGradient
{
    public List<string> colours;

    public double angle;

    public bool grain;

    public static readonly double defaultAngle = 135;

    public static readonly long most = 3;

    public SpaceGradient(List<string> colours, double angle = SpaceGradient.defaultAngle, bool grain = false)
    {
        this.colours = colours;
        this.angle = angle;
        this.grain = grain;
    }

    private enum CodingKeys
    {
        colours,
        angle,
        grain,
    }

    private static class CodingKeysRawValues
    {
        public static string RawValue(CodingKeys value) => value switch
        {
            CodingKeys.colours => "colours",
            CodingKeys.angle => "angle",
            CodingKeys.grain => "grain",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public bool usable
    {
        get
        {
            return (drawn.count >= 2);
        }
    }

    private static string swatch(string name)
    {
        return (swatches.first((__swiftArg4_0) => (__swiftArg4_0.name == name))?.hex ?? "#808080");
    }

    public static readonly List<(string name, SpaceGradient gradient)> presets = new List<(string name, SpaceGradient gradient)> { ("Sunrise", new SpaceGradient(colours: new[] { swatch("Amber"), swatch("Pink") })), ("Lagoon", new SpaceGradient(colours: new[] { swatch("Teal"), swatch("Blue") })), ("Orchard", new SpaceGradient(colours: new[] { swatch("Lime"), swatch("Teal") })), ("Dusk", new SpaceGradient(colours: new[] { swatch("Indigo"), swatch("Magenta"), swatch("Orange") })), ("Glacier", new SpaceGradient(colours: new[] { swatch("Cyan"), swatch("Indigo") })), ("Ember", new SpaceGradient(colours: new[] { swatch("Red"), swatch("Amber") })) };

    public static SpaceGradient starting(long from)
    {
        var from = new[] { "", "Blue", "Green", "Orange", "Red", "Violet" };
        var to = new[] { "", "Violet", "Teal", "Pink", "Amber", "Pink" };
        if (!(from.indices.contains(from) && (from > 0)))
        {
            return presets[1].gradient;
        }
        return new SpaceGradient(colours: new[] { swatch(from[from]), swatch(to[from]) });
    }
}

internal record struct OKLab
{
    public double L;

    public double a;

    public double b;

    public OKLab(double L, double a, double b)
    {
        this.L = L;
        this.a = a;
        this.b = b;
    }

    public double chroma
    {
        get
        {
            return (((a * a) + (b * b))).squareRoot();
        }
    }

    public (double, double, double) linear
    {
        get
        {
            var l = Math.Pow(((L + (0.3963377774 * a)) + (0.2158037573 * b)), 3);
            var m = Math.Pow(((L - (0.1055613458 * a)) - (0.0638541728 * b)), 3);
            var s = Math.Pow(((L - (0.0894841775 * a)) - (1.2914855480 * b)), 3);
            return ((((4.0767416621 * l) - (3.3077115913 * m)) + (0.2309699292 * s)), (-(((1.2684380046 * l) + (2.6097574011 * m)) - (0.3413193965 * s))), (-(((0.0041960863 * l) - (0.7034186147 * m)) + (1.7076147010 * s))));
        }
    }

    public static readonly double mostChroma = 0.20;

    public OKLab held
    {
        get
        {
            var lightness = Math.Min(Math.Max(L, Self.lightnessBand.lowerBound), Self.lightnessBand.upperBound);
            var scale = ((chroma > Self.mostChroma) ? (Self.mostChroma / chroma) : 1);
            return new OKLab(L: lightness, a: (a * scale), b: (b * scale));
        }
    }

    public OKLab mix(OKLab other, double t)
    {
        var @out = new OKLab(L: (L + (((other.L - L)) * t)), a: (a + (((other.a - a)) * t)), b: (b + (((other.b - b)) * t)));
        var wanted = (chroma + (((other.chroma - chroma)) * t));
        var has = @out.chroma;
        if ((has > 1e-4))
        {
            @out.a *= (wanted / has);
            @out.b *= (wanted / has);
        }
        return @out;
    }

    public static OKLab along(List<OKLab> colours, double at)
    {
        if (!((colours.count > 1)))
        {
            return (colours.first ?? new OKLab(L: 0.7, a: 0, b: 0));
        }
        var spot = (Math.Min(Math.Max(at, 0), 1) * Double)((colours.count - 1));
        var at = Math.Min(checked((long)(spot)), (colours.count - 2));
        return colours[at].mix(colours[(at + 1)], (spot - Double)(at));
    }
}

internal sealed class WindowRoom : ObservableObject
{
    public CGSize size = CGSize.zero;

    public void update(CGSize next)
    {
        if (!(((Math.Abs((next.width - size.width)) >= 0.5) || (Math.Abs((next.height - size.height)) >= 0.5))))
        {
            return;
        }
        size = next;
    }
}

private struct WindowRoomKey : EnvironmentKey
{
    public static readonly WindowRoom? defaultValue = null;
}

internal record struct GradientWash(SpaceGradient gradient, SpaceStrength strength, double weight = 1) : View
{
    public SpaceGradient gradient { get; init; } = gradient;
    public SpaceStrength strength { get; init; } = strength;
}

internal static class Grain
{
    public static readonly double light = 0.035;

    public static readonly double dark = 0.04;
}

internal record struct ColourSwatches(long? selected, Action<long> choose) : View
{
    public long? selected { get; init; } = selected;
    public Action<long> choose { get; init; } = choose;
    public static readonly double dot = 22;
}

internal struct SpaceLookPicker : View
{
    public Browser browser;

    public readonly Guid id;

    private bool customOpen;

    private long well = 0;

    public static readonly double width = 288;

    private Space space
    {
        get
        {
            return (browser.spaces.first((__swiftArg10_0) => (__swiftArg10_0.id == id)) ?? browser.space);
        }
    }

    private SpaceLookChoice choice
    {
        get
        {
            return space.lookChoice;
        }
    }

    private SpaceGradient shownGradient
    {
        get
        {
            return (space.gradient.flatMap((__swiftArg11_0) => (__swiftArg11_0.usable ? __swiftArg11_0 : null)) ?? SpaceGradient.starting(from: space.colour));
        }
    }

    public static readonly List<(double angle, string symbol, string name)> directions = new List<(double angle, string symbol, string name)> { (0, "arrow.up", "Up"), (45, "arrow.up.right", "Up and right"), (90, "arrow.right", "Right"), (135, "arrow.down.right", "Down and right"), (180, "arrow.down", "Down"), (225, "arrow.down.left", "Down and left"), (270, "arrow.left", "Left"), (315, "arrow.up.left", "Up and left") };
}

private record struct PickerGlassTint(SpaceLook? look, double clear) : View
{
    public SpaceLook? look { get; init; } = look;
    public double clear { get; init; } = clear;
}

internal static class SpaceLookPopover
{
    private sealed class Watch : NSObject, NSPopoverDelegate
    {
        public Any? keys;

        public void popoverDidClose(Notification notification)
        {
            if ((keys is { } __swiftOptional13))
            {
                NSEvent.removeMonitor(__swiftOptional13);
            }
            keys = null;
            SpaceLookPopover.shown = null;
        }
    }

    private static NSPopover? shown;

    public static NSPoint? anchor;
}

internal record struct GlassSlider(string name) : View
{
    public string name { get; init; } = name;
    public double value;
}
