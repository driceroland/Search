"""Generate typed Windows tables from Swift literal declarations in the pinned release."""

import argparse
import json

from swift_to_csharp import children, text, csharp_string, swift_escapes
from swift_transpile import read_blobs, swift_files
from windows_parity import BASELINE, ROOT
from windows_regressions import PARSER


def declarations(node):
    if node.type == "property_declaration":
        binding = node.child_by_field_name("name")
        value = node.child_by_field_name("value")
        if binding and value and value.type in {"array_literal", "dictionary_literal"}:
            yield text(binding), value
    for child in children(node):
        yield from declarations(child)


def literal(node):
    if node.has_error:
        raise ValueError(f"Invalid source at {node.start_point}")
    if node.type == "line_string_literal":
        return json.loads(text(node))
    if node.type in {"array_literal", "tuple_expression"}:
        return [literal(child) for child in children(node)]
    if node.type == "dictionary_literal":
        return {literal(key): literal(value) for key, value in zip(
            node.children_by_field_name("key"), node.children_by_field_name("value"), strict=True)}
    raise ValueError(f"Nonliteral {node.type} at {node.start_point}")


def field(tree, name):
    matches = [value for key, value in declarations(tree) if key == name]
    if len(matches) != 1:
        raise ValueError(f"Expected one literal binding for {name}, found {len(matches)}")
    return literal(matches[0])


def icon_tables(sources):
    arc, spaces = sources["ImportArc"], sources["Spaces"]
    symbols, names = field(spaces, "icons"), field(spaces, "iconNames")
    zen = {word: symbol for symbol, values in field(arc, "groups") for word in values}
    emoji = {word: symbol for symbol, values in field(arc, "byEmoji") for word in values}
    mappings = [("ArcIcons", field(arc, "byArcIcon")), ("ZenIcons", zen), ("EmojiIcons", emoji)]
    lines = ["namespace Search.Core;", "", "public static partial class ImportArc", "{"]
    lines.append("    public static IReadOnlyDictionary<string, string> Icons { get; } = new Dictionary<string, string>")
    lines.append("    {")
    for symbol, name in zip(symbols, names, strict=True):
        lines.append(f"        [{csharp_string(symbol)}] = {csharp_string(name)},")
    lines.append("    };")
    for name, mapping in mappings:
        if not mapping or set(mapping.values()) - set(symbols):
            raise ValueError(f"Unknown symbol in {name}")
        comparison = "Ordinal" if name == "EmojiIcons" else "OrdinalIgnoreCase"
        lines.extend(["", f"    private static readonly Dictionary<string, string> {name} = new(StringComparer.{comparison})", "    {"])
        for word, symbol in mapping.items():
            lines.append(f"        [{csharp_string(word)}] = {csharp_string(symbol)},")
        lines.append("    };")
    lines.extend(["", "    private static readonly (string Symbol, string[] Words)[] NameIcons =", "    ["])
    for symbol, words in field(arc, "byWord"):
        if symbol not in symbols:
            raise ValueError(f"Unknown symbol {symbol}")
        lines.append(f"        ({csharp_string(symbol)}, [{', '.join(csharp_string(word) for word in words)}]),")
    lines.extend(["    ];", "}"])
    return "\n".join(lines) + "\n"


def descendants(node):
    yield node
    for child in children(node):
        yield from descendants(child)


def engine_tables(sources):
    """Join the title, query and suggestion switches on each Swift enum case."""
    def switches(tree):
        for switch in descendants(tree):
            if switch.type != "switch_statement":
                continue
            entries = {}
            for entry in children(switch):
                if entry.type != "switch_entry":
                    continue
                pattern, body = children(entry)
                key = text(pattern).removeprefix(".")
                if key == "custom":
                    continue
                (statement,) = children(body)
                entries[key] = literal(statement.child_by_field_name("result"))
            if "google" in entries:
                yield entries

    titles, pages = switches(sources["Engine"])
    (suggestions,) = switches(sources["EngineSuggest"])
    if titles.keys() != pages.keys() or pages.keys() != suggestions.keys():
        raise ValueError("Inconsistent search provider cases")
    lines = ["namespace Search.Core;", "", "public sealed partial record SearchEngine", "{",
             "    public static readonly SearchEngine[] BuiltIn =", "    ["]
    for key in titles:
        values = [csharp_string(table[key]) for table in (titles, pages, suggestions)]
        lines.append(f"        new({', '.join(values)}),")
    lines.extend(["    ];", "}"])
    return "\n".join(lines) + "\n"


