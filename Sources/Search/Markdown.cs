using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace Search.Core;

/// <summary>Search's Markdown reader for a site's Markdown twin and for local notes.</summary>
public static class Markdown
{
    public sealed record Document(string? Title, string Html);

    public static Document Page(string text, Uri? baseAddress) =>
        new Parser(baseAddress, local: false, default).Parse(text);

    // Both file previews and Markdown responses keep headings, indentation and literal source HTML.
    // Reader twins use Page instead, so that MDX components can supply titles and callouts.
    internal static Document Preview(string text, Uri address, CancellationToken cancellation,
        Func<string, string?>? image, Func<Uri, Uri>? fileLink) =>
        new Parser(address, local: true, cancellation, image, fileLink).Parse(text);

    internal static string Escape(string value) => value.Replace("&", "&amp;").Replace("<", "&lt;")
        .Replace(">", "&gt;").Replace("\"", "&quot;").Replace("'", "&#39;");

    private static string Unescape(string value) => value.Replace("&lt;", "<").Replace("&gt;", ">")
        .Replace("&quot;", "\"").Replace("&#39;", "'").Replace("&amp;", "&");

    private const int MaxInlineBytes = 16 * 1024;
    private const int MaxDepth = 32;
    private const int MaxCells = 100_000;
    private const int MaxHtml = LocalText.Limit * 2;

    private static void CheckLength(int count)
    {
        if (count > MaxHtml) throw new InvalidDataException("This Markdown preview is too large to display.");
    }

    private static string? Address(string raw, Uri? baseAddress, bool local)
    {
        raw = raw.Trim();
        if (raw.Length == 0 || raw.Length > MaxInlineBytes || raw.Any(char.IsControl)) return null;
        if (raw[0] == '#') return raw;
        if (!Uri.TryCreate(baseAddress, raw, out var url)) return null;
        if (url.Scheme == "mailto") return url.AbsoluteUri;
        if (!MarkdownDocument.IsLink(url) || url.IsFile && (!local || baseAddress?.IsFile != true)) return null;
        // Uri supplies a root slash when a bare host was written without one.
        var absolute = url.AbsoluteUri;
        return url.PathAndQuery == "/" && url.Fragment.Length == 0 && !raw.EndsWith('/') &&
            raw.Contains("://", StringComparison.Ordinal) ? absolute.TrimEnd('/') : absolute;
    }

    private static Regex Pattern(string pattern, RegexOptions options = RegexOptions.NonBacktracking) =>
        new(pattern, options | RegexOptions.CultureInvariant, TimeSpan.FromMilliseconds(250));

    private static readonly Regex StripTags = Pattern("<[^>]+>");
    private static readonly Regex ClosingHashes = Pattern(@"(^|\s)#+$");
    private static readonly Regex Autolink = Pattern(@"^<[A-Za-z][A-Za-z0-9+.-]{1,31}:[^\s<>]*>");
    private static readonly Regex Email = Pattern(@"^<[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+>");
    private static readonly Regex BareAddress = Pattern(@"^(https?://|www\.)[^\s<>]+");
    private static readonly Regex Entity = Pattern(@"^&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[A-Za-z][A-Za-z0-9]{1,10});");
    private static readonly Regex Tag = Pattern("""</?[A-Za-z][A-Za-z0-9-]*(\s+[^\s=>/"']+(\s*=\s*("[^"]*"|'[^']*'|\{[^}]*\}|[^\s"'=<>`]+))?)*\s*/?>""");
    private static readonly Regex TagAtStart = Pattern("^" + Tag);
    private static readonly Regex Attribute = Pattern("""([^\s=>/"']+)\s*=\s*("([^"]*)"|'([^']*)'|([^\s"'=<>`{}]+))""");
    private static readonly Regex Placeholder = Pattern("\uE000([0-9]+)\uE001");
    private static readonly (Regex Expression, string Replacement)[] Emphases =
    [
        (Pattern(@"\*\*(?=\S)(.+?)(?<=\S)\*\*", RegexOptions.Singleline), "<strong>$1</strong>"),
        (Pattern(@"(?<![\p{L}\p{N}_])__(?=\S)(.+?)(?<=\S)__(?![\p{L}\p{N}_])", RegexOptions.Singleline), "<strong>$1</strong>"),
        (Pattern(@"\*(?=[^\s*])(.+?)(?<=[^\s*])\*", RegexOptions.Singleline), "<em>$1</em>"),
        (Pattern(@"(?<![\p{L}\p{N}_])_(?=[^\s_])(.+?)(?<=[^\s_])_(?![\p{L}\p{N}_])", RegexOptions.Singleline), "<em>$1</em>"),
        (Pattern(@"~~(?=\S)(.+?)(?<=\S)~~", RegexOptions.Singleline), "<del>$1</del>")
    ];

