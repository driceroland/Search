// Generated from Sources/DevToolsFull/DeveloperStyleSpecificity.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperStyleSpecificity(long a = 0, long b = 0, long c = 0) : Comparable
{
    public string text
    {
        get
        {
            return $"({(a)},{(b)},{(c)})";
        }
    }

    public static List<(string selector, Self specificity)> components(string of)
    {
        return split(of).map((__swiftArg1_0) => (__swiftArg1_0, of(__swiftArg1_0)));
    }

    public static string tooltip(string @for)
    {
        var parts = components(of: @for);
        if (!((parts.count > 1)))
        {
            return ("Specificity: " + of)(@for).text;
        }
        return parts.map((__swiftArg2_0) => ((__swiftArg2_0.selector + " — Specificity: ") + __swiftArg2_0.specificity.text)).joined(separator: "\n");
    }

    private static readonly HashSet<string> legacyPseudoElements = new[] { "before", "after", "first-line", "first-letter" };

    private static readonly HashSet<string> matchesAny = new[] { "is", "not", "has", "matches", "-webkit-any", "-moz-any" };

    private struct Parser
    {
        public readonly List<Character> characters;

        public long index = 0;

        public Parser(List<Character> characters)
        {
            this.characters = characters;
        }

        private Character? current
        {
            get
            {
                return ((index < characters.count) ? characters[index] : null);
            }
        }

        private Character? peek(long offset)
        {
            return (((index + offset) < characters.count) ? characters[(index + offset)] : null);
        }

        private void close()
        {
            if ((current == ")"))
            {
                index += 1;
            }
        }

        private void skipComment()
        {
            index += 2;
            while ((current != null))
            {
                if ((current == "*") && (peek(1) == "/"))
                {
                    index += 2;
                    return;
                }
                index += 1;
            }
        }

        public static bool startsName(Character character, Character? next)
        {
            if ((character == "\\"))
            {
                return true;
            }
            if ((character == "-"))
            {
                return (next.map((__swiftArg9_0) => (isNameCharacter(__swiftArg9_0) || (__swiftArg9_0 == "\\"))) ?? false);
            }
            return ((character.isLetter || (character == "_")) || (!character.isASCII));
        }
    }
}
