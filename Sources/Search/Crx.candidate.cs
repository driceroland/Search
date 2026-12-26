// Generated from Sources/Search/Crx.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Crx
{
    public static readonly string chromeVersion = "156.0.0.0";

    public static string unpackedID(Uri @for)
    {
        return letters(new Array(SHA256.hash(data: new Data(realPath(of: @for).utf8)).prefix(16)));
    }

    public static string realPath(Uri of)
    {
        return (realpath(of.path, null).map((real) => { try {     return new String(cString: real); } finally {     free(real); } }) ?? of.standardizedFileURL.path);
    }

    public static string updateBase = "https://clients2.google.com/service/update2/crx";

    private static uint le32(List<byte> b, long at)
    {
        return (((checked((uint)(b[at])) | (checked((uint)(b[(at + 1)])) << 8)) | (checked((uint)(b[(at + 2)])) << 16)) | (checked((uint)(b[(at + 3)])) << 24));
    }
}