    private sealed record Link(string Address, string? Title);
    private sealed record Marker(int Content, int Start, char Sign)
    {
        internal bool Ordered => Sign is '.' or ')';
    }

    private static string Label(string name) =>
        string.Join(' ', name.ToLowerInvariant().Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));

    private sealed class Parser(Uri? baseAddress, bool local, CancellationToken cancellation,
        Func<string, string?>? resolveImage = null, Func<Uri, Uri>? fileLink = null)
    {
        private readonly Dictionary<string, int> ids = [];
        private readonly Dictionary<string, Link> references = [];
        private string? title;
        private bool foundHeading;

        internal Document Parse(string text)
        {
            cancellation.ThrowIfCancellationRequested();
            if (Encoding.UTF8.GetByteCount(text) > LocalText.Limit)
                throw new InvalidDataException("The preview limit is 5 MiB.");
            text = LocalText.Normalize(text).Replace("\t", "    ").Replace("\uE000", "").Replace("\uE001", "");
            if (text.Count(c => c == '\n') >= 50_000)
                throw new InvalidDataException("The preview limit is 50,000 lines.");
            var lines = text.TrimStart('\uFEFF').Split('\n').ToList();
            try
            {
                title = FrontMatter(lines);
                CollectReferences(lines);
                var html = Blocks(lines);
                CheckLength(Encoding.UTF8.GetByteCount(html));
                return new(string.IsNullOrEmpty(title) ? null : title, html);
            }
            catch (RegexMatchTimeoutException error)
            {
                throw new InvalidDataException("This Markdown preview is too complex to display.", error);
            }
        }

        private static string? FrontMatter(List<string> lines)
        {
            if (lines.Count < 3 || lines[0].Trim() != "---" || !lines[1].Contains(':')) return null;
            var end = lines.FindIndex(1, line => line.Trim() is "---" or "...");
            if (end < 0) return null;
            var title = lines.Take(end).FirstOrDefault(line => line.StartsWith("title:", StringComparison.Ordinal))?[6..].Trim();
            lines.RemoveRange(0, end + 1);
            return title is { Length: >= 2 } && title[0] is '"' or '\'' && title[^1] == title[0]
                ? title[1..^1] : title;
        }

        private void CollectReferences(List<string> lines)
        {
            string? fence = null;
            lines.RemoveAll(line =>
            {
                cancellation.ThrowIfCancellationRequested();
                if (line.StartsWith("    ", StringComparison.Ordinal) && local || Encoding.UTF8.GetByteCount(line) > MaxInlineBytes)
                    return false;
                var bare = line.Trim();
                if (fence is not null)
                {
                    if (ClosesFence(bare, fence)) fence = null;
                    return false;
                }
                fence = Fence(bare);
                var close = bare.IndexOf(']');
                if (!bare.StartsWith('[') || close < 2 ||
                    close + 1 >= bare.Length || bare[close + 1] != ':') return false;
                if (new Scanner(bare[(close + 2)..]).Destination(false) is not { } link) return false;
                references.TryAdd(Label(bare[1..close]), link);
                return true;
            });
        }

        private string Plain(string text, int depth = 0)
        {
            var html = new Parser(null, false, cancellation).Inline(text, depth);
            return Unescape(StripTags.Replace(html, "")).Trim();
        }

        private string Heading(int level, string text, int depth)
        {
            var plain = Plain(text);
            if (depth == 0 && !foundHeading)
            {
                foundHeading = true;
                if (level == 1)
                {
                    title = local ? null : plain;
                    if (!local) return "";
                }
            }

            var slug = new StringBuilder();
            foreach (var rune in plain.ToLowerInvariant().EnumerateRunes())
            {
                if (rune.Value == ' ') slug.Append('-');
                else if (Rune.IsLetterOrDigit(rune) || rune.Value is '-' or '_') slug.Append(rune);
            }
            var key = slug.ToString();
            var id = key;
            if (ids.TryGetValue(key, out var suffix))
            {
                do { id = $"{key}-{suffix++}"; } while (ids.ContainsKey(id));
                ids[key] = suffix;
            }
            ids[id] = 1;
            var attribute = id.Length == 0 ? "" : $" id=\"{id}\"";
            return $"<h{level}{attribute}>{Inline(text)}</h{level}>";
        }

        private string Code(string text, string? language = null)
        {
            if (local) return MarkdownDocument.Code(language, text);
            var kind = string.IsNullOrEmpty(language) ? "" : $" class=\"language-{Escape(language)}\"";
            return $"<pre><code{kind}>{Escape(text)}</code></pre>";
        }

        private string Blocks(List<string> lines, int depth = 0, bool tight = false)
        {
            if (depth >= MaxDepth) return Code(string.Join('\n', lines));
            var output = new StringBuilder();
            var index = 0;
            while (index < lines.Count)
            {
                cancellation.ThrowIfCancellationRequested();
                var html = ReadBlock();
                if (string.IsNullOrWhiteSpace(html)) continue;
                if (output.Length > 0) output.Append('\n');
                CheckLength(output.Length + html.Length);
                output.Append(html);
            }
            return output.ToString();

            string ReadBlock()
            {
                var line = lines[index++];
                var bare = line.Trim();
                if (bare.Length == 0) return "";
                if (local && Encoding.UTF8.GetByteCount(line) > MaxInlineBytes)
                    return Paragraph(line);
                if (local && line.StartsWith("    ", StringComparison.Ordinal))
                {
                    List<string> code = [line[4..]];
                    while (index < lines.Count)
                    {
                        if (lines[index].StartsWith("    ", StringComparison.Ordinal)) code.Add(lines[index][4..]);
                        else if (string.IsNullOrWhiteSpace(lines[index])) code.Add("");
                        else break;
                        index++;
                    }
                    while (code.Count > 0 && code[^1].Length == 0) code.RemoveAt(code.Count - 1);
                    return Code(string.Join('\n', code));
                }
                if (Fence(bare) is { } fence)
                {
                    var language = bare[fence.Length..].Trim().Split(' ', 2)[0];
                    var indent = Indent(line);
                    var body = new List<string>();
                    while (index < lines.Count)
                    {
                        var inner = lines[index++];
                        if (ClosesFence(inner.Trim(), fence)) break;
                        body.Add(inner[Math.Min(indent, Indent(inner))..]);
                    }
                    return Code(string.Join('\n', body), language);
                }
                if (!local && bare.StartsWith("<!--", StringComparison.Ordinal))
                {
                    while (!line.Contains("-->", StringComparison.Ordinal) && index < lines.Count) line = lines[index++];
                    return "";
                }
                if (HeadingLevel(bare) is > 0 and var level)
                    return Heading(level, ClosingHashes.Replace(bare[level..].Trim(), "").Trim(), depth);
                if (IsRule(bare)) return "<hr>";
                if (bare.StartsWith('>'))
                {
                    var inner = new List<string>();
                    index--;
                    while (index < lines.Count)
                    {
                        var quote = lines[index].Trim();
                        if (quote.StartsWith('>'))
                            inner.Add(quote.StartsWith("> ", StringComparison.Ordinal) ? quote[2..] : quote[1..]);
                        else if (quote.Length > 0 && !string.IsNullOrWhiteSpace(inner[^1]) && !Starts(quote))
                            inner.Add(quote);
                        else break;
                        index++;
                    }
                    if (!local && inner.Any(text => text.Contains("llms.txt", StringComparison.Ordinal))) return "";
                    return $"<blockquote>{Blocks(inner, depth + 1)}</blockquote>";
                }
                if (ListMarker(line) is { } marker)
                {
                    index--;
                    return RenderList(lines, ref index, marker, depth);
                }
                if (bare.Contains('|') && index < lines.Count && Delimiters(lines[index]) is { } alignments)
                {
                    index--;
                    return Table(lines, ref index, alignments);
                }
                if (IsTagLine(bare))
                {
                    if (local) return $"<p>{Escape(line)}</p>";
                    for (var n = 0; n < 20 && index < lines.Count && !bare.Contains('>'); n++)
                    {
                        var next = lines[index].Trim();
                        if (next.Length == 0) break;
                        bare += " " + next;
                        index++;
                    }
                    return Tags(bare);
                }

                var text = new StringBuilder(line.TrimStart(' '));
                while (index < lines.Count)
                {
                    var next = lines[index];
                    if (local && Encoding.UTF8.GetByteCount(next) > MaxInlineBytes) break;
                    var trimmed = next.Trim();
                    if (trimmed.Length == 0) break;
                    if (trimmed.All(c => c == '=') || trimmed.Length >= 2 && trimmed.All(c => c == '-'))
                    {
                        index++;
                        return Heading(trimmed[0] == '=' ? 1 : 2, text.ToString().Trim(), depth);
                    }
                    if (Starts(trimmed) || ListMarker(next) is { Ordered: false } or { Start: 1 }) break;
                    if (trimmed.Contains('|') && index + 1 < lines.Count && Delimiters(lines[index + 1]) != null) break;
                    text.Append('\n').Append(next.TrimStart(' '));
                    index++;
                }
                return Paragraph(text.ToString());
            }

            string Paragraph(string text)
            {
                var html = Inline(text);
                return tight || string.IsNullOrWhiteSpace(html) ? html : $"<p>{html}</p>";
            }
        }

        private static bool Starts(string bare) => Fence(bare) != null || HeadingLevel(bare) > 0 ||
            IsRule(bare) || bare.StartsWith('>') || bare.StartsWith("<!--", StringComparison.Ordinal) || IsTagLine(bare);

        private static int Indent(string line) => line.Length - line.AsSpan().TrimStart(' ').Length;

        private static string? Fence(string bare)
        {
            if (!bare.StartsWith("```", StringComparison.Ordinal) && !bare.StartsWith("~~~", StringComparison.Ordinal))
                return null;
            var count = bare.Length - bare.AsSpan().TrimStart(bare[0]).Length;
            if (bare[0] == '`' && bare.AsSpan(count).Contains('`')) return null;
            return bare[..count];
        }

        private static bool ClosesFence(string bare, string fence) =>
            bare.Length >= fence.Length && bare.AsSpan().TrimStart(fence[0]).IsEmpty;

        private static int HeadingLevel(string bare)
        {
            var count = bare.Length - bare.AsSpan().TrimStart('#').Length;
            return count is >= 1 and <= 6 && (count == bare.Length || bare[count] == ' ') ? count : 0;
        }

        private static bool IsRule(string bare) => bare.Length >= 3 && bare[0] is '-' or '*' or '_' &&
            bare.All(c => c == bare[0] || c == ' ') && bare.Count(c => c != ' ') >= 3;

        private static bool IsTagLine(string bare) =>
            bare.Length > 2 && bare[0] == '<' && (char.IsLetter(bare[1]) || bare[1] == '/') &&
            (bare.EndsWith('>') || !bare.Contains('>')) && !Autolink.IsMatch(bare) && !Email.IsMatch(bare);

        private static Marker? ListMarker(string line)
        {
            var index = Indent(line);
            if (index == line.Length) return null;
            var start = 1;
            if (line[index] is not ('-' or '*' or '+'))
            {
                var digits = index;
                while (index < line.Length && char.IsAsciiDigit(line[index])) index++;
                if (index - digits is < 1 or > 9 || index == line.Length || line[index] is not ('.' or ')'))
                    return null;
                start = int.Parse(line.AsSpan(digits, index - digits), CultureInfo.InvariantCulture);
            }
            var sign = line[index++];
            var spaces = line.Length - index - line.AsSpan(index).TrimStart(' ').Length;
            if (spaces == 0 && index < line.Length) return null;
            return new(index + (spaces > 4 || index + spaces == line.Length ? 1 : spaces), start, sign);
        }

        private string RenderList(List<string> lines, ref int index, Marker first, int depth)
        {
            var items = new List<List<string>>();
            var current = new List<string>();
            var blank = false;
            var loose = false;
            var content = first.Content;
            for (; index < lines.Count; index++)
            {
                var line = lines[index];
                var bare = line.Trim();
                if (bare.Length == 0)
                {
                    blank = true;
                    current.Add("");
                    continue;
                }
                var item = ListMarker(line);
                if (item?.Sign == first.Sign && Indent(line) < content && !IsRule(bare))
                {
                    if (current.Count > 0)
                    {
                        loose |= blank;
                        items.Add(current);
                    }
                    content = item.Content;
                    current = [line[Math.Min(content, line.Length)..]];
                }
                else if (Indent(line) >= content)
                {
                    loose |= blank && current.Any(text => text.Length > 0);
                    current.Add(line[content..]);
                }
                else if (!blank && !Starts(bare) && item is null) current.Add(bare);
                else break;
                blank = false;
            }
            items.Add(current);

            var tag = first.Ordered ? "ol" : "ul";
            var start = first.Ordered && first.Start != 1 ? $" start=\"{first.Start}\"" : "";
            var result = new StringBuilder($"<{tag}{start}>");
            foreach (var item in items)
            {
                cancellation.ThrowIfCancellationRequested();
                result.Append("<li>");
                while (item.Count > 0 && item[^1].Length == 0) item.RemoveAt(item.Count - 1);
                if (item.Count > 0 && item[0] is ['[', ' ' or 'x' or 'X', ']', ' ', ..])
                {
                    var check = item[0][1] == ' ' ? "" : " checked";
                    result.Append($"<input type=\"checkbox\"{check} disabled> ");
                    item[0] = item[0][4..];
                }
                result.Append(Blocks(item, depth + 1, tight: !loose)).Append("</li>");
                CheckLength(result.Length);
            }
            return result.Append($"</{tag}>").ToString();
        }

        private static List<string>? Delimiters(string line)
        {
            if (!line.Contains('|')) return null;
            var cells = Row(line);
            for (var i = 0; i < cells.Count; i++)
            {
                var cell = cells[i];
                var left = cell.StartsWith(':');
                var right = cell.EndsWith(':');
                var count = cell.Length - (left ? 1 : 0) - (right ? 1 : 0);
                if (count < 1 || !cell.AsSpan(left ? 1 : 0, count).TrimStart('-').IsEmpty) return null;
                cells[i] = left ? (right ? "center" : "left") : (right ? "right" : "");
            }
            return cells;
        }

        private static List<string> Row(string line)
        {
            var bare = line.Trim();
            if (bare.StartsWith('|')) bare = bare[1..];
            if (bare.EndsWith('|') && !bare.EndsWith("\\|", StringComparison.Ordinal)) bare = bare[..^1];
            var cells = new List<string>();
            var cell = new StringBuilder();
            var code = false;
            for (var index = 0; index < bare.Length; index++)
            {
                var c = bare[index];
                if (c == '\\' && index + 1 < bare.Length)
                {
                    if (bare[index + 1] != '|') cell.Append('\\');
                    cell.Append(bare[++index]);
                }
                else if (c == '|' && !code)
                {
                    cells.Add(cell.ToString().Trim());
                    if (cells.Count > MaxCells) return cells;
                    cell.Clear();
                }
                else
                {
                    if (c == '`') code = !code;
                    cell.Append(c);
                }
            }
            cells.Add(cell.ToString().Trim());
            return cells;
        }

        private string Table(List<string> lines, ref int index, List<string> alignments)
        {
            var start = index;
            index += 2;
            while (index < lines.Count && !string.IsNullOrWhiteSpace(lines[index]) && !Starts(lines[index].Trim()))
                index++;
            // Missing cells are padded. Bound the total expansion of a wide table with many short rows.
            if (alignments.Count > MaxCells / (index - start - 1))
                return Code(string.Join('\n', lines.GetRange(start, index - start)));

            var html = new StringBuilder("<div class=\"office-wide\"><table><thead>");
            AddRow(lines[start], "th");
            html.Append("</thead><tbody>");
            for (var row = start + 2; row < index; row++) AddRow(lines[row], "td");
            return html.Append("</tbody></table></div>").ToString();

            void AddRow(string line, string tag)
            {
                cancellation.ThrowIfCancellationRequested();
                var values = Row(line);
                html.Append("<tr>");
                for (var col = 0; col < alignments.Count; col++)
                {
                    var style = alignments[col].Length == 0 ? "" : $" style=\"text-align:{alignments[col]}\"";
                    var value = col < values.Count ? Inline(values[col]) : "";
                    html.Append($"<{tag}{style}>{value}</{tag}>");
                    CheckLength(html.Length);
                }
                html.Append("</tr>");
            }
        }

        // Keep links, code, escaped punctuation and rebuilt tags out of the emphasis pass.
        private string Inline(string text, int depth = 0)
        {
            if (depth >= MaxDepth || Encoding.UTF8.GetByteCount(text) > MaxInlineBytes) return Escape(text);

            var scanner = new Scanner(text);
            var held = new List<string>();
            var heldLength = 0;
            var output = new StringBuilder();
            var pending = new StringBuilder();
            void Flush()
            {
                if (pending.Length == 0) return;
                output.Append(Escape(pending.ToString()));
                pending.Clear();
            }
            void Hold(string html)
            {
                Flush();
                heldLength += html.Length;
                CheckLength(heldLength);
                output.Append('\uE000').Append(held.Count).Append('\uE001');
                held.Add(html);
            }

            while (!scanner.End)
            {
                cancellation.ThrowIfCancellationRequested();
                var current = scanner.Current;
                switch (current)
                {
                    case '\\':
                        scanner.Advance();
                        var next = scanner.Current;
                        if (char.IsAscii(next) && (char.IsPunctuation(next) || char.IsSymbol(next)))
                        {
                            Hold(Escape(next.ToString()));
                            scanner.Advance();
                        }
                        else if (next == '\n') Hold("<br>");
                        else pending.Append('\\');
                        break;

                    case '`':
                        var width = scanner.Backticks();
                        if (scanner.CodeSpan(width) is { } code)
                        {
                            code = code.Replace('\n', ' ');
                            if (code.Length >= 2 && code.StartsWith(' ') && code.EndsWith(' ') && code.Any(c => c != ' '))
                                code = code[1..^1];
                            Hold($"<code>{Escape(code)}</code>");
                        }
                        else pending.Append('`', width);
                        break;

                    case '!' when scanner.Peek(1) == '[':
                    case '[':
                        var image = current == '!';
                        if (image) scanner.Advance();
                        var begin = scanner.Position;
                        if (ReadLink(scanner) is not { } link)
                        {
                            scanner.Position = image ? begin : begin + 1;
                            pending.Append(current);
                            break;
                        }

                        var (label, destination) = link;
                        var target = image ? Address(destination.Address, baseAddress, local) : LinkAddress(destination.Address);
                        var caption = destination.Title is { } name ? $" title=\"{Escape(name)}\"" : "";
                        if (image)
                        {
                            var source = local ? resolveImage?.Invoke(destination.Address) : target;
                            var privacy = local && baseAddress?.IsFile == false ? " referrerpolicy=\"no-referrer\"" : "";
                            if (source != null)
                                Hold($"<img src=\"{Escape(source)}\" alt=\"{Escape(Plain(label, depth + 1))}\"{caption}{privacy} loading=\"lazy\">");
                            else if (local) Hold(Escape(label));
                            else Flush();
                        }
                        else
                        {
                            var inner = Inline(label, depth + 1);
                            Hold(target == null ? inner : $"<a href=\"{Escape(target)}\"{caption}>{inner}</a>");
                        }
                        break;

                    case '<' when Angle(scanner) is { } tag:
                        Hold(tag);
                        break;

                    case 'h' or 'w' when (pending.Length == 0 || !char.IsLetterOrDigit(pending[^1]))
                        && Bare(scanner) is { } bare:
                        Hold(bare);
                        break;

                    case '\n':
                        var before = pending.Length;
                        while (pending.Length > 0 && pending[^1] == ' ') pending.Length--;
                        if (before - pending.Length >= 2) Hold("<br>");
                        else pending.Append('\n');
                        scanner.Advance();
                        break;

                    case '&' when scanner.Match(Entity, 12) is { } entity:
                        Hold(entity);
                        break;

                    default:
                        pending.Append(current);
                        scanner.Advance();
                        break;
                }
            }

            if (scanner.Exhausted) return Escape(text);
            Flush();
            var result = output.ToString();
            if (result.AsSpan().IndexOfAny('*', '_', '~') >= 0)
            {
                foreach (var (expression, replacement) in Emphases)
                    result = expression.Replace(result, replacement);
            }
            return held.Count == 0 ? result :
                Placeholder.Replace(result, match => held[int.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture)]);
        }

        private (string Label, Link Destination)? ReadLink(Scanner scanner)
        {
            scanner.Advance();
            var begin = scanner.Position;
            var depth = 1;
            while (!scanner.End && depth != 0)
            {
                var c = scanner.Current;
                scanner.Advance();
                if (c == '\\' && !scanner.End) scanner.Advance();
                else if (c == '`')
                {
                    while (!scanner.End && scanner.Current != '`') scanner.Advance();
                    if (!scanner.End) scanner.Advance();
                }
                else if (c == '[') depth++;
                else if (c == ']') depth--;
            }
            if (depth != 0) return null;
            var label = scanner.Text[begin..(scanner.Position - 1)];
            if (scanner.Current == '(')
            {
                scanner.Advance();
                return scanner.Destination(true) is { } link ? (label, link) : null;
            }
            var name = label;
            if (scanner.Current == '[')
            {
                var back = scanner.Position;
                scanner.Advance();
                while (!scanner.End && scanner.Current is not ('[' or ']')) scanner.Advance();
                if (scanner.Current == ']')
                {
                    if (scanner.Position > back + 1) name = scanner.Text[(back + 1)..scanner.Position];
                    scanner.Advance();
                }
                else scanner.Position = back;
            }
            return references.TryGetValue(Label(name), out var reference) ? (label, reference) : null;
        }

        private string? LinkAddress(string raw)
        {
            var target = Address(raw, baseAddress, local);
            return fileLink != null && Uri.TryCreate(target, UriKind.Absolute, out var address) && address.IsFile
                ? fileLink(address).AbsoluteUri : target;
        }

        private string? Angle(Scanner scanner)
        {
            if (scanner.Match(Autolink) is { } autolink)
            {
                var raw = autolink[1..^1];
                var url = LinkAddress(raw);
                return url == null ? Escape(raw) : $"<a href=\"{Escape(url)}\">{Escape(raw)}</a>";
            }
            if (scanner.Match(Email) is { } email)
            {
                var label = Escape(email[1..^1]);
                return $"<a href=\"mailto:{label}\">{label}</a>";
            }
            var rest = scanner.Window(2000);
            if (rest.StartsWith("<!--", StringComparison.Ordinal) && rest.IndexOf("-->", StringComparison.Ordinal) is >= 0 and var end)
            {
                scanner.Advance(end + 3);
                return local ? Escape(rest[..(end + 3)].ToString()) : "";
            }
            if (scanner.Match(TagAtStart) is not { } tag) return null;
            return local ? Escape(tag) : RebuildTag(tag, standing: false);
        }

        private static string? Bare(Scanner scanner)
        {
            var start = scanner.Position;
            if (scanner.Match(BareAddress) is not { } raw) return null;
            var excess = raw.Count(c => c == ')') - raw.Count(c => c == '(');
            var length = raw.Length;
            while (length > 0)
            {
                var last = raw[length - 1];
                if (last == ')' && excess > 0) excess--;
                else if (!".,:;!?\"'*_~".Contains(last)) break;
                length--;
            }
            raw = raw[..length];
            var url = raw.StartsWith("www.", StringComparison.Ordinal) ? "https://" + raw : raw;
            if (length <= 7 || Address(url, null, false) is not { } target)
            {
                scanner.Position = start;
                return null;
            }
            scanner.Position = start + length;
            return $"<a href=\"{Escape(target)}\">{Escape(raw)}</a>";
        }

        // All markup in a twin is rebuilt from known tags and attributes. An MDX component
        // can contribute its title and link, but never its original tag or script.
        private string Tags(string text)
        {
            var html = new StringBuilder();
            var last = 0;
            foreach (Match match in Tag.Matches(text))
            {
                html.Append(Escape(text[last..match.Index]));
                html.Append(RebuildTag(match.Value, standing: true));
                last = match.Index + match.Length;
                CheckLength(html.Length);
            }
            return html.Append(Escape(text[last..])).ToString();
        }

        private string RebuildTag(string source, bool standing)
        {
            var closing = source.StartsWith("</", StringComparison.Ordinal);
            var start = closing ? 2 : 1;
            var end = start;
            while (end < source.Length && (char.IsAsciiLetterOrDigit(source[end]) || source[end] == '-')) end++;
            var name = source[start..end];
            if (name.ToLowerInvariant() is "note" or "tip" or "info" or "warning" or "caution" or "danger" or
                "check" or "callout" or "aside" or "admonition")
                return closing ? "</blockquote>" : "<blockquote>";

            string[]? allowed = name switch
            {
                "a" => ["href", "title"],
                "img" => ["alt", "src", "title"],
                "abbr" => ["title"],
                "th" or "td" => ["align"],
                "ol" => ["start"],
                "br" or "em" or "i" or "strong" or "b" or "u" or "s" or "del" or "ins" or
                "code" or "kbd" or "mark" or "sub" or "sup" or "small" or "details" or "summary" or
                "figure" or "figcaption" or "table" or "thead" or "tbody" or "tr" or "blockquote" or
                "hr" or "p" or "pre" or "ul" or "li" or "h1" or "h2" or "h3" or "h4" or "h5" or "h6" => [],
                _ => null
            };
            if (closing) return allowed == null ? "" : $"</{name}>";
            if (allowed is { Length: 0 }) return $"<{name}>";

            var attributes = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (Match match in Attribute.Matches(source))
            {
                var g = match.Groups;
                attributes[g[1].Value] = Unescape(g[3].Success ? g[3].Value : g[4].Success ? g[4].Value : g[5].Value);
            }
            if (allowed == null)
            {
                if (!attributes.TryGetValue("title", out var label) || label.Length == 0) return "";
                var part = $"<strong>{Escape(label)}</strong>";
                if (attributes.TryGetValue("href", out var href) && Address(href, baseAddress, false) is { } url)
                    part = $"<a href=\"{Escape(url)}\">{part}</a>";
                return standing ? $"<p class=\"office-part\">{part}</p>" : part;
            }

            var result = new StringBuilder($"<{name}");
            foreach (var key in allowed)
            {
                if (!attributes.TryGetValue(key, out var value)) continue;
                if (key is "href" or "src")
                {
                    if (Address(value, baseAddress, false) is not { } target) continue;
                    value = target;
                }
                result.Append($" {key}=\"{Escape(value)}\"");
            }
            if (name == "img")
            {
                if (!attributes.TryGetValue("src", out var src) || Address(src, baseAddress, false) is null) return "";
                result.Append(" loading=\"lazy\"");
            }
            return result.Append('>').ToString();
        }
    }

    // Failed bracket and backtick searches can rewind. Keep their combined work
    // proportional to the paragraph size, including for unbalanced input.
    private sealed class Scanner(string text)
    {
        private int steps = text.Length * 12 + 128;
        internal string Text { get; } = text;
        internal int Position { get; set; }
        internal bool Exhausted => steps <= 0;
        internal bool End => Exhausted || Position >= Text.Length;
        internal char Current => Peek(0);
        internal char Peek(int offset) => !Exhausted && Position + offset < Text.Length ? Text[Position + offset] : '\0';
        internal ReadOnlySpan<char> Window(int limit) => Text.AsSpan(Position, Math.Min(Text.Length - Position, limit));

        internal void Advance(int count = 1)
        {
            steps -= count;
            Position += count;
        }

        internal string? Match(Regex pattern, int limit = 2000)
        {
            var matches = pattern.EnumerateMatches(Window(limit));
            if (!matches.MoveNext()) return null;
            var value = Text.Substring(Position, matches.Current.Length);
            Advance(value.Length);
            return value;
        }

        internal int Backticks()
        {
            var start = Position;
            while (Current == '`') Advance();
            return Position - start;
        }

        internal string? CodeSpan(int width)
        {
            var start = Position;
            while (!End)
            {
                if (Current != '`') Advance();
                else if (Backticks() == width) return Text[start..(Position - width)];
            }
            Position = start;
            return null;
        }

        internal Link? Destination(bool closing)
        {
            SkipSpaces();
            var address = new StringBuilder();
            if (Current == '<')
            {
                Advance();
                while (!End && Current is not ('>' or '\n'))
                {
                    address.Append(Current);
                    Advance();
                }
                if (Current != '>') return null;
                Advance();
            }
            else
            {
                var depth = 0;
                while (!End && !char.IsWhiteSpace(Current))
                {
                    if (Current == '(') depth++;
                    if (Current == ')')
                    {
                        if (depth == 0) break;
                        depth--;
                    }
                    if (Current == '\\' && char.IsPunctuation(Peek(1))) Advance();
                    address.Append(Current);
                    Advance();
                }
            }

            SkipSpaces();
            string? title = null;
            if (Current is '"' or '\'' or '(')
            {
                var close = Current == '(' ? ')' : Current;
                Advance();
                var start = Position;
                while (!End && Current != close) Advance();
                if (Current != close) return null;
                title = Text[start..Position];
                Advance();
                SkipSpaces();
            }
            if (closing)
            {
                if (Current != ')') return null;
                Advance();
            }
            else if (!End) return null;
            return new(address.ToString(), title);
        }

        private void SkipSpaces()
        {
            while (Current is ' ' or '\n') Advance();
        }
    }
}