def site_tables(sources):
    """Translate the release site's constructor literals, including the two localized hosts."""

    def localized(node):
        if node.type == "simple_identifier" and text(node) == "amazon":
            return "Amazon"
        if node.type != "line_string_literal":
            raise ValueError(f"Unknown search site value at {node.start_point}")
        source = text(node)
        for variable in ("language", "amazon"):
            marker = "\\(" + variable + ")"
            if marker in source:
                before, after = source.split(marker)
                return f'{csharp_string(before[1:])} + {variable.title()} + {csharp_string(after[:-1])}'
        return csharp_string(literal(node))

    (binding,) = [node for node in descendants(sources["SiteSearch"])
                  if node.type == "property_declaration" and node.child_by_field_name("name")
                  and text(node.child_by_field_name("name")) == "made"]
    (sites,) = [node for node in descendants(binding) if node.type == "array_literal"
                and children(node) and children(node)[0].type == "call_expression"]
    lines = ["namespace Search.Core;", "", "public static partial class SiteSearch", "{",
             "    public static IReadOnlyList<SearchSite> BuiltIn { get; } =", "    ["]
    for call in children(sites):
        if call.type != "call_expression" or text(children(call)[0]) != "SearchSite":
            raise ValueError(f"Unsupported search site at {call.start_point}")
        args = {text(arg.child_by_field_name("name")): arg.child_by_field_name("value")
                for arg in descendants(call) if arg.type == "value_argument"}
        aliases = literal(args.pop("aliases")) if "aliases" in args else []
        if set(args) != {"name", "host", "template"}:
            raise ValueError(f"Unknown search options {args}")
        fields = [localized(args[key]) for key in ("name", "host", "template")]
        fields.extend(csharp_string(alias) for alias in aliases)
        lines.append(f"        new({', '.join(fields)}),")
    lines.extend(["    ];", "}"])
    return "\n".join(lines) + "\n"


def swift_script(tree, name):
    (value,) = [node.child_by_field_name("value") for node in descendants(tree)
                if node.type == "property_declaration" and node.child_by_field_name("name")
                and text(node.child_by_field_name("name")) == name]
    if value.has_error or value.type not in {"multi_line_string_literal", "raw_string_literal"}:
        raise ValueError(f"Expected a release script for {name}")
    raw = text(value).splitlines()
    margin = raw[-1].index('"""')
    body = "\n".join(line[margin:] for line in raw[1:-1])
    if value.type == "raw_string_literal":
        if raw[0] != '#"""' or raw[-1].strip() != '"""#' or "\\#" in body:
            raise ValueError(f"Unsupported raw Swift script for {name}")
        return body
    return swift_escapes(body, "", value)


def script_class(class_name, script, **additional):
    lines = ["namespace Search.Core;", "", f"public static partial class {class_name}", "{"]
    for member, code in {"Script": script, **additional}.items():
        lines += [f'    public const string {member} = """',
                  *[("        " + line).rstrip() for line in code.splitlines()], '        """;']
    return "\n".join([*lines, "}", ""])


def extension_measure(sources):
    return script_class("ExtensionPopup", swift_script(sources["ExtensionPopup"], "preferred"),
                        Reach=swift_script(sources["ExtensionPopup"], "reach"))


def player_scripts(sources):
    return script_class("Player", swift_script(sources["Player"], "still"),
                        Again=swift_script(sources["Player"], "again"))


def page_script(name, field_name="script"):
    def convert(sources):
        return script_class(name, swift_script(sources[name], field_name))
    return convert


def dusk(sources):
    # WebView2 reads the isolated world's state directly and forwards the
    # parent decision to child frames. WebKit's message handlers are absent.
    script = swift_script(sources["Dusk"], "script")
    slot = "/*COLOURS*/"
    if script.count(slot) != 1 or script.count("webkit.messageHandlers.officeDusk.postMessage") != 2:
        raise ValueError("Check Dusk's colour engine and state notifications")
    script = script.replace(slot, swift_script(sources["DuskColours"], "engine"))
    script = script.replace("webkit.messageHandlers.officeDusk.postMessage",
                            "(message => { if (!message.frame) searchDuskState(JSON.stringify(message)); })")
    # A WebView survives changes of window material (including full screen).
    # Make the release's alpha curve switchable without replacing a document
    # or duplicating the engine's stylesheet observers.
    script = script.replace("/*GLASSPAGES*/false", "true")
    script = script.replace("alpha * max(var(--office-dusk-mask",
                            "alpha * max(var(--office-dusk-paper, 1), var(--office-dusk-mask")
    script = script.replace("var text = base;", "var text = paper(base);")
    script = script.replace("ground.replaceSync(base);", """
      var opaque = !config.glass;
      var paper = function (css) {
        return css.replace(':root {', ':root { --office-dusk-paper: ' + (opaque ? 1 : 0) + ';');
      };
      ground.replaceSync(paper(base));""")
    script = script.replace("if (on === showing) return;", """
          if (opaque !== !config.glass) {
            opaque = !config.glass;
            ground.cssRules[0].style.setProperty('--office-dusk-paper', opaque ? '1' : '0');
            grounded = null;
          }
          if (on === showing) return;""")
    if script.count("--office-dusk-paper") != 3:
        raise ValueError("Check the Dusk glass hooks")
    return script_class("Dusk", script)


