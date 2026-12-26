// Generated from Sources/DevToolsFull/DeveloperStyleAngle.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperAngle
{
    public enum Unit
    {
        deg,
        grad,
        rad,
        turn,
    }

    public static class UnitRawValues
    {
        public static string RawValue(Unit value) => value switch
        {
            Unit.deg => "deg",
            Unit.grad => "grad",
            Unit.rad => "rad",
            Unit.turn => "turn",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public double value;

    public Unit unit;

    public DeveloperAngle(double value, Unit unit)
    {
        this.value = value;
        this.unit = unit;
    }

    public double degrees
    {
        get
        {
            return Self.degrees(value, from: unit);
        }
    }

    public DeveloperAngle converted(Unit to)
    {
        return new DeveloperAngle(value: Self.value(fromDegrees: degrees, @in: to), unit: to);
    }

    public string css
    {
        get
        {
            return (DeveloperStyleEditing.format(value) + unit.rawValue);
        }
    }

    public DeveloperAngle dialed(double to, bool snapping)
    {
        var shown = (snapping ? Self.snap(to) : to);
        return new DeveloperAngle(value: Self.value(fromDegrees: shown, @in: unit), unit: unit).roundedByUnit();
    }

    public static double snap(double degrees, double step = 15)
    {
        return normalized((((degrees / step)).rounded() * step));
    }

    public static double normalized(double degrees)
    {
        var turned = degrees.truncatingRemainder(dividingBy: 360);
        return ((turned < 0) ? (turned + 360) : turned);
    }

    public static string replacing(long index, string @in, DeveloperAngle with)
    {
        var found = matches(@in: @in);
        if (!(found.indices.contains(index)))
        {
            return @in;
        }
        return @in.replacingCharacters(@in: found[index].range, with: with.css);
    }
}

internal record struct DeveloperAngleSwatch(string value, long index, Action<string>? onChange) : View
{
    public string value { get; init; } = value;
    public long index { get; init; } = index;
    public Action<string>? onChange { get; init; } = onChange;
    private bool shown = false;
}

internal record struct DeveloperAngleClock(double degrees, double lineWidth = 1) : View
{
    public double degrees { get; init; } = degrees;
}

internal record struct DeveloperAngleEditor(Action<DeveloperAngle> onChange) : View
{
    public Action<DeveloperAngle> onChange { get; init; } = onChange;
    public DeveloperAngle angle;

    private bool focused;

    private readonly double size = 110;

    private void set(DeveloperAngle @new)
    {
        if (!((@new != angle)))
        {
            return;
        }
        angle = @new;
        onChange(@new);
    }
}
