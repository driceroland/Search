// Generated from Sources/Search/Markdown.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Markdown
{
    public record struct Page(string? title, string html);

    public record struct LocalRendering(Func<string, string?> image, Func<string?, string, string> code)
    {
        public Func<string, string?> image { get; init; } = image;
        public Func<string?, string, string> code { get; init; } = code;
    }
}

private struct Parser
{
    public readonly Uri? @base;

    public Dictionary<string, (string, string?)> references;

    public readonly Markdown.LocalRendering? local;

    private bool stopped
    {
        get
        {
            return ((local != null) && Task.isCancelled);
        }
    }

    public Dictionary<string, long> ids = new Dictionary<string, long> {  };

    public Parser(Uri? @base, Dictionary<string, (string, string?)> references, Markdown.LocalRendering? local = null)
    {
        this.@base = @base;
        this.references = references;
        this.local = local;
    }

    public static bool starts(string bare)
    {
        return ((((((fence(bare) != null) || (atx(bare) != null)) || isRule(bare)) || bare.hasPrefix(">")) || bare.hasPrefix("<!--")) || isTagLine(bare));
    }

    public static bool closesFence(string line, string opening)
    {
        return (line.hasPrefix(opening) && line.allSatisfy)((__swiftArg3_0) => (__swiftArg3_0 == opening.first));
    }

    public record struct Marker(long indent, bool ordered, long start, Character sign, long content);

    public string render(List<Block> blocks, bool tight)
    {
        List<string> parts = new List<string> {  };
        foreach (var block in blocks)
        {
            if (stopped)
            {
                break;
            }
            var html = render(block, tight: tight);
            if ((!html.isEmpty))
            {
                parts.append(html);
            }
        }
        return parts.joined(separator: "\n");
    }

    public string inline(string text)
    {
        return new Inline(@base: @base, references: references, local: local).render(text, bounded: (local != null));
    }
}

private record struct Inline(Uri? @base, Dictionary<string, (string, string?)> references, Markdown.LocalRendering? local)
{
    public Uri? @base { get; init; } = @base;
    public Dictionary<string, (string, string?)> references { get; init; } = references;
    public Markdown.LocalRendering? local { get; init; } = local;
    public static readonly string tagPattern = "^</?[A-Za-z][A-Za-z0-9-]*(\\s+[^\\s=>/\"']+(\\s*=\\s*(\"[^\"]*\"|'[^']*'|\\{[^}]*\\}|[^\\s\"'=<>`]+))?)*\\s*/?>";

    private static readonly HashSet<string> callouts = new[] { "note", "tip", "info", "warning", "caution", "danger", "check", "callout", "aside", "admonition" };

    public struct Scanner
    {
        public readonly List<Character> characters;

        public long position = 0;

        private long remainingSteps;

        public bool exhausted
        {
            get
            {
                return (remainingSteps <= 0);
            }
        }

        public Scanner(List<Character> characters, bool bounded = false)
        {
            this.characters = characters;
            remainingSteps = (bounded ? ((characters.count * 12) + 128) : Int.max);
        }

        public Character? peek(long ahead = 0)
        {
            return (((!exhausted) && ((position + ahead) < characters.count)) ? characters[(position + ahead)] : null);
        }

        public void advance()
        {
            position += 1;
            remainingSteps -= 1;
        }

        public string run(Character of)
        {
            string run = "";
            while ((peek() == of))
            {
                run.append(of);
                advance();
            }
            return run;
        }
    }
}
