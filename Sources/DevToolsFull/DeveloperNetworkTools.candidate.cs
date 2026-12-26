// Generated from Sources/DevToolsFull/DeveloperNetworkTools.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperNetworkTools : ObservableObject
{
    public record struct Extra(string? networkProtocol, string? priority, string? remoteAddress, string? connection, long? resourceSize, string? source, List<string> requestHeaders, Dictionary<string, string> requestHeaderValues, List<string> responseHeaders, Dictionary<string, string> responseHeaderValues, long? initiatorLine, List<DeveloperRequestDetails.StackFrame> initiatorStack, List<string> cookies, List<string> setCookies, List<string> setCookieDomains, List<Cookie> requestCookies, bool requestCookiesResolved, List<Cookie> responseCookies, bool blocked, double? throttled, bool overridden, bool contentFileOverridden, long frames, Dictionary<string, double> timing)
    {
        public bool servedWithOverrides
        {
            get
            {
                return (overridden || (source == "inspector-override"));
            }
        }

        public bool overriddenContent
        {
            get
            {
                return (contentFileOverridden || (((source == "inspector-override") && (!overridden))));
            }
        }

        public bool overriddenHeaders
        {
            get
            {
                return overridden;
            }
        }
    }

    public record struct Cookie
    {
        public string name;

        public string value;

        public string domain = "";

        public string path = "";

        public Cookie(string name, string value, string domain = "", string path = "")
        {
            this.name = name;
            this.value = value;
            this.domain = domain;
            this.path = path;
        }
    }

    public record struct BlockPattern
    {
        public string pattern;

        public bool enabled = true;

        public string? throttling;

        public BlockPattern(string pattern, bool enabled = true, string? throttling = null)
        {
            this.pattern = pattern;
            this.enabled = enabled;
            this.throttling = throttling;
        }
    }

    public record struct ThrottlingProfile(string name, double download, double upload, double latency);

    public record struct Frame(long id, Kind kind, long? opcode, string data, long length, double? time, string? eventID = null, string? eventType = null)
    {
        public long id { get; init; } = id;
        public Kind kind { get; init; } = kind;
        public long? opcode { get; init; } = opcode;
        public string data { get; init; } = data;
        public long length { get; init; } = length;
        public double? time { get; init; } = time;
        public enum Kind
        {
            sent,
            received,
            error,
        }

        public static class KindRawValues
        {
            public static string RawValue(Kind value) => value switch
            {
                Kind.sent => "sent",
                Kind.received => "received",
                Kind.error => "error",
                _ => throw new ArgumentOutOfRangeException(nameof(value)),
            };
        }

        public bool binary
        {
            get
            {
                return (opcode == 2);
            }
        }

        public bool control
        {
            get
            {
                return (((opcode ?? 1)) >= 8);
            }
        }
    }

    public record struct SearchHit(string request, string place, long line, string text)
    {
        public string request { get; init; } = request;
        public string place { get; init; } = place;
        public long line { get; init; } = line;
        public string text { get; init; } = text;
    }

    public Dictionary<string, Extra> extras = new Dictionary<string, Extra> {  };

    public long extrasRevision = 0;

    public double? domContentLoaded;

    public double? load;

    public bool blockingActive = false;

    public List<BlockPattern> blockPatterns = (DeveloperNetworkTools.saved(patternsKey) ?? new List<BlockPattern> {  });

    public List<ThrottlingProfile> profiles = (DeveloperNetworkTools.saved(profilesKey) ?? new List<ThrottlingProfile> {  });

    public HashSet<ContentEncoding>? acceptedEncodings;

    public enum ContentEncoding
    {
        deflate,
        gzip,
        br,
        zstd,
    }

    public static class ContentEncodingRawValues
    {
        public static string RawValue(ContentEncoding value) => value switch
        {
            ContentEncoding.deflate => "deflate",
            ContentEncoding.gzip => "gzip",
            ContentEncoding.br => "br",
            ContentEncoding.zstd => "zstd",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public enum ImageFormat
    {
        avif,
        jpegXL,
        webP,
    }

    public static class ImageFormatRawValues
    {
        public static string RawValue(ImageFormat value) => value switch
        {
            ImageFormat.avif => "image/avif",
            ImageFormat.jpegXL => "image/jxl",
            ImageFormat.webP => "image/webp",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public ThrottlingProfile.ID? activeProfile;

    public bool bandwidthThrottling = false;

    public string? message;

    public List<DeveloperToolsSession.ResourceFrame> frames = new List<DeveloperToolsSession.ResourceFrame> {  };

    public Dictionary<string, DeveloperRequestDetails> imported = new Dictionary<string, DeveloperRequestDetails> {  };

    private Dictionary<string, List<Frame>> importedFrames = new Dictionary<string, List<Frame>> {  };

    public readonly DeveloperNetworkFilmstrip filmstrip;

    private static readonly string blockingKey = "developerTools.network.blockingEnabled";

    private static readonly string patternsKey = "developerTools.network.blockedPatterns";

    private static readonly string profilesKey = "developerTools.network.throttlingProfiles";

    private long version = 0;

    private bool installed = false;

    private bool bandwidthApplied = false;

    private Task<void, Never>? pendingInterception;

    public DeveloperNetworkTools(DeveloperToolsSession session)
    {
        this.session = session;
        filmstrip = new DeveloperNetworkFilmstrip();
    }

    public async Task waitForInterceptionSettings()
    {
        await pendingInterception?.value;
    }

    public BlockPattern? pattern(string text)
    {
        return blockPatterns.first((__swiftArg6_0) => (__swiftArg6_0.pattern == text));
    }

    public static string escapeForURLPattern(string text)
    {
        string result = "";
        foreach (var character in text)
        {
            if ("?+*(){}\\:".contains(character))
            {
                result.append("\\");
            }
            result.append(character);
        }
        return result;
    }

    public string? activeProfileName
    {
        get
        {
            return activeProfile.flatMap((id) => profiles.first((__swiftArg9_0) => (__swiftArg9_0.id == id))?.name);
        }
    }

    public long droppedMessages(string @for)
    {
        return 0;
    }

    public List<string> requestHeaderNames
    {
        get
        {
            return new Set(extras.values.flatMap((__swiftArg19_0) => __swiftArg19_0.requestHeaderValues.keys)).sorted();
        }
    }

    public void copyResponse(DeveloperToolsSession.Request request)
    {
        copy(request)((__swiftArg24_0) => (__swiftArg24_0.bodyText ?? (__swiftArg24_0.body ?? "")));
    }
}
