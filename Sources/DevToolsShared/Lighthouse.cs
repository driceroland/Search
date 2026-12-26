using System.Text.Json;

namespace Search.Core;

public enum LiteAuditCategory { Performance, Accessibility, BestPractices, Seo }

public sealed record LiteAuditCheck(string Id, string Title, string Guidance, double? Score, string? Display);
public sealed record LiteAuditSection(LiteAuditCategory Category, double? Score, IReadOnlyList<LiteAuditCheck> Checks)
{
    public string Title => Category switch
    {
        LiteAuditCategory.BestPractices => "Best Practices",
        LiteAuditCategory.Seo => "SEO",
        _ => Category.ToString()
    };
}

public sealed record LiteAuditReport(IReadOnlyList<LiteAuditSection> Sections, bool ElementLimitReached);

public static class LiteLighthouse
{
    private sealed record Rule(string Id, string Title, string Guidance, double Weight = 1,
        double Fast = 0, double Median = 0, string Unit = "");

    private static readonly IReadOnlyDictionary<LiteAuditCategory, Rule[]> rules =
        new Dictionary<LiteAuditCategory, Rule[]>
        {
            [LiteAuditCategory.Performance] =
            [
                new("fcp", "First Contentful Paint", "Reduce render-blocking work before the first content appears.", 10, 1800, 3000, "ms"),
                new("lcp", "Largest Contentful Paint", "Prioritize loading and rendering the largest visible content.", 25, 2500, 4000, "ms"),
                new("cls", "Cumulative Layout Shift", "Reserve space for asynchronously loaded content.", 25, .1, .25, "ratio"),
                new("tbt", "Total Blocking Time", "Break up long main-thread tasks after first paint.", 30, 200, 600, "ms"),
                new("ttfb", "Time to First Byte", "Reduce the initial document response time.", 4, 200, 600, "ms"),
                new("dom", "DOM size", "Reduce unnecessary elements in the document.", 3, 818, 1400, "elements"),
                new("bytes", "Observed transfer size", "Reduce the sizes of resources the page loads.", 3, 2667 * 1024, 4000 * 1024, "bytes")
            ],
            [LiteAuditCategory.Accessibility] =
            [
                new("html-lang", "Document language", "Use a valid language tag on the root HTML element."),
                new("image-alt", "Image alternative text", "Give meaningful images alt text and decorative images an empty alt attribute."),
                new("input-label", "Form control labels", "Associate each editable control with an accessible label."),
                new("button-name", "Button names", "Give each button visible text or an accessible name."),
                new("link-name", "Link names", "Give links text or an accessible name that explains where they lead."),
                new("iframe-title", "Frame titles", "Give each frame a descriptive title."),
                new("heading-order", "Heading order", "Use headings in order without skipping levels."),
                new("zoomable", "Page zoom", "Allow pinch zoom in the viewport meta tag.")
            ],
            [LiteAuditCategory.BestPractices] =
            [
                new("https", "Secure origin", "Serve the page over HTTPS."),
                new("doctype", "Standards mode", "Use an HTML doctype to avoid quirks mode."),
                new("charset", "Character encoding", "Use UTF-8 for the document encoding."),
                new("mixed-content", "Insecure resources", "Load all subresources on HTTPS pages over a secure connection."),
                new("image-size", "Image dimensions", "Provide width and height attributes so images reserve space."),
                new("password-form", "Password form security", "Use a secure origin and secure form action for password forms.")
            ],
            [LiteAuditCategory.Seo] =
            [
                new("title", "Document title", "Give the page a descriptive title."),
                new("description", "Meta description", "Provide a non-empty meta description."),
                new("viewport", "Mobile viewport", "Set viewport width or initial scale for mobile layouts."),
                new("crawlable", "Robots meta directives", "Check whether the page intentionally uses noindex or none."),
                new("canonical", "Canonical link", "Use a single valid HTTP(S) canonical target."),
                new("hreflang", "Alternate languages", "Use valid language tags and HTTP(S) targets for alternate pages."),
                new("status", "Navigation response status", "Ensure the page responds with a successful status.")
            ]
        };

    public static LiteAuditReport? Read(JsonElement input, IReadOnlySet<LiteAuditCategory> selection, bool mobile)
    {
        if (input.ValueKind != JsonValueKind.Object || !input.TryGetProperty("checks", out var checks) ||
            checks.ValueKind != JsonValueKind.Object) return null;

        var sections = new List<LiteAuditSection>();
        foreach (var (category, categoryRules) in rules)
        {
            if (!selection.Contains(category)) continue;
            var results = new List<LiteAuditCheck>();
            double totalWeight = 0, weightedScore = 0;
            foreach (var rule in categoryRules)
            {
                var result = ReadCheck(rule, checks, mobile);
                results.Add(result);
                if (result.Score is not { } score) continue;
                totalWeight += rule.Weight;
                weightedScore += score * rule.Weight;
            }
            sections.Add(new(category, totalWeight > 0 ? weightedScore / totalWeight : null, results.AsReadOnly()));
        }
        return new(sections.AsReadOnly(), input.TryGetProperty("limited", out var limited) && limited.ValueKind == JsonValueKind.True);
    }

    private static LiteAuditCheck ReadCheck(Rule rule, JsonElement checks, bool mobile)
    {
        var result = new LiteAuditCheck(rule.Id, rule.Title, rule.Guidance, null, null);
        if (!checks.TryGetProperty(rule.Id, out var value)) return result;
        if (rule.Median == 0)
        {
            return value.ValueKind switch
            {
                JsonValueKind.True => result with { Score = 1 },
                JsonValueKind.False => result with { Score = 0 },
                _ => result
            };
        }
        if (value.ValueKind != JsonValueKind.Number || !value.TryGetDouble(out var number) ||
            !double.IsFinite(number) || number < 0 || number > 1e15) return result;

        var (fast, median) = (mobile, rule.Id) switch
        {
            (false, "fcp") => (934d, 1600d),
            (false, "lcp") => (1200d, 2400d),
            (false, "tbt") => (150d, 350d),
            _ => (rule.Fast, rule.Median)
        };
        var display = rule.Unit switch
        {
            "ratio" => $"{number:0.000}",
            "bytes" => $"{number / 1024:N0} KiB",
            _ => $"{number:N0} {rule.Unit}"
        };
        return result with { Score = Score(number, fast, median), Display = display };
    }

    // Lighthouse-style log-normal scoring: the median scores .5 and the fast value scores .9.
    private static double Score(double value, double fast, double median)
    {
        if (value == 0) return 1;
        var z = 1.2815515655 * Math.Log(value / median) / Math.Log(median / fast);
        var x = Math.Abs(z);
        var t = 1 / (1 + .2316419 * x);
        var tail = Math.Exp(-x * x / 2) / Math.Sqrt(2 * Math.PI) *
            t * (.319381530 + t * (-.356563782 + t * (1.781477937 + t * (-1.821255978 + t * 1.330274429))));
        return z < 0 ? 1 - tail : tail;
    }
}
