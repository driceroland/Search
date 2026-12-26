// Generated from Sources/DevToolsFull/DeveloperNetworkMediaPreview.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperResponseMedia
{
    public enum Kind
    {
        font,
        audio,
        video,
    }

    private static readonly HashSet<string> fontTypes = new[] { "application/font-woff", "application/x-font-woff", "application/font-woff2", "application/x-font-woff2", "application/x-font-ttf", "application/x-font-truetype", "application/x-font-otf", "application/x-font-opentype", "application/font-sfnt", "application/vnd.ms-opentype", "application/font-ttf", "application/font-otf" };

    private static readonly HashSet<string> fontExtensions = new[] { "woff", "woff2", "ttf", "otf", "ttc", "otc" };

    private static readonly HashSet<string> audioExtensions = new[] { "mp3", "m4a", "aac", "wav", "oga", "opus", "flac", "weba", "aif", "aiff" };

    private static readonly HashSet<string> videoExtensions = new[] { "mp4", "m4v", "mov", "webm", "ogv", "ogg" };

    public static string pathExtension(string url)
    {
        return ((new URL(@string: url)?.pathExtension ?? "")).lowercased();
    }
}

internal static class DeveloperFontSample
{
    public static string text
    {
        get
        {
            return lines.joined(separator: "\n");
        }
    }

    public static readonly List<double> sizes = new List<double> { 12, 18, 24, 36, 48 };
}

internal record struct DeveloperFontPreview(Data data) : View
{
    public Data data { get; init; } = data;
    private List<CTFont> fonts = new List<CTFont> {  };

    private bool loaded = false;
}

internal record struct DeveloperMediaPreview(Data? data, string url, string? mimeType, bool audio) : View
{
    public Data? data { get; init; } = data;
    public string url { get; init; } = url;
    public string? mimeType { get; init; } = mimeType;
    public bool audio { get; init; } = audio;
    private Uri? @file;

    private Uri? written;

    private bool loaded = false;
}

private record struct DeveloperPlayerView(Uri url) : NSViewRepresentable
{
    public Uri url { get; init; } = url;
    public static void dismantleNSView(AVPlayerView view, void coordinator)
    {
        view.player?.pause();
        view.player = null;
    }
}
