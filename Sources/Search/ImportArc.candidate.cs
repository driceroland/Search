// Generated from Sources/Search/ImportArc.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct ArcSidebar(List<Item> favorites, Dictionary<string, List<Item>> favoritesByProfile, List<Space> spaces, Dictionary<string, string>? profileNames, List<Item> everySpace, Dictionary<string, string> spaceNames)
{
    public record struct Item(string title, Uri url, string? name = null);

    public record struct Folder(string title, List<Node> items, long? color = null);

    public record struct Space(string name, string? emoji, string symbol, string profile, List<Node> pinned, long colour, SpaceGradient? gradient, List<Item>? favorites, List<Open> open);

    public record struct Open(Item item, string? group = null);

    public long pinnedCount
    {
        get
        {
            return spaces.reduce(0, (__swiftArg1_0, __swiftArg1_1) => ((__swiftArg1_0 + Arc.count)(__swiftArg1_1.pinned) + ((__swiftArg1_1.favorites?.count ?? 0))));
        }
    }
}

internal static class Arc
{
    public static Uri @file
    {
        get
        {
            return Chromium.@base.appendingPathComponent("Arc/StorableSidebar.json");
        }
    }

    public static (long spaces, long pinned)? counts(string? profile)
    {
        return sidebar(profile: profile).map((__swiftArg2_0) => (__swiftArg2_0.spaces.count, (__swiftArg2_0.pinnedCount + __swiftArg2_0.favorites.count)));
    }

    private static readonly Dictionary<string, string> byArcIcon = new Dictionary<string, string> { ["construction"] = "chevron.left.forwardslash.chevron.right", ["people"] = "heart", ["star"] = "sparkles", ["bulb"] = "lightbulb", ["leaf"] = "leaf", ["pizza"] = "cup.and.saucer" };

    private static readonly List<(string, List<string>)> byEmoji = new List<(string, List<string>)> { ("briefcase", new[] { "💼", "👔", "📊", "📈", "🗂" }), ("building.2", new[] { "🏢", "🏛", "🏙" }), ("house", new[] { "🏠", "🏡", "🛋" }), ("desktopcomputer", new[] { "🖥" }), ("laptopcomputer", new[] { "💻" }), ("terminal", new[] { "⌨", "🧑‍💻", "👨‍💻", "👩‍💻" }), ("chevron.left.forwardslash.chevron.right", new[] { "🧑‍🔧", "🛠", "🔧", "⚙" }), ("sparkles", new[] { "✨", "🤖", "🪄", "⭐", "🌟" }), ("brain.head.profile", new[] { "🧠" }), ("lightbulb", new[] { "💡" }), ("gamecontroller", new[] { "🎮", "🕹", "👾" }), ("beach.umbrella", new[] { "🏖", "🌴", "⛱", "🏝" }), ("cup.and.saucer", new[] { "☕", "🍵", "🫖" }), ("music.note", new[] { "🎵", "🎶", "🎧", "🎸", "🎹" }), ("film", new[] { "🎬", "🍿", "📺", "🎥" }), ("paintpalette", new[] { "🎨", "🖌", "🖍", "✏" }), ("camera", new[] { "📷", "📸" }), ("book", new[] { "📚", "📖", "📕", "📘", "📰" }), ("graduationcap", new[] { "🎓", "🏫", "✍" }), ("cart", new[] { "🛒", "🛍", "💸", "💰", "💳" }), ("airplane", new[] { "✈", "🧳", "🌍", "🌎", "🌏", "🗺" }), ("dumbbell", new[] { "🏋", "💪", "🏃", "⚽", "🏀" }), ("leaf", new[] { "🌿", "🌱", "🍃", "🦋", "🌸", "🌳" }), ("heart", new[] { "❤", "💖", "💕", "🥰", "😍" }) };

    private static readonly List<(string, List<string>)> byWord = new List<(string, List<string>)> { ("briefcase", new[] { "work", "job", "office", "boulot", "travail", "client" }), ("house", new[] { "home", "perso", "personal", "maison", "family", "famille" }), ("chevron.left.forwardslash.chevron.right", new[] { "code", "dev", "github", "eng" }), ("sparkles", new[] { "ai", "gpt", "claude", "llm" }), ("graduationcap", new[] { "school", "study", "studies", "course", "cours", "uni", "école" }), ("book", new[] { "read", "lecture", "news", "research" }), ("paintpalette", new[] { "design", "art", "creative", "figma" }), ("music.note", new[] { "music", "musique" }), ("gamecontroller", new[] { "game", "gaming", "jeu" }), ("cart", new[] { "shop", "achat", "money", "finance" }), ("airplane", new[] { "travel", "trip", "voyage" }), ("dumbbell", new[] { "sport", "gym", "fitness" }), ("film", new[] { "film", "movie", "video", "watch" }) };
}
