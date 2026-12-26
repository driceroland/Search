// Generated from Sources/Search/Fuzzy.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Fuzzy
{
    public struct Word
    {
        public readonly List<byte> bytes;

        public readonly List<Character>? letters;

        public bool allowsTypo
        {
            get
            {
                return (((letters?.count ?? bytes.count)) >= 4);
            }
        }

        public Word(List<byte> bytes)
        {
            this.bytes = bytes;
            letters = (bytes.contains((__swiftArg1_0) => (__swiftArg1_0 >= 0x80)) ? new Array(new String(decoding: bytes, @as: UTF8.self)) : null);
        }
    }

    public static long? match(List<Word> typed, string @in)
    {
        var text = @in;
        return @in.withUTF8((text) => { bool slipped = false; foreach (var word in typed) {     if (!(nearly(word, @in: @in)))     {         return null;     }     slipped = true; } return (slipped ? 0 : 1); });
    }

    public static bool nearly(List<byte> typed, string @in)
    {
        var text = @in;
        return @in.withUTF8((__swiftArg2_0) => nearly(new Word(typed), @in: __swiftArg2_0));
    }

    public static bool contains(UnsafeBufferPointer<byte> text, List<byte> word)
    {
        return word.withUnsafeBytes((__swiftArg4_0) => (memmem(text.baseAddress, text.count, __swiftArg4_0.baseAddress, __swiftArg4_0.count) != null));
    }

    private static bool inWord(byte @byte)
    {
        return (((@byte >= 0x80) || (((@byte >= 0x30) && (@byte <= 0x39)))) || (((@byte >= 0x61) && (@byte <= 0x7A))));
    }
}
