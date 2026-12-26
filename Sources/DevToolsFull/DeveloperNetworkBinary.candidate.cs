// Generated from Sources/DevToolsFull/DeveloperNetworkBinary.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperBinaryMode
{
    base64,
    hex,
    utf8,
}

internal static class DeveloperBinaryModeRawValues
{
    public static string RawValue(DeveloperBinaryMode value) => value switch
    {
        DeveloperBinaryMode.base64 => "Base64",
        DeveloperBinaryMode.hex => "Hex viewer",
        DeveloperBinaryMode.utf8 => "UTF-8",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal static class DeveloperBinaryFormat
{
    public static readonly long bytesPerRow = 16;

    public static readonly long renderLimit = 1_048_576;

    public static string base64(Data data, long limit = Int.max)
    {
        return data.prefix(Math.Max(0, limit)).base64EncodedString();
    }

    public static string utf8(Data data, long limit = Int.max)
    {
        return new String(decoding: data.prefix(Math.Max(0, limit)), @as: UTF8.self);
    }
}

internal record struct DeveloperBinaryResponseView(Data data) : View
{
    public Data data { get; init; } = data;
    private DeveloperBinaryMode mode = DeveloperBinaryMode.base64;

    private string text = "";

    private static string size(long bytes)
    {
        return DeveloperFormat.bytes(bytes);
    }
}

internal record struct DeveloperPlainTextView(string text) : NSViewRepresentable
{
    public string text { get; init; } = text;
}
