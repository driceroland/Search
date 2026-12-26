// Generated from Sources/DevToolsFull/DeveloperNetworkFormats.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperRequestCopy
{
    public static string escapePowerShell(string text)
    {
        string result = "\"";
        foreach (var unit in text.utf16)
        {
            var character = new Character((new Unicode.Scalar(unit) ?? " "));
            if (((unit < 0x20) || (unit > 0x7E)))
            {
                result += $"$([char]{(unit)})";
            }
            else
            {
                if ("`$\"".contains(character))
                {
                    result += "`";
                }
                result.append(character);
            }
        }
        return (result + "\"");
    }

    private static readonly HashSet<string> internalHeaders = new[] { "method", "path", "scheme", "version" };

    private static readonly List<string> forbidden = new List<string> { "accept-charset", "accept-encoding", "access-control-request-headers", "access-control-request-method", "connection", "content-length", "cookie", "cookie2", "date", "dnt", "expect", "host", "keep-alive", "origin", "referer", "set-cookie", "te", "trailer", "transfer-encoding", "upgrade", "via" };

    public static string responseHeaders(DeveloperRequestDetails request)
    {
        var status = ($"HTTP/1.1 {((request.status ?? 0))}" + ((request.statusText.map((__swiftArg9_0) => (__swiftArg9_0.isEmpty ? "" : (" " + __swiftArg9_0))) ?? "")));
        return (((new[] { status } + request.responseHeaders.map)((__swiftArg10_0) => ((__swiftArg10_0.name + ": ") + __swiftArg10_0.value))).joined(separator: "\r\n") + "\r\n");
    }
}

internal static class DeveloperHAR
{
    public record struct Imported(DeveloperToolsSession.Request request, DeveloperRequestDetails details, DeveloperNetworkTools.Extra extra, List<DeveloperNetworkTools.Frame> frames)
    {
        public DeveloperToolsSession.Request request { get; init; } = request;
        public DeveloperRequestDetails details { get; init; } = details;
        public DeveloperNetworkTools.Extra extra { get; init; } = extra;
    }

    private static string type(string forMIME)
    {
        var mime = forMIME.lowercased();
        if (forMIME.contains("html"))
        {
            return "Document";
        }
        if (forMIME.contains("css"))
        {
            return "StyleSheet";
        }
        if ((forMIME.contains("javascript") || forMIME.contains("ecmascript")))
        {
            return "Script";
        }
        if (forMIME.hasPrefix("image/"))
        {
            return "Image";
        }
        if ((forMIME.hasPrefix("font/") || forMIME.contains("woff")))
        {
            return "Font";
        }
        if ((forMIME.hasPrefix("audio/") || forMIME.hasPrefix("video/")))
        {
            return "Media";
        }
        if ((forMIME.contains("json") || forMIME.contains("xml")))
        {
            return "Fetch";
        }
        return "Other";
    }
}
