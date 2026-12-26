// Generated from Sources/Search/CaptureChoices.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class CaptureChoices
{
    public enum Kind
    {
        camera,
        microphone,
        cameraAndMicrophone,
        location,
        notifications,
    }

    public enum Choice
    {
        ask,
        allow,
        refuse,
        different,
    }

    public record struct Saved(string origin, Kind kind, Choice choice, bool alternativeSpelling)
    {
        public string origin { get; init; } = origin;
        public Kind kind { get; init; } = kind;
        public Choice choice { get; init; } = choice;
        public bool alternativeSpelling { get; init; } = alternativeSpelling;
        public string id
        {
            get
            {
                return $"{(origin)}|{(kind.suffix)}";
            }
        }
    }

    private static Dictionary<string, ulong> revisions = new Dictionary<string, ulong> {  };

    public static ulong revision(string @for)
    {
        return revisions(@for, @default: 0);
    }
}
