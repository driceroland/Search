// Generated from Sources/DevToolsFull/DeveloperCSSOverview.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperCSSColor
{
    public double red;

    public double green;

    public double blue;

    public double alpha;

    public DeveloperCSSColor(double red, double green, double blue, double alpha = 1)
    {
        this.red = Self.clamp(red, 255);
        this.green = Self.clamp(green, 255);
        this.blue = Self.clamp(blue, 255);
        this.alpha = Self.clamp(alpha, 1);
    }

    private static double clamp(double value, double upper)
    {
        return (value.isFinite ? Math.Min(upper, Math.Max(0, value)) : 0);
    }

    public bool isTransparent
    {
        get
        {
            return (alpha <= 0);
        }
    }

    public bool isOpaque
    {
        get
        {
            return (alpha >= 1);
        }
    }

    public string hex
    {
        get
        {
            string @byte(double value)
            {
                var number = checked((long)(value.rounded()));
                return ((((number < 16) ? "0" : "")) + String)(number, radix: 16);
            }
            var rgb = ((("#" + @byte)(red) + @byte)(green) + @byte)(blue);
            return (isOpaque ? rgb : (rgb + @byte)((alpha * 255)));
        }
    }

    public DeveloperCSSColor over(DeveloperCSSColor background)
    {
        var alpha = (this.alpha + (background.alpha * ((1 - this.alpha))));
        if (!((alpha > 0)))
        {
            return new DeveloperCSSColor(red: 0, green: 0, blue: 0, alpha: 0);
        }
        double channel(double top, double bottom)
        {
            return ((((top * this.alpha) + ((bottom * background.alpha) * ((1 - this.alpha))))) / alpha);
        }
        return new DeveloperCSSColor(red: channel(red, background.red), green: channel(green, background.green), blue: channel(blue, background.blue), alpha: alpha);
    }

    public double luminance
    {
        get
        {
            double linear(double channel)
            {
                var value = (channel / 255);
                return ((value <= 0.03928) ? (value / 12.92) : Math.Pow((((value + 0.055)) / 1.055), 2.4));
            }
            return (((0.2126 * linear)(red) + (0.7152 * linear))(green) + (0.0722 * linear))(blue);
        }
    }

    private static double? component(string text, double scale)
    {
        if ((text == "none"))
        {
            return 0;
        }
        if (text.hasSuffix("%"))
        {
            return checked((double)(text.dropLast())).map((__swiftArg1_0) => ((__swiftArg1_0 / 100) * scale));
        }
        return checked((double)(text));
    }
}

internal record struct DeveloperStyleContrast(DeveloperCSSColor background, bool largeText)
{
    public DeveloperCSSColor background { get; init; } = background;
    public bool largeText { get; init; } = largeText;
    public record struct Result(double ratio, bool aa, bool aaa)
    {
        public double ratio { get; init; } = ratio;
        public bool aa { get; init; } = aa;
        public bool aaa { get; init; } = aaa;
    }

    public Result measure(DeveloperCSSColor foreground)
    {
        var ratio = DeveloperCSSColor.contrast(foreground, background);
        return new Result(ratio: ratio, aa: (ratio >= DeveloperCSSOverview.threshold(large: largeText)), aaa: (ratio >= ((largeText ? 4.5 : 7))));
    }
}

internal static class DeveloperCSSOverview
{
    public record struct Element
    {
        public long index;

        public long? parent;

        public string label;

        public bool hasText;

        public bool rendered;

        public bool backgroundImage;

        public bool svgShape;

        public Dictionary<string, string> values;

        public Element(long index, long? parent = null, string label, bool hasText = false, bool rendered = true, bool backgroundImage = false, bool svgShape = false, Dictionary<string, string> values = new Dictionary<string, string> {  })
        {
            this.index = index;
            this.parent = parent;
            this.label = label;
            this.hasText = hasText;
            this.rendered = rendered;
            this.backgroundImage = backgroundImage;
            this.svgShape = svgShape;
            this.values = values;
        }
    }

    public record struct SelectorCounts(long type = 0, long id = 0, long classes = 0, long universal = 0, long attribute = 0, long nonSimple = 0);

    public record struct Summary(long elements = 0, bool truncated = false, long externalSheets = 0, long inlineSheets = 0, long unreadableSheets = 0, long styleRules = 0, long mediaQueries = 0);

    public record struct MediaQuery(string text, long count)
    {
        public string id
        {
            get
            {
                return text;
            }
        }
    }

    public record struct ColorUse(string key, DeveloperCSSColor? color, List<long> elements)
    {
        public string id
        {
            get
            {
                return key;
            }
        }

        public long count
        {
            get
            {
                return elements.count;
            }
        }
    }

    public record struct Colors(List<ColorUse> background, List<ColorUse> text, List<ColorUse> fill, List<ColorUse> border)
    {
    }

    private struct Tally
    {
        public Tally() { }

        private List<string> order = new List<string> {  };

        private Dictionary<string, ColorUse> byKey = new Dictionary<string, ColorUse> {  };
    }

    public record struct FontUse(string size, string weight, string lineHeight, List<long> elements)
    {
        public string id
        {
            get
            {
                return ((((size + "|") + weight) + "|") + lineHeight);
            }
        }

        public long count
        {
            get
            {
                return elements.count;
            }
        }
    }

    public record struct FontFamily(string family, List<FontUse> uses)
    {
        public string id
        {
            get
            {
                return family;
            }
        }

        public long count
        {
            get
            {
                return uses.reduce(0, (__swiftArg4_0, __swiftArg4_1) => (__swiftArg4_0 + __swiftArg4_1.count));
            }
        }
    }

    public record struct Unused(string property, string value, string reason);

    private static readonly List<(string field, string name)> contextFields = new List<(string field, string name)> { ("display", "display"), ("position", "position") };

    private static readonly List<(string field, string name)> @checked = new List<(string field, string name)> { ("top", "top"), ("right", "right"), ("bottom", "bottom"), ("left", "left"), ("width", "width"), ("height", "height"), ("verticalAlign", "vertical-align"), ("marginTop", "margin-top"), ("marginRight", "margin-right"), ("marginBottom", "margin-bottom"), ("marginLeft", "margin-left") };

    public record struct UnusedGroup(string reason, string property, List<long> elements, List<string> values)
    {
        public string id
        {
            get
            {
                return reason;
            }
        }

        public long count
        {
            get
            {
                return elements.count;
            }
        }
    }

    public static double threshold(bool large)
    {
        return (large ? 3 : 4.5);
    }

    public record struct ContrastIssue(DeveloperCSSColor text, DeveloperCSSColor background, double ratio, double threshold, List<long> elements)
    {
        public string id
        {
            get
            {
                return ((((text.hex + "/") + background.hex) + "/") + String)(threshold);
            }
        }

        public long count
        {
            get
            {
                return elements.count;
            }
        }
    }

    public record struct Report(List<Element> elements, List<FontFamily> fonts, List<UnusedGroup> unused, List<MediaQuery> media, List<ContrastIssue> contrast)
    {
        public string label(long index)
        {
            return (((index >= 0) && (index < elements.count)) ? elements[index].label : "element");
        }
    }
}
