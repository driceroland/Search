// Generated from Sources/DevToolsFull/DeveloperIssues.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperIssueCategory
{
    cookie,
    mixedContent,
    contentSecurityPolicy,
    cors,
    crossOriginEmbedderPolicy,
    generic,
    lowTextContrast,
    quirksMode,
    other,
}

internal static class DeveloperIssueCategoryRawValues
{
    public static string RawValue(DeveloperIssueCategory value) => value switch
    {
        DeveloperIssueCategory.cookie => "Cookie",
        DeveloperIssueCategory.mixedContent => "Mixed Content",
        DeveloperIssueCategory.contentSecurityPolicy => "Content Security Policy",
        DeveloperIssueCategory.cors => "Cross Origin Resource Sharing",
        DeveloperIssueCategory.crossOriginEmbedderPolicy => "Cross Origin Embedder Policy",
        DeveloperIssueCategory.generic => "Generic",
        DeveloperIssueCategory.lowTextContrast => "Low Text Contrast",
        DeveloperIssueCategory.quirksMode => "Quirks Mode",
        DeveloperIssueCategory.other => "Other",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperIssueLink(string title, string url)
{
    public string title { get; init; } = title;
    public string url { get; init; } = url;
}

internal enum DeveloperIssueCode
{
    cspURL,
    cspInline,
    cspEval,
    cspTrustedTypes,
    mixedContent,
    corsAllowOrigin,
    corsPreflight,
    corsHeaderNotAllowed,
    corsMethodNotAllowed,
    corsCredentials,
    corsScheme,
    corsRedirect,
    cookieSameSiteNoneInsecure,
    cookieTooLarge,
    cookieAttributeTooLarge,
    cookieInvalidDomain,
    cookieThirdPartyBlocked,
    formEmptyIdAndName,
    formDuplicateId,
    formInputWithNoLabel,
    formLabelForNonExistingId,
    formLabelForName,
    formLabelHasNoField,
    formAriaLabelledByNonExistingId,
    formAutocompleteEmpty,
    formAutocompleteMissing,
    ariaInvalidRole,
    ariaUnknownAttribute,
    ariaInvalidValue,
    ariaMissingReference,
    ariaHiddenFocusable,
    coepCorpMissing,
    coopCoepInvalid,
    crossOriginIsolationIncomplete,
    sharedArrayBuffer,
    deprecation,
    quirksMode,
    lowTextContrast,
}

internal static class DeveloperIssueCodeRawValues
{
    public static string RawValue(DeveloperIssueCode value) => value switch
    {
        DeveloperIssueCode.cspURL => "cspURL",
        DeveloperIssueCode.cspInline => "cspInline",
        DeveloperIssueCode.cspEval => "cspEval",
        DeveloperIssueCode.cspTrustedTypes => "cspTrustedTypes",
        DeveloperIssueCode.mixedContent => "mixedContent",
        DeveloperIssueCode.corsAllowOrigin => "corsAllowOrigin",
        DeveloperIssueCode.corsPreflight => "corsPreflight",
        DeveloperIssueCode.corsHeaderNotAllowed => "corsHeaderNotAllowed",
        DeveloperIssueCode.corsMethodNotAllowed => "corsMethodNotAllowed",
        DeveloperIssueCode.corsCredentials => "corsCredentials",
        DeveloperIssueCode.corsScheme => "corsScheme",
        DeveloperIssueCode.corsRedirect => "corsRedirect",
        DeveloperIssueCode.cookieSameSiteNoneInsecure => "cookieSameSiteNoneInsecure",
        DeveloperIssueCode.cookieTooLarge => "cookieTooLarge",
        DeveloperIssueCode.cookieAttributeTooLarge => "cookieAttributeTooLarge",
        DeveloperIssueCode.cookieInvalidDomain => "cookieInvalidDomain",
        DeveloperIssueCode.cookieThirdPartyBlocked => "cookieThirdPartyBlocked",
        DeveloperIssueCode.formEmptyIdAndName => "formEmptyIdAndName",
        DeveloperIssueCode.formDuplicateId => "formDuplicateId",
        DeveloperIssueCode.formInputWithNoLabel => "formInputWithNoLabel",
        DeveloperIssueCode.formLabelForNonExistingId => "formLabelForNonExistingId",
        DeveloperIssueCode.formLabelForName => "formLabelForName",
        DeveloperIssueCode.formLabelHasNoField => "formLabelHasNoField",
        DeveloperIssueCode.formAriaLabelledByNonExistingId => "formAriaLabelledByNonExistingId",
        DeveloperIssueCode.formAutocompleteEmpty => "formAutocompleteEmpty",
        DeveloperIssueCode.formAutocompleteMissing => "formAutocompleteMissing",
        DeveloperIssueCode.ariaInvalidRole => "ariaInvalidRole",
        DeveloperIssueCode.ariaUnknownAttribute => "ariaUnknownAttribute",
        DeveloperIssueCode.ariaInvalidValue => "ariaInvalidValue",
        DeveloperIssueCode.ariaMissingReference => "ariaMissingReference",
        DeveloperIssueCode.ariaHiddenFocusable => "ariaHiddenFocusable",
        DeveloperIssueCode.coepCorpMissing => "coepCorpMissing",
        DeveloperIssueCode.coopCoepInvalid => "coopCoepInvalid",
        DeveloperIssueCode.crossOriginIsolationIncomplete => "crossOriginIsolationIncomplete",
        DeveloperIssueCode.sharedArrayBuffer => "sharedArrayBuffer",
        DeveloperIssueCode.deprecation => "deprecation",
        DeveloperIssueCode.quirksMode => "quirksMode",
        DeveloperIssueCode.lowTextContrast => "lowTextContrast",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperIssueElement(string scan, long index);

internal record struct DeveloperAffectedResource(Kind kind, string label, string? detail = null, string? url = null, long? line = null, long? column = null, string? requestID = null, DeveloperIssueElement? element = null)
{
    public enum Kind
    {
        directive,
        cookie,
        request,
        element,
        source,
    }

    public static class KindRawValues
    {
        public static string RawValue(Kind value) => value switch
        {
            Kind.directive => "directive",
            Kind.cookie => "cookie",
            Kind.request => "request",
            Kind.element => "element",
            Kind.source => "source",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public string? location
    {
        get
        {
            if (!((url is { } __swiftOptional1) && (!__swiftOptional1.isEmpty) && (line != null)))
            {
                return null;
            }
            return ConsoleFormat.location(__swiftOptional1, line: line);
        }
    }
}

internal struct DeveloperIssue
{
    public DeveloperIssueCode code;

    public DeveloperIssueKind kind;

    public string key;

    public string? subtitle;

    public List<DeveloperAffectedResource> resources;

    public bool thirdParty = false;

    public string id
    {
        get
        {
            return key;
        }
    }

    public string groupID
    {
        get
        {
            return ((((code.rawValue + "|") + kind.rawValue) + "|") + ((subtitle ?? "")));
        }
    }

    public DeveloperIssue(DeveloperIssueCode code, DeveloperIssueKind? kind = null, string key, string? subtitle = null, List<DeveloperAffectedResource> resources, bool thirdParty = false)
    {
        this.code = code;
        this.kind = (kind ?? code.kind);
        this.key = key;
        this.subtitle = subtitle;
        this.resources = resources;
        this.thirdParty = thirdParty;
    }
}

internal record struct DeveloperIssueGroup(string id, DeveloperIssueCode code, DeveloperIssueKind kind, string? subtitle, long count, List<DeveloperAffectedResource> resources)
{
    public DeveloperIssueCategory category
    {
        get
        {
            return code.category;
        }
    }

    public string title
    {
        get
        {
            return code.title;
        }
    }

    public List<DeveloperAffectedResource> resources(DeveloperAffectedResource.Kind kind)
    {
        return resources.filter((__swiftArg2_0) => (__swiftArg2_0.kind == kind));
    }
}

internal record struct DeveloperIssueSection(string id, string title, DeveloperIssueKind? kind, List<DeveloperIssueGroup> groups, List<DeveloperIssueSection> children)
{
    public long count
    {
        get
        {
            return (groups.reduce(0, (__swiftArg3_0, __swiftArg3_1) => (__swiftArg3_0 + __swiftArg3_1.count)) + children.reduce)(0, (__swiftArg4_0, __swiftArg4_1) => (__swiftArg4_0 + __swiftArg4_1.count));
        }
    }
}

internal record struct DeveloperIssueMessage(string level, string text, string? source = null, string? url = null, long? line = null, long? column = null);

internal record struct DeveloperFormSnapshot(List<Field> fields, List<Label> labels, bool quirks, List<DeveloperAriaElement> aria, bool? crossOriginIsolated)
{
    public record struct Field(long index, string tag, string type = "", string id = "", string name = "", string? autocomplete = null, long labels = 0, string ariaLabel = "", string ariaLabelledBy = "", string title = "", long form = (-1), string label = "");

    public record struct Label(long index, string? forID = null, bool hasField = false, string label = "label");
}

internal record struct DeveloperIssueOptions(bool includeThirdPartyCookies = false, bool groupByCategory = false, bool groupByKind = true);

internal static class DeveloperIssueRules
{
    private static bool isLoopback(string host)
    {
        return (((((host == "localhost") || host.hasSuffix(".localhost")) || (host == "127.0.0.1")) || (host == "::1")) || (host == "[::1]"));
    }

    public static string? corsURL(string text)
    {
        return first("(?:cannot|Cannot) load (?:image |font |script |stylesheet )?(\\S+) due to access control checks", @in: text).map(trimmedURL);
    }

    public static bool domainMatches(string host, string domain)
    {
        var domain = domain.lowercased();
        while (domain.hasPrefix("."))
        {
            domain.removeFirst();
        }
        var host = host.lowercased();
        if (!((!domain.isEmpty)))
        {
            return false;
        }
        if ((host == domain))
        {
            return true;
        }
        if (isIPAddress(host))
        {
            return false;
        }
        return (host.hasSuffix(("." + domain)) && domain.contains("."));
    }

    private static bool isIPAddress(string host)
    {
        return (host.contains(":") || host.split(separator: ".").allSatisfy)((__swiftArg9_0) => (checked((long)(__swiftArg9_0)) != null));
    }

    private static readonly HashSet<string> twoLabelSuffixes = new[] { "co.uk", "org.uk", "ac.uk", "gov.uk", "com.au", "net.au", "org.au", "co.nz", "co.jp", "ne.jp", "or.jp", "com.br", "com.cn", "com.mx", "co.in", "co.kr", "com.tr", "co.za", "com.sg", "com.hk", "com.tw", "github.io", "gitlab.io", "herokuapp.com", "vercel.app", "netlify.app", "pages.dev", "web.app", "firebaseapp.com", "appspot.com", "blogspot.com", "cloudfront.net", "azurewebsites.net" };

    public static string site(string of)
    {
        var host = of.lowercased();
        if (isIPAddress(of))
        {
            return of;
        }
        var labels = of.split(separator: ".").map(String.init);
        if (!((labels.count > 2)))
        {
            return of;
        }
        var lastTwo = labels.suffix(2).joined(separator: ".");
        return (twoLabelSuffixes.contains(lastTwo) ? labels.suffix(3).joined(separator: ".") : lastTwo);
    }

    private static readonly HashSet<string> unlabelled = new[] { "hidden", "submit", "button", "reset", "image" };

    private static readonly HashSet<string> noAutocomplete = new[] { "checkbox", "radio", "file", "range", "color", "submit", "button", "reset", "image", "hidden" };

    public static readonly HashSet<string> autocompleteTokens = new[] { "name", "honorific-prefix", "given-name", "additional-name", "family-name", "honorific-suffix", "nickname", "email", "username", "new-password", "current-password", "one-time-code", "organization-title", "organization", "street-address", "address-line1", "address-line2", "address-line3", "address-level1", "address-level2", "country", "country-name", "postal-code", "cc-name", "cc-given-name", "cc-family-name", "cc-number", "cc-exp", "cc-exp-month", "cc-exp-year", "cc-csc", "cc-type", "bday", "sex", "tel", "tel-national", "url", "photo" };

    public static Dictionary<DeveloperIssueKind, long> counts(List<DeveloperIssueGroup> groups)
    {
        Dictionary<DeveloperIssueKind, long> counts = new Dictionary<DeveloperIssueKind, long> {  };
        foreach (var group in groups)
        {
            counts(group.kind, @default: 0) += group.count;
        }
        return counts;
    }

    private static Dictionary<string, NSRegularExpression> expressions = new Dictionary<string, NSRegularExpression> {  };

    public static string? first(string pattern, string @in)
    {
        return groups(pattern, @in: @in)?.first;
    }
}

internal record struct DeveloperIssueMark(string? attribute, string title, string group, DeveloperIssueKind kind);
