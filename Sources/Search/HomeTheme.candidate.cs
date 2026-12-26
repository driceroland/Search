// Generated from Sources/Search/HomeTheme.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal enum HomeTheme
{
    off,
    openRoad,
    desertHighway,
    coastalCliffs,
    mountainLake,
    riceTerraces,
    northernLights,
    saturnRise,
    moonscape,
    cityAtNight,
    monsoonForest,
    stickers,
    solid,
    gradient,
    custom,
}

internal static class HomeThemeRawValues
{
    public static string RawValue(HomeTheme value) => value switch
    {
        HomeTheme.off => "off",
        HomeTheme.openRoad => "openRoad",
        HomeTheme.desertHighway => "desertHighway",
        HomeTheme.coastalCliffs => "coastalCliffs",
        HomeTheme.mountainLake => "mountainLake",
        HomeTheme.riceTerraces => "riceTerraces",
        HomeTheme.northernLights => "northernLights",
        HomeTheme.saturnRise => "saturnRise",
        HomeTheme.moonscape => "moonscape",
        HomeTheme.cityAtNight => "cityAtNight",
        HomeTheme.monsoonForest => "monsoonForest",
        HomeTheme.stickers => "stickers",
        HomeTheme.solid => "solid",
        HomeTheme.gradient => "gradient",
        HomeTheme.custom => "custom",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum StickerPack
{
    space,
    roadTrip,
    ocean,
    jungle,
    streetFood,
    retroTech,
    weather,
    music,
    wonders,
    search,
}

internal static class StickerPackRawValues
{
    public static string RawValue(StickerPack value) => value switch
    {
        StickerPack.space => "space",
        StickerPack.roadTrip => "roadTrip",
        StickerPack.ocean => "ocean",
        StickerPack.jungle => "jungle",
        StickerPack.streetFood => "streetFood",
        StickerPack.retroTech => "retroTech",
        StickerPack.weather => "weather",
        StickerPack.music => "music",
        StickerPack.wonders => "wonders",
        StickerPack.search => "search",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum GradientPreset
{
    dusk,
    sea,
    peach,
    mint,
    mono,
}

internal static class GradientPresetRawValues
{
    public static string RawValue(GradientPreset value) => value switch
    {
        GradientPreset.dusk => "dusk",
        GradientPreset.sea => "sea",
        GradientPreset.peach => "peach",
        GradientPreset.mint => "mint",
        GradientPreset.mono => "mono",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum FieldPosition
{
    centre,
    upper,
}

internal static class FieldPositionRawValues
{
    public static string RawValue(FieldPosition value) => value switch
    {
        FieldPosition.centre => "centre",
        FieldPosition.upper => "upper",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum FieldSize
{
    small,
    medium,
    large,
}

internal static class FieldSizeRawValues
{
    public static string RawValue(FieldSize value) => value switch
    {
        FieldSize.small => "small",
        FieldSize.medium => "medium",
        FieldSize.large => "large",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct HomeTuning
{
    public double intensity = 1.0;

    public double density = 0.5;

    public double scale = 0.5;

    public string solid = "#E8DFD0";

    public string gradientA = "#E9B8A0";

    public string gradientB = "#8E86B8";

    public double angle = 150.0;

    public double fieldClarity = 0;

    public HomeTuning()
    {
    }
}

internal record struct Pen(bool dark, bool night = false)
{
}

internal struct Seeded : RandomNumberGenerator
{
    public ulong state;

    public Seeded(ulong seed)
    {
        state = ((seed == 0) ? 0x9E3779B97F4A7C15 : seed);
    }
}

internal static class HomeRender
{
    private static Dictionary<Key, NSImage> made = new Dictionary<Key, NSImage> {  };

    private static List<Key> order = new List<Key> {  };
}

internal record struct HomeBackground(HomeTheme theme, string? image = null, bool thumbnail = false) : View
{
    public HomeTheme theme { get; init; } = theme;
    public static readonly double chromeTint = 0.55;

    private HomeTuning shown
    {
        get
        {
            var t = tuning;
            if (thumbnail)
            {
                t.intensity = 1;
            }
            return t;
        }
    }

    private static readonly double reference = 480;

    private CGSize drawn(CGSize box)
    {
        if (!(thumbnail))
        {
            return rounded(box);
        }
        if (!((box.width > 0)))
        {
            return box;
        }
        return new CGSize(width: HomeBackground.reference, height: (((HomeBackground.reference * box.height) / box.width)).rounded());
    }

    private double pixels(CGSize box)
    {
        return ((thumbnail && (box.width > 0)) ? ((scale * box.width) / HomeBackground.reference) : scale);
    }

    private static (string key, NSImage image)? picture;
}

partial class Browser
{
    public bool homeBehindChrome
    {
        get
        {
            return ((((prefs.homeThemeBehindSidebar && (!glassy)) && (activeSplit == null)) && ((active?.isBlank ?? true))) && HomeBackground.behind(prefs));
        }
    }
}
