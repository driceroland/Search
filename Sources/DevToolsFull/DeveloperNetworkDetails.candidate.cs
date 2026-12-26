// Generated from Sources/DevToolsFull/DeveloperNetworkDetails.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperRequestDetails
{
    public string url;

    public string method;

    public List<Header> requestHeaders;

    public List<Header> responseHeaders;

    public string? postData;

    public long? status;

    public string? statusText;

    public string? mimeType;

    public string? source;

    public string? remoteAddress;

    public string? networkProtocol;

    public string? initiatorType;

    public string? initiatorURL;

    public long? initiatorLine;

    public List<StackFrame> frames;

    public string? body;

    public bool base64Encoded;

    public string? bodyError;

    public string? failure;

    public record struct StackFrame
    {
        public readonly string function;

        public readonly string url;

        public readonly long? line;

        public readonly long? column;

        public StackFrame(string function, string url, long? line, long? column)
        {
            this.function = function;
            this.url = url;
            this.line = line;
            this.column = column;
        }

        public bool isNative
        {
            get
            {
                return (url.isEmpty || (url == "[native code]"));
            }
        }

        public string location
        {
            get
            {
                var name = (new URL(@string: url).map((__swiftArg1_0) => (__swiftArg1_0.lastPathComponent.isEmpty ? ((__swiftArg1_0.host() ?? url)) : __swiftArg1_0.lastPathComponent)) ?? url);
                return (name + ((line.map((__swiftArg2_0) => $":{(__swiftArg2_0)}") ?? "")));
            }
        }

        public string text
        {
            get
            {
                return (url.isEmpty ? function : ($"{(function)} @ {(url)}" + ((line.map((__swiftArg3_0) => $":{(__swiftArg3_0)}") ?? ""))));
            }
        }

        public Self mapped(DeveloperSourceMaps maps)
        {
            if (!((!isNative)))
            {
                return this;
            }
            var link = maps.linked(url: url, line: line, column: column);
            if (!(((link.url != url) || (link.line != line))))
            {
                return this;
            }
            return new Self(function: function, url: link.url, line: link.line, column: null);
        }
    }

    public Data? bodyData
    {
        get
        {
            if (!((body is { } __swiftOptional4)))
            {
                return null;
            }
            return (base64Encoded ? new Data(base64Encoded: __swiftOptional4) : new Data(__swiftOptional4.utf8));
        }
    }

    public string? requestContentType
    {
        get
        {
            return header("content-type", @in: requestHeaders);
        }
    }

    public List<Header>? formData
    {
        get
        {
            if (!((postData is { } __swiftOptional10) && (requestContentType?.lowercased().contains("application/x-www-form-urlencoded") == true)))
            {
                return null;
            }
            var components = new URLComponents();
            components.percentEncodedQuery = __swiftOptional10.replacingOccurrences(of: "+", with: "%20");
            return components.queryItems?.map((__swiftArg11_0) => (__swiftArg11_0.name, (__swiftArg11_0.value ?? "")));
        }
    }

    public List<DeveloperRequestCookie> requestCookieList
    {
        get
        {
            return DeveloperRequestCookie.requestCookies(requestHeaders);
        }
    }

    public List<DeveloperRequestCookie> responseCookieList
    {
        get
        {
            return DeveloperRequestCookie.responseCookies(responseHeaders);
        }
    }

    public List<Header> requestCookies
    {
        get
        {
            return requestCookieList.map((__swiftArg12_0) => (__swiftArg12_0.name, __swiftArg12_0.value));
        }
    }

    public List<Header> responseCookies
    {
        get
        {
            return responseCookieList.map((__swiftArg13_0) => (__swiftArg13_0.name, __swiftArg13_0.value));
        }
    }

    public static string? prettyJSON(string? text)
    {
        return DeveloperJSONValue.parse(text)?.pretty();
    }
}

internal enum DeveloperRequestTab
{
    headers,
    payload,
    preview,
    response,
    messages,
    initiator,
    timing,
    cookies,
}

internal static class DeveloperRequestTabRawValues
{
    public static string RawValue(DeveloperRequestTab value) => value switch
    {
        DeveloperRequestTab.headers => "Headers",
        DeveloperRequestTab.payload => "Payload",
        DeveloperRequestTab.preview => "Preview",
        DeveloperRequestTab.response => "Response",
        DeveloperRequestTab.messages => "Messages",
        DeveloperRequestTab.initiator => "Initiator",
        DeveloperRequestTab.timing => "Timing",
        DeveloperRequestTab.cookies => "Cookies",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperRequestDetailsView(DeveloperToolsSession.Request request, Action close) : View
{
    public DeveloperToolsSession.Request request { get; init; } = request;
    public Action close { get; init; } = close;
    public DeveloperToolsSession session;

    public DeveloperRequestTab tab;

    private DeveloperRequestDetails? details;

    private bool loading = true;

    private HashSet<string> expanded = new[] { "General", "Response Headers", "Request Headers", "Query String Parameters", "Form Data", "Request Payload", "Request call stack", "Request initiator chain", "Server Timing" };

    private SectionLink sourceLink(string title)
    {
        return new SectionLink(key: title, off: "view source", on: "view parsed");
    }

    private record struct SectionLink(string key, string off, string on)
    {
        public string key { get; init; } = key;
        public string off { get; init; } = off;
        public string on { get; init; } = on;
    }

    private static string duration(double milliseconds)
    {
        return DeveloperFormat.milliseconds(milliseconds, fine: true);
    }
}

private record struct DeveloperHTMLPreview(string html, Uri? @base) : NSViewRepresentable
{
    public string html { get; init; } = html;
    public Uri? @base { get; init; } = @base;
    public WKWebViewPreview makeNSView(Context context)
    {
        return new WKWebViewPreview();
    }

    public void updateNSView(WKWebViewPreview view, Context context)
    {
        view.show(html, @base: @base);
    }
}

internal sealed class WKWebViewPreview : NSView, WKNavigationDelegate
{
    private readonly WKWebView web;

    private string? shown;

    private static readonly string policy = "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; media-src data:\">";

    public void show(string html, Uri? @base)
    {
        if (!((shown != html)))
        {
            return;
        }
        shown = html;
        web.loadHTMLString((Self.policy + html), baseURL: null);
    }
}
