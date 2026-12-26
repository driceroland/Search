// Generated from Sources/DevToolsFull/DeveloperHeaderOverrides.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperHeaderOverrides
{
    public static readonly string fileName = ".headers";

    public record struct Header(string name, string value);

    public record struct Rule(string applyTo, List<Header> headers);

    public record struct File(string directory, List<Rule> rules);

    public record struct ParseError(string? errorDescription) : LocalizedError
    {
        public string? errorDescription { get; init; } = errorDescription;
    }

    private static string escape(string text)
    {
        string @out = "";
        foreach (var character in text)
        {
            if ("\\^$.|?*+()[]{}/".contains(character))
            {
                @out.append("\\");
            }
            @out.append(character);
        }
        return @out;
    }

    public static List<(string pattern, List<Header> headers)> compiled(List<File> files)
    {
        return ordered(files).flatMap((@file) => @file.rules.filter((__swiftArg3_0) => (!__swiftArg3_0.headers.isEmpty)).map((__swiftArg4_0) => (pattern(directory: @file.directory, applyTo: __swiftArg4_0.applyTo), __swiftArg4_0.headers)));
    }

    public static List<Header> overrides((string path, string? query) @for, List<File> @in)
    {
        List<Header> result = new List<Header> {  };
        foreach (var rule in compiled(@in))
        {
            result = merge(result, rule.headers);
        }
        return result;
    }

    public static List<Header> apply(List<Header> to, string url, List<File> @in)
    {
        var headers = overrides(@for: url, @in: @in);
        return (headers.isEmpty ? to : merge(to, headers));
    }
}
