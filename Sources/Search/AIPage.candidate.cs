// Generated from Sources/Search/AIPage.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class AIPage
{
    public record struct Read(string title, Uri? url, string text, List<string> links, bool cut, bool addressed = false)
    {
        public string title { get; init; } = title;
        public Uri? url { get; init; } = url;
        public string text { get; init; } = text;
        public List<string> links { get; init; } = links;
        public bool cut { get; init; } = cut;
    }

    public static readonly long limit = 24_000;

    public static string newFence()
    {
        return ("page-" + UUID)().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(16);
    }

    private static readonly HashSet<string> fileEndings = new[] { "json", "js", "ts", "md", "txt", "html", "htm", "css", "png", "jpg", "jpeg", "gif", "svg", "pdf", "csv", "xml", "yml", "yaml", "py", "rb", "rs", "swift", "java", "kt", "cpp", "sh", "zip", "gz", "tar", "dmg", "pkg", "exe", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "mp3", "mp4", "mov", "wav", "log", "plist", "ini", "toml" };
}