def hover_links(sources):
    script = swift_script(sources["StatusLine"], "script")
    post = "webkit.messageHandlers.link.postMessage"
    if script.count(post) != 1:
        raise ValueError("Unexpected hovered link relay")
    return script_class("StatusLine", script.replace(post, "__searchHoveredLink"))


def known_sites(sources):
    known = field(sources["History"], "known")
    if not known or len({host for host, _ in known}) != len(known):
        raise ValueError("Expected distinct release history hosts")
    return "\n".join(["namespace Search.Core;", "", "public static partial class History", "{",
                      "    public static readonly (string Host, string Title)[] Known =",
                      "    [", *[f"        ({csharp_string(host)}, {csharp_string(title)}),"
                                for host, title in known], "    ];", "}", ""])


def address_commands(sources):
    """Keep Return aliases separate from extra words that only suggest a menu action."""
    tree = sources["AddressCommands"]
    cases, = [v for k, v in declarations(tree) if k == "allCases"]
    ids = {"settings": "preferences", "newPrivateTab": "private", "downloads": "download",
           "toggleSidebar": "sidebar", "openBlankTab": "blankTab"}
    words = {}
    for node in descendants(tree):
        if node.type != "switch_entry":
            continue
        pattern, *body = children(node)
        if not text(pattern).startswith(".") or len(body) != 1:
            continue
        arrays = [v for v in descendants(body[0]) if v.type == "array_literal"]
        if len(arrays) == 1 and "(" not in text(pattern):
            words[text(pattern)[1:]] = literal(arrays[0])
    keys = [text(case).removeprefix(".") for case in children(cases)]
    if not keys or set(words) != set(keys) | {"openBlankTab"}:
        raise ValueError("Check the release address word switch")
    lines = ["namespace Search.Core;", "", "public static partial class AddressCommands", "{",
             "    private static readonly Alias[] Aliases =", "    ["]
    for key in keys:
        values = [ids.get(key, key), words[key][0].title(), *words[key]]
        lines.append(f"        new({', '.join(map(csharp_string, values))}),")
    lines += ["    ];", "", "    private static readonly Dictionary<string, string> AlsoCalled = new()", "    {"]
    for key, extra in field(tree, "alsoCalled").items():
        lines.append(f"        [{csharp_string(key)}] = {csharp_string(extra)},")
    lines += ["    };", "", "    private static readonly HashSet<string> NeedsPage =", "    ["]
    for key in field(tree, "needsPage"):
        lines.append(f"        {csharp_string(key)},")
    return "\n".join([*lines, "    ];", "}", ""])


def popup_relay(sources):
    script = swift_script(sources["PopupGesture"], "script")
    for old, new in [("window.webkit.messageHandlers.officePopupGesture.postMessage", "postGesture"),
                     ("e.metaKey", "e.ctrlKey")]:
        if script.count(old) != 1:
            raise ValueError(f"Unexpected occurrence count for {old}")
        script = script.replace(old, new)
    return script_class("PopupGestureRelay", script)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    options = parser.parse_args()
    paths = [f"Sources/Search/{name}.swift" for name in
             ("AddressCommands", "ImportArc", "Spaces", "SiteSearch", "Engine", "EngineSuggest", "PopupGesture", "ExtensionPopup",
              "History", "Player", "VideoKeys", "AutoScroll", "ModernKeys", "PageFind", "StatusLine", "PageDrafts", "Dusk", "DuskColours")]
    trees = {path.split("/")[-1].removesuffix(".swift"): PARSER.parse(data).root_node
             for path, data in read_blobs(swift_files(BASELINE, paths))}
    marker = "// <auto-generated> scripts/windows_tables.py"
    for source, convert in [("ImportArc", icon_tables), ("SiteSearch", site_tables), ("Engine", engine_tables),
                            ("AddressCommands", address_commands), ("PopupGesture", popup_relay), ("ExtensionPopup", extension_measure),
                            ("Player", player_scripts), ("History", known_sites),
                            ("VideoKeys", page_script("VideoKeys")), ("AutoScroll", page_script("AutoScroll")),
                            ("ModernKeys", page_script("ModernKeys", "pageScript")),
                            ("PageFind", page_script("PageFind")), ("StatusLine", hover_links),
                            ("PageDrafts", page_script("PageDrafts")), ("Dusk", dusk)]:
        path = ROOT / "Sources" / "Search" / (source + ".generated.cs")
        if path.is_symlink() or not path.resolve().is_relative_to(ROOT):
            raise ValueError(f"Refusing redirected output {path}")
        output = marker + "\n// Release " + BASELINE[:12] + "\n" + convert(trees)
        previous = path.read_text(encoding="utf-8") if path.exists() else ""
        if previous != output:
            if options.check or previous and not previous.startswith(marker + "\n"):
                raise ValueError(f"Check {path}")
            path.write_text(output, encoding="utf-8", newline="\n")
        print(f"{path.name} from release {BASELINE[:12]}")


if __name__ == "__main__":
    main()
