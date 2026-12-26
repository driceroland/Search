"""Translate the supported Swift syntax tree nodes to C# source."""

import json
import re
from dataclasses import dataclass, field


PRIMITIVES = {
    "Bool": "bool", "String": "string", "Int": "long", "UInt": "ulong",
    "Int8": "sbyte", "UInt8": "byte", "Int16": "short", "UInt16": "ushort",
    "Int32": "int", "UInt32": "uint", "Int64": "long", "UInt64": "ulong",
    "Float": "float", "Double": "double", "CGFloat": "double", "Void": "void",
    "UUID": "Guid", "Date": "DateTimeOffset", "URL": "Uri",
}
KEYWORDS = set("""
    abstract as base bool break byte case catch char checked class const continue decimal
    default delegate do double else enum event explicit extern false finally fixed float for
    foreach goto if implicit in int interface internal is lock long namespace new null object
    operator out override params private protected public readonly ref return sbyte sealed short
    sizeof stackalloc static string struct switch this throw true try typeof uint ulong unchecked
    unsafe ushort using virtual void volatile while record required file var
""".split())
PLATFORM_IMPORTS = {
    "AppKit": "WPF or Win32", "Cocoa": "WPF or Win32", "SwiftUI": "WPF",
    "WebKit": "WebView2", "UniformTypeIdentifiers": "Windows file types",
    "Combine": ".NET events or observable state", "QuartzCore": "WPF composition",
    "AVFoundation": "Windows media APIs", "CoreAudio": "Windows audio APIs",
    "CoreGraphics": "WPF or Windows graphics", "CloudKit": "approved platform exception or Windows equivalent",
    "LocalAuthentication": "Windows sign-in APIs", "Security": "Windows credential APIs",
    "ServiceManagement": "Windows startup registration", "OSLog": ".NET logging",
}
TRIVIA = {"comment", "multiline_comment"}
STRING_KINDS = {"line_string_literal", "multi_line_string_literal", "raw_string_literal"}
PRECEDENCE = {operator: rank for rank, group in enumerate([
    ["||"], ["&&"], ["==", "!=", "<", ">", "<=", ">="], ["??"],
    ["+", "-", "|", "^"], ["*", "/", "%", "&"], ["<<", ">>"],
]) for operator in group}
MATH = {"min": "Min", "max": "Max", "abs": "Abs", "pow": "Pow",
        "sqrt": "Sqrt", "sin": "Sin", "cos": "Cos", "floor": "Floor", "ceil": "Ceiling"}


class Unsupported(Exception):
    def __init__(self, node, reason):
        self.line = node.start_point.row + 1
        self.column = node.start_point.column + 1
        self.reason = reason


def text(node):
    return node.text.decode("utf-8")


def children(node):
    return [child for child in node.named_children if child.type not in TRIVIA]


def child_of(node, kind):
    return next((child for child in children(node) if child.type == kind), None)


def require(node, name):
    value = node.child_by_field_name(name)
    if value is None:
        raise Unsupported(node, f"{node.type} has no supported {name}")
    return value


def identifier(node):
    name = text(node).strip("`")
    if not name.isidentifier() or name == "_":
        raise Unsupported(node, f"Unsupported identifier {name}")
    return "@" + name if name in KEYWORDS else name


def lines_of_block(lines):
    return ["{", *["    " + line if line else "" for line in lines], "}"]


def csharp_string(value):
    return json.dumps(value, ensure_ascii=False).replace("\x85", "\\u0085").replace("\u2028", "\\u2028").replace("\u2029", "\\u2029")


def swift_escapes(value, pounds, node):
    escapes = {"0": "\0", "t": "\t", "n": "\n", "r": "\r", '"': '"', "'": "'", "\\": "\\"}

    def replace(match):
        word = match[1]
        if word in escapes:
            return escapes[word]
        if word.startswith("u{"):
            codepoint = int(word[2:-1], 16)
            if codepoint <= 0x10ffff and not 0xd800 <= codepoint <= 0xdfff:
                return chr(codepoint)
        if word == "\n":
            return ""
        raise Unsupported(node, f"Unsupported Swift string escape {word!r}")

    return re.sub(re.escape("\\" + pounds) + r"(u\{[0-9A-Fa-f]+\}|\n|.)", replace, value)


@dataclass
class Context:
    names: dict = field(default_factory=dict)
    test: bool = False
    type_name: str | None = None

    def fork(self):
        return Context(self.names.copy(), self.test, self.type_name)


class Converter:
    def __init__(self):
        self.diagnostics = []
        self.imports = []
        self.local_index = 0

    def note(self, error):
        self.diagnostics.append({"line": error.line, "column": error.column, "reason": error.reason})

    def convert(self, root, source_path, namespace):
        self.syntax_errors(root)
        declarations = []
        free = []
        for node in children(root):
            try:
                if node.type == "import_declaration":
                    self.imports.append(text(child_of(node, "identifier")))
                elif node.type == "class_declaration":
                    translated = self.declaration(node)
                    if translated:
                        declarations.extend([*translated, ""])
                elif node.type in {"function_declaration", "property_declaration"}:
                    free.extend(self.member(node, Context(), static=True))
                elif not node.has_error:
                    raise Unsupported(node, f"Unsupported top-level {node.type}")
            except Unsupported as error:
                self.note(error)
        if free:
            name = re.sub(r"\W", "_", source_path.rsplit("/", 1)[-1].removesuffix(".swift"))
            declarations.extend([f"internal static class {name}File", *lines_of_block(free)])
        if not declarations:
            return ""
        return "\n".join([
            "// Generated from " + source_path + ". Review behavior and platform APIs before adopting.",
            "#nullable enable", "using System;", "using System.Collections.Generic;",
            "using System.Linq;", "using System.Threading.Tasks;", "",
            *([f"namespace {namespace};", ""] if namespace else []),
            *declarations,
        ]).rstrip() + "\n"

    def syntax_errors(self, node):
        if not node.has_error:
            return
        if node.is_error or node.is_missing:
            self.note(Unsupported(node, f"Swift parser could not read {node.type}"))
            return
        for child in node.children:
            self.syntax_errors(child)

    def declaration(self, node):
        kind = text(require(node, "declaration_kind"))
        name_node = require(node, "name")
        if kind == "extension":
            # Search's Browser extensions can be moved into the existing partial class.
            if text(name_node) in {"Browser", "BrowserWindow", "Tab", "DeveloperToolsSession"}:
                self.note(Unsupported(node, f"Bind this extension to the Windows {text(name_node)} type"))
                return self.type_body(f"partial class {text(name_node)}", require(node, "body"),
                                      Context(type_name=text(name_node)))
            raise Unsupported(node, f"Extension of {text(name_node)} needs a C# host")
        name = identifier(name_node)
        body = require(node, "body")
        conformances = [text(require(item, "inherits_from")) for item in children(node)
                        if item.type == "inheritance_specifier"]
        allowed = {"modifiers", "type_identifier", "inheritance_specifier", body.type}
        if any(item.type not in allowed for item in children(node)):
            raise Unsupported(node, f"Unsupported generic or constrained {kind}")
        mods = self.modifiers(node)
        visibility = mods.get("visibility", "internal" if node.parent.type == "source_file" else "public")
        if kind == "enum":
            members = children(body)
            if any(item.type == "enum_entry" for item in members):
                return self.enum(node, name, visibility, conformances, members)
            if conformances:
                raise Unsupported(node, "A static enum namespace has unsupported conformances")
            return self.type_body(f"{visibility} static class {name}", body, Context(type_name=name))
        if kind == "struct":
            return self.structure(node, name, visibility, body, conformances)
        if kind == "class":
            test = conformances == ["XCTestCase"]
            inherited = ""
            if conformances and not test:
                self.note(Unsupported(node, "Resolve the Swift base type and protocols against Windows APIs"))
                inherited = " : " + ", ".join(conformances)
            sealed = "sealed " if mods.get("final") else ""
            return self.type_body(f"{'public' if test else visibility} {sealed}class {name}{inherited}",
                                  body, Context(test=test, type_name=name))
        raise Unsupported(node, f"Unsupported declaration kind {kind}")

    def structure(self, node, name, visibility, body, conformances):
        # Swift supplies a memberwise initializer for plain records. Keep its
        # positional and named arguments, and copy semantics, in the C# record.
        fields = []
        remaining = []
        added_fields = []
        optional_before_required = False
        has_initializer = any(item.type == "init_declaration" for item in children(body))
        for item in children(body):
            if (item.type == "property_declaration" and
                not item.child_by_field_name("computed_value") and not has_initializer and
                child_of(item, "modifiers") is None):
                try:
                    field_name, field_type, value, binding = self.field_info(item)
                    field_type = field_type or self.literal_type(value)
                    if not field_type:
                        raise Unsupported(item, "The stored Swift member's type needs resolution")
                    if binding == "let" and value is not None:
                        remaining.append(item)
                        continue
                    default = self.expression(value, Context(), field_type) if value else (
                        "null" if field_type.endswith("?") and binding == "var" else "")
                    if default and default != "null" and not self.constant_expression(value):
                        self.note(Unsupported(item, "Review the nonconstant default in the Swift memberwise initializer"))
                        default = ""
                    if not default and any(existing[1] for existing in fields):
                        optional_before_required = True
                    fields.append((f"{field_type} {field_name}", default))
                    if binding == "let":
                        added_fields.append(f"public {field_type} {field_name} {{ get; init; }} = {field_name};")
                except Unsupported as error:
                    self.note(error)
            else:
                remaining.append(item)
        if optional_before_required:
            self.note(Unsupported(node, "Swift allows defaults before required fields. Review the generated initializer."))
        if "Codable" in conformances:
            self.note(Unsupported(node, "Check the Swift Codable wire format against .NET serialization"))
        inherited = [item for item in conformances if item not in {"Equatable", "Hashable", "Codable", "Sendable", "Identifiable"}]
        if inherited:
            self.note(Unsupported(node, "Resolve the Swift struct protocols against Windows APIs"))
        keyword = "record struct" if fields or "Equatable" in conformances else "struct"
        parameters = [param + (" = " + default if default and not optional_before_required else "")
                      for param, default in fields]
        constructor = "(" + ", ".join(parameters) + ")" if fields else ""
        protocols = " : " + ", ".join(inherited) if inherited else ""
        header = f"{visibility} {keyword} {name}{constructor}{protocols}"
        if not remaining and not added_fields:
            return [header + ";"] if fields else ([header, "{", "}"] if not children(body) else [])
        if not fields and not has_initializer and any(
                item.type == "property_declaration" and item.child_by_field_name("value") and
                not self.modifiers(item, report=False).get("static") for item in remaining):
            added_fields.extend([f"public {name}() {{ }}", ""])
        implementation = added_fields + self.members(body, Context(type_name=name), remaining)
        if not implementation and children(body) and not fields:
            return []
        return [header, *lines_of_block(implementation)]

    def constant_expression(self, node):
        return node is not None and (bool(self.literal_type(node)) or node.type == "nil_literal")

    def enum(self, node, name, visibility, conformances, members):
        if any(item != "CaseIterable" and item not in PRIMITIVES and item not in {"Equatable", "Sendable", "Codable", "CodingKey", "Identifiable"}
               for item in conformances):
            raise Unsupported(node, "Enum protocol or serialization needs an adapter")
        if any(item in {"Codable", "CodingKey", "Identifiable"} for item in conformances):
            self.note(Unsupported(node, "Review enum identity and serialization in the Windows model"))
        base = conformances[0] if conformances and conformances[0] in PRIMITIVES else None
        if base and base not in {"String", "Int", "UInt", "Int32", "UInt32", "Int64", "UInt64"}:
            raise Unsupported(node, f"Unsupported enum raw type {base}")
        cases = []
        raw_strings = []
        for item in members:
            if item.type != "enum_entry":
                self.note(Unsupported(item, "Move this Swift enum member into a C# helper or richer type"))
                continue
            for index, value in enumerate(item.children):
                field_name = item.field_name_for_child(index)
                if field_name == "name":
                    cases.append(identifier(value))
                    raw_strings.append(csharp_string(text(value).strip("`")))
                elif field_name == "raw_value":
                    if base == "String":
                        raw_strings[-1] = self.expression(value, Context())
                        if not raw_strings[-1].startswith('"'):
                            raise Unsupported(value, "Enum raw string is not a literal")
                    else:
                        cases[-1] += " = " + self.expression(value, Context())
                elif value.is_named:
                    raise Unsupported(value, "Associated enum values need a discriminated union")
        enum_type = f" : {PRIMITIVES[base]}" if base and base != "String" else ""
        output = [f"{visibility} enum {name}{enum_type}", *lines_of_block([case + "," for case in cases])]
        if base == "String":
            output += [
                "", f"{visibility} static class {name}RawValues", "{",
                f"    public static string RawValue({name} value) => value switch", "    {",
                *[f"        {name}.{case} => {raw}," for case, raw in zip(cases, raw_strings)],
                "        _ => throw new ArgumentOutOfRangeException(nameof(value)),", "    };", "}",
            ]
        return output

    def members(self, body, context, selected=None):
        output = []
        for node in children(body) if selected is None else selected:
            if node.has_error:
                continue
            try:
                member = self.member(node, context)
                if member and output:
                    output.append("")
                output.extend(member)
            except Unsupported as error:
                self.note(error)
        return output

    def type_body(self, header, body, context):
        members = self.members(body, context)
        return [header, *lines_of_block(members)] if members or not children(body) else []

    def member(self, node, context, static=False):
        if node.type == "class_declaration":
            return self.declaration(node)
        if node.type not in {"function_declaration", "property_declaration", "init_declaration"}:
            raise Unsupported(node, f"Unsupported {node.type}")
        mods = self.modifiers(node)
        props = mods.get("visibility", "public") + " "
        is_static = static or mods.get("static")
        if is_static:
            props += "static "
        if node.type in {"function_declaration", "init_declaration"}:
            return self.function(node, props, context)
        name, typ, value, binding = self.field_info(node)
        computed = node.child_by_field_name("computed_value")
        if computed:
            statements = child_of(computed, "statements")
            if statements is None and len(children(computed)) == 1:
                getter = child_of(computed, "computed_getter")
                statements = child_of(getter, "statements") if getter else None
            if statements is None:
                raise Unsupported(computed, "Custom accessors need an adapter")
            return [f"{props}{typ} {name}", *lines_of_block([
                "get", *lines_of_block(self.statements(statements, context.fork(), implicit_return=True))])]
        if not typ:
            typ = self.literal_type(value)
        if not typ:
            raise Unsupported(node, "Swift inferred member type needs type resolution")
        if binding == "let":
            props += "readonly "
        initializer = " = " + self.expression(value, context, typ) if value else ""
        return [f"{props}{typ} {name}{initializer};"]

    def modifiers(self, node, report=True):
        result = {}
        mods = child_of(node, "modifiers")
        if mods is None:
            return result
        for modifier in children(mods):
            token = text(modifier)
            if token in {"public", "private", "fileprivate", "internal"}:
                result["visibility"] = "private" if token == "fileprivate" else token
            elif token in {"static", "final", "mutating"}:
                result[token] = True
            elif modifier.type == "attribute" or token.endswith("(set)"):
                if report:
                    self.note(Unsupported(modifier, f"Translate Swift annotation {token} into Windows behavior"))
            elif token != "@inline(__always)":
                raise Unsupported(modifier, f"Swift modifier or attribute {token} needs review")
        return result

    def field_info(self, node):
        pattern = require(node, "name")
        bound = identifier(require(pattern, "bound_identifier"))
        annotation = child_of(node, "type_annotation")
        typ = self.type_of(require(annotation, "name")) if annotation else ""
        binding = text(child_of(node, "value_binding_pattern"))
        if len(node.children_by_field_name("name")) != 1 or binding not in {"let", "var"}:
            raise Unsupported(node, "Compound Swift binding needs an adapter")
        return bound, typ, node.child_by_field_name("value"), binding

    def type_of(self, node):
        if node.type == "optional_type":
            wrapped = require(node, "wrapped")
            if wrapped.type == "optional_type":
                raise Unsupported(node, "Nested Swift optionals need a distinct representation")
            return self.type_of(wrapped) + "?"
        if node.type == "array_type":
            return f"List<{self.type_of(require(node, 'name'))}>"
        if node.type == "dictionary_type":
            keys = node.children_by_field_name("name")
            return "Dictionary<" + ", ".join(self.type_of(part) for part in keys) + ">"
        if node.type == "tuple_type":
            items = node.children_by_field_name("element")
            if not items:
                return "void"
            if len(items) == 1:
                return self.type_of(items[0].children_by_field_name("name")[-1])
            parts = []
            for item in items:
                fields = item.children_by_field_name("name")
                parts.append(self.type_of(fields[-1]) + (" " + identifier(fields[0]) if len(fields) == 2 else ""))
            return "(" + ", ".join(parts) + ")"
        if node.type == "function_type":
            params = require(node, "params")
            args = [self.type_of(item.children_by_field_name("name")[-1])
                    for item in params.children_by_field_name("element")]
            result = self.type_of(require(node, "name"))
            if result != "void":
                return "Func<" + ", ".join([*args, result]) + ">"
            return "Action<" + ", ".join(args) + ">" if args else "Action"
        if node.type in {"opaque_type", "existential_type"}:
            self.note(Unsupported(node, "Resolve the Swift opaque or existential type on Windows"))
            return self.type_of(children(node)[-1])
        if node.type == "user_type":
            pieces = children(node)
            if all(item.type == "type_identifier" for item in pieces):
                return ".".join(PRIMITIVES.get(text(item), identifier(item)) for item in pieces)
            if len(pieces) == 2 and pieces[1].type == "type_arguments":
                base = {"Array": "List", "Set": "HashSet"}.get(text(pieces[0]), identifier(pieces[0]))
                return base + "<" + ", ".join(self.type_of(part) for part in children(pieces[1])) + ">"
        raise Unsupported(node, f"Unsupported Swift type {node.type}")

    def function(self, node, props, outer):
        names = node.children_by_field_name("name")
        is_init = node.type == "init_declaration"
        if is_init and (outer.type_name is None or any(child.type in {"?", "!"} for child in node.children)):
            raise Unsupported(node, "Failable Swift initializer needs an adapter")
        name = outer.type_name if is_init else identifier(names[0])
        body = require(node, "body")
        context = outer.fork()
        statement_node = child_of(body, "statements")
        args = []
        for index, part in enumerate(node.children):
            if part.type != "parameter":
                continue
            fields = part.children_by_field_name("name")
            if len(fields) != 2 or any(child.type in {"inout", "..."} for child in part.children):
                raise Unsupported(part, "Unsupported Swift function parameter")
            local, typ = fields
            declared = identifier(local)
            external = part.child_by_field_name("external_name")
            argument = identifier(external) if external is not None and text(external) != "_" else declared
            context.names[declared] = argument
            argument_type = self.type_of(typ)
            arg = f"{argument_type} {argument}"
            if node.field_name_for_child(index + 2) == "default_value":
                arg += " = " + self.expression(node.children[index + 2], outer, argument_type)
            args.append(arg)
        for item in children(node):
            if item.type not in {"modifiers", "parameter", "throws", "function_body"} and item not in names and item not in node.children_by_field_name("default_value"):
                raise Unsupported(item, f"Unsupported Swift function component {item.type}")
        retval = self.type_of(names[1]) if len(names) == 2 else "void"
        is_async = any(child.type == "async" for child in node.children)
        if is_async:
            self.note(Unsupported(node, "Review Swift actor and cancellation semantics on Windows"))
        if any(child.type == "rethrows" for child in node.children):
            self.note(Unsupported(node, "Review Swift rethrows behavior on Windows"))
        test = outer.test and name.startswith("test") and retval == "void" and not args
        prefix = ["[global::Xunit.Fact]"] if test else []
        returns = "" if is_init else (
            ("async Task " if retval == "void" else f"async Task<{retval}> ") if is_async else retval + " ")
        return [*prefix, f"{props}{returns}{name}({', '.join(args)})", *lines_of_block(
            self.statements(statement_node, context, implicit_return=retval != "void"))]

    def statements(self, node, context, implicit_return=False):
        if node is None:
            return []
        items = children(node)
        if implicit_return and len(items) == 1 and items[0].type not in {
            "control_transfer_statement", "if_statement", "guard_statement", "switch_statement",
        }:
            return ["return " + self.expression(items[0], context) + ";"]
        return self.statement_list(items, context)

    def statement_list(self, items, context):
        body = []
        for index, item in enumerate(items):
            if item.type == "call_expression" and text(children(item)[0]) == "defer":
                closure = child_of(child_of(item, "call_suffix"), "lambda_literal")
                if closure is None:
                    raise Unsupported(item, "Could not read the Swift defer block")
                tail = self.statement_list(items[index + 1:], context.fork())
                cleanup = self.statements(child_of(closure, "statements"), context.fork())
                return body + ["try", *lines_of_block(tail), "finally", *lines_of_block(cleanup)]
            body.extend(self.statement(item, context))
        return body

    def statement(self, node, context):
        kind = node.type
        if kind == "control_transfer_statement":
            keyword = node.children[0].type
            result = node.child_by_field_name("result")
            if keyword not in {"return", "throw", "break", "continue"}:
                raise Unsupported(node, f"Unsupported transfer of control {keyword}")
            return [keyword + (" " + self.expression(result, context) if result else "") + ";"]
        if kind == "property_declaration":
            name, typ, value, _ = self.field_info(node)
            if value is None:
                raise Unsupported(node, "Missing local initializer")
            return [f"{typ or self.literal_type(value) or 'var'} {name} = {self.expression(value, context, typ)};"]
        if kind in {"if_statement", "guard_statement"}:
            inner = context if kind == "guard_statement" else context.fork()
            condition, bindings = self.conditions(node, inner)
            blocks = [item for item in children(node) if item.type == "statements"]
            if kind == "guard_statement":
                failure = self.statements(blocks[0] if blocks else None, context.fork())
                if bindings:
                    context.names.update(bindings)
                return [f"if (!({condition}))", *lines_of_block(failure)]
            inner.names.update(bindings)
            result = [f"if ({condition})", *lines_of_block(self.statements(blocks[0] if blocks else None, inner))]
            alternative = child_of(node, "if_statement")
            if alternative:
                result += ["else", *lines_of_block(self.statement(alternative, context.fork()))]
            elif len(blocks) > 1:
                result += ["else", *lines_of_block(self.statements(blocks[1], context.fork()))]
            return result
        if kind == "assignment":
            dest, result = require(node, "target"), require(node, "result")
            operator = node.text[dest.end_byte - node.start_byte:result.start_byte - node.start_byte].decode().strip()
            if operator not in {"=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^="}:
                raise Unsupported(node, f"Unsupported assignment {operator}")
            return [f"{self.expression(dest, context)} {operator} {self.expression(result, context)};"]
        if kind == "for_statement":
            item = require(node, "item")
            name = identifier(require(item, "bound_identifier"))
            if any(text(part) == "where" for part in node.children):
                raise Unsupported(node, "Swift for-where needs an adapter")
            collection = self.expression(require(node, "collection"), context)
            return [f"foreach (var {name} in {collection})",
                    *lines_of_block(self.statements(child_of(node, "statements"), context.fork()))]
        if kind == "while_statement":
            inner = context.fork()
            condition, bindings = self.conditions(node, inner)
            inner.names.update(bindings)
            return [f"while ({condition})", *lines_of_block(self.statements(child_of(node, "statements"), inner))]
        if kind == "function_declaration":
            return self.function(node, "", context)
        return [self.expression(node, context) + ";"]

    def conditions(self, node, inner):
        conditions = node.children_by_field_name("condition")
        bound = node.children_by_field_name("bound_identifier")
        emitted = []
        bindings = {}
        index = 0
        scope = inner.fork()
        while index < len(conditions):
            part = conditions[index]
            index += 1
            if part.type != "value_binding_pattern":
                emitted.append(self.expression(part, scope))
                continue
            if len(bound) != 1 or bindings or text(part) != "let":
                raise Unsupported(part, "Multiple or mutable optional bindings need an adapter")
            name = identifier(bound[0])
            self.local_index += 1
            local = f"__swiftOptional{self.local_index}"
            after = [item for item in node.children if item.start_byte >= bound[0].end_byte]
            value = scope.names.get(name, name)
            if after and after[0].type == "=":
                value = self.expression(conditions[index], scope)
                index += 1
            emitted.append(f"({value} is {{ }} {local})")
            bindings[name] = local
            scope.names.update(bindings)
        if not emitted:
            raise Unsupported(node, "No supported Swift condition")
        return " && ".join(emitted), bindings

    def literal_type(self, node):
        if node is None:
            return ""
        if node.type in STRING_KINDS:
            return "string"
        if node.type == "prefix_expression" and node.children[0].type in {"+", "-"}:
            return self.literal_type(require(node, "target"))
        return {"integer_literal": "long", "hex_literal": "long", "bin_literal": "long",
                "oct_literal": "long", "real_literal": "double", "boolean_literal": "bool"}.get(node.type, "")

    def expression(self, node, context, target_type=""):
        kind = node.type
        source = text(node)
        if kind in STRING_KINDS:
            return self.string(node, context)
        if kind in {"integer_literal", "hex_literal", "bin_literal", "oct_literal", "real_literal", "boolean_literal"}:
            if kind == "oct_literal":
                return str(int(source[2:].replace("_", ""), 8))
            if kind == "real_literal" and source.lower().startswith("0x"):
                raise Unsupported(node, "Hexadecimal floating-point literal needs conversion")
            return source + ("f" if kind == "real_literal" and target_type == "float" else "")
        if kind == "nil_literal":
            return "null"
        if kind in {"simple_identifier", "type_identifier"}:
            if re.fullmatch(r"\$[0-9]+", source) and source in context.names:
                return context.names[source]
            name = identifier(node)
            return context.names.get(name, name)
        if kind == "self_expression" and source == "self":
            return "this"
        if kind in {"try_expression", "directly_assignable_expression"}:
            if kind == "try_expression" and text(children(node)[0]) != "try":
                raise Unsupported(node, "Conditional or forced try needs an exception adapter")
            return self.expression(children(node)[-1], context, target_type)
        if kind == "await_expression":
            return "await " + self.expression(require(node, "expr"), context)
        if kind == "prefix_expression":
            target = require(node, "target")
            operator = node.text[:target.start_byte - node.start_byte].decode().strip()
            if operator in {"!", "-", "+", "~"}:
                return "(" + operator + self.expression(target, context, target_type) + ")"
            if operator == "." and target_type and re.fullmatch(r"[A-Za-z_]\w*(\.[A-Za-z_]\w*)*\??", target_type):
                return target_type.removesuffix("?") + "." + identifier(target)
            raise Unsupported(node, "Contextual enum case or unsupported prefix expression")
        if kind == "tuple_expression":
            items = []
            label = ""
            for index, value in enumerate(node.children):
                field_name = node.field_name_for_child(index)
                if field_name == "name":
                    label = identifier(value) + ": "
                elif field_name == "value":
                    items.append(label + self.expression(value, context))
                    label = ""
            if not items:
                raise Unsupported(node, "Empty Swift tuple expression")
            return "(" + ", ".join(items) + ")"
        if kind == "ternary_expression":
            parts = [self.expression(require(node, key), context, target_type)
                     for key in ("condition", "if_true", "if_false")]
            return f"({parts[0]} ? {parts[1]} : {parts[2]})"
        if kind == "navigation_expression":
            target, suffix = require(node, "target"), require(node, "suffix")
            member = identifier(require(suffix, "suffix"))
            operator = node.text[target.end_byte - node.start_byte:suffix.start_byte - node.start_byte].decode()
            if operator not in {"", "?"}:
                raise Unsupported(node, "Unsupported optional access")
            return self.expression(target, context) + operator + "." + member
        if kind == "call_expression":
            return self.call(node, context)
        if kind == "lambda_literal":
            return self.lambda_expression(node, context)
        if kind == "array_literal":
            items = [self.expression(item, context) for item in node.children_by_field_name("element")]
            content = ", ".join(items)
            if target_type.startswith("List<"):
                return f"new {target_type.removesuffix('?')} {{ {content} }}"
            if items:
                return "new[] { " + content + " }"
            raise Unsupported(node, "Empty collection needs its Swift element type")
        if kind == "dictionary_literal" and target_type.startswith("Dictionary<"):
            pairs = zip(node.children_by_field_name("key"), node.children_by_field_name("value"))
            content = ", ".join(f"[{self.expression(key, context)}] = {self.expression(value, context)}" for key, value in pairs)
            return f"new {target_type.removesuffix('?')} {{ {content} }}"
        if self.binary_operator(node):
            return self.binary_expression(node, context, target_type)
        raise Unsupported(node, f"Unsupported Swift expression {kind}")

    def binary_operator(self, node):
        if node.type == "nil_coalescing_expression":
            return "??", require(node, "value"), require(node, "if_nil")
        left, right = node.child_by_field_name("lhs"), node.child_by_field_name("rhs")
        if left is not None and right is not None:
            op = node.text[left.end_byte - node.start_byte:right.start_byte - node.start_byte].decode().strip()
            if op in PRECEDENCE:
                return op, left, right
        return None

    def binary_expression(self, node, context, target_type):
        # Tree-sitter can group mixed operators differently from the Swift
        # compiler. Preserve explicit parentheses and reapply Swift precedence.
        values = []
        operators = []

        def reduce_last():
            right, left = values.pop(), values.pop()
            values.append(f"({left} {operators.pop()} {right})")

        def visit(item):
            binary = self.binary_operator(item)
            if binary is None:
                values.append(self.expression(item, context, target_type))
                return
            operator, left, right = binary
            visit(left)
            precedence = PRECEDENCE[operator]
            while operators and PRECEDENCE[operators[-1]] >= precedence + (operator == "??"):
                reduce_last()
            operators.append(operator)
            visit(right)

        visit(node)
        while operators:
            reduce_last()
        return values[0]

    def lambda_expression(self, node, outer):
        if child_of(node, "capture_list") is not None:
            raise Unsupported(node, "Swift capture modes need a lifetime adapter")
        statement_node = child_of(node, "statements")
        if statement_node is None:
            raise Unsupported(node, "Empty Swift closure needs its delegate type")
        context = outer.fork()
        signature = child_of(node, "lambda_function_type")
        if signature:
            params = child_of(signature, "lambda_function_type_parameters")
            args = [identifier(require(item, "name")) for item in children(params)] if params else []
            if params and any(len(children(item)) != 1 for item in children(params)):
                raise Unsupported(signature, "Explicit closure typing needs a delegate adapter")
        else:
            tokens = [int(value) for value in re.findall(r"(?<!\w)\$(\d+)\b", text(statement_node))]
            if tokens and max(tokens) >= 16:
                raise Unsupported(node, "Closure has too many implicit parameters")
            self.local_index += 1
            args = [f"__swiftArg{self.local_index}_{index}" for index in range(max(tokens, default=-1) + 1)]
            context.names.update({f"${index}": value for index, value in enumerate(args)})
        if len(children(statement_node)) == 1 and children(statement_node)[0].type not in {
            "assignment", "control_transfer_statement", "if_statement", "guard_statement",
        }:
            return "(" + ", ".join(args) + ") => " + self.expression(children(statement_node)[0], context)
        return "(" + ", ".join(args) + ") => { " + " ".join(self.statements(statement_node, context)) + " }"

    def call(self, node, context):
        parts = children(node)
        if len(parts) != 2 or parts[1].type != "call_suffix":
            raise Unsupported(node, "Unsupported Swift call, subscript, or trailing closure")
        suffix = children(parts[1])
        if len(suffix) not in {1, 2}:
            raise Unsupported(node, "Unsupported Swift call, subscript, or trailing closure")
        target_node = parts[0]
        target = self.expression(target_node, context)
        values = []
        if suffix[0].type == "value_arguments":
            values = [(item.child_by_field_name("name"), self.expression(require(item, "value"), context))
                      for item in children(suffix[0])]
            if suffix[0].children[0].type == "[" and len(suffix) == 1 and all(label is None for label, _ in values):
                self.note(Unsupported(node, "Review index type and missing-key behavior on Windows"))
                return target + "[" + ", ".join(value for _, value in values) + "]"
            suffix = suffix[1:]
        if suffix:
            if len(suffix) != 1 or suffix[0].type != "lambda_literal":
                raise Unsupported(node, "Unsupported Swift trailing closure")
            values.append((None, self.expression(suffix[0], context)))
        if target.startswith("XCT"):
            return self.assertion(node, target, values)
        if target in MATH:
            target = "Math." + MATH[target]
        elif target in {"Date", "UUID"} and not values:
            return "DateTimeOffset.UtcNow" if target == "Date" else "Guid.NewGuid()"
        elif target in PRIMITIVES and len(values) == 1 and values[0][0] is None:
            cast = PRIMITIVES[target]
            if cast in {"bool", "string", "void", "Guid", "DateTimeOffset", "Uri"}:
                raise Unsupported(node, f"Swift {target} conversion needs an adapter")
            return f"checked(({cast})({values[0][1]}))"
        elif target_node.type in {"simple_identifier", "navigation_expression"} and all(
                piece and piece[0].isupper() for piece in target.split(".")):
            target = "new " + target
        args = [f"{identifier(children(label)[0])}: {value}" if label is not None else value for label, value in values]
        return target + "(" + ", ".join(args) + ")"

    def assertion(self, node, name, values):
        args = [value for _, value in values]
        if name == "XCTUnwrap" and len(args) == 1:
            return f'({args[0]} ?? throw new global::Xunit.Sdk.XunitException("Expected a value."))'
        if name == "XCTAssertEqual" and len(args) in {2, 3}:
            if len(args) == 3 and (values[2][0] is None or text(values[2][0]) != "accuracy"):
                raise Unsupported(node, f"Unsupported XCTest assertion overload {name}")
            self.local_index += 1
            actual, expected = f"__swiftActual{self.local_index}", f"__swiftExpected{self.local_index}"
            tolerance = ", " + args[2] if len(args) == 3 else ""
            # Keep evaluation order even though xUnit reverses the arguments.
            return f"((Action)(() => {{ var {actual} = {args[0]}; var {expected} = {args[1]}; global::Xunit.Assert.Equal({expected}, {actual}{tolerance}); }}))()"
        available = {"XCTAssertTrue": "True", "XCTAssertFalse": "False", "XCTAssertNil": "Null", "XCTAssertNotNil": "NotNull"}
        if name in available and len(args) == 1:
            return f"global::Xunit.Assert.{available[name]}({args[0]})"
        predicates = {"XCTAssertTrue": ("True", ""), "XCTAssertFalse": ("False", ""),
                      "XCTAssertNil": ("True", " is null"), "XCTAssertNotNil": ("True", " is not null")}
        if name in predicates and len(args) == 2:
            method, trailer = predicates[name]
            return f"global::Xunit.Assert.{method}(({args[0]}){trailer}, {args[1]})"
        raise Unsupported(node, f"Unsupported XCTest assertion overload {name}")

    def string(self, node, context):
        source = text(node).replace("\r\n", "\n")
        match = re.match(r'(#*)("""|")', source)
        pounds, quotes = match.groups()
        delimiter = quotes + pounds
        body = source[match.end():-len(delimiter)]
        if quotes == '"""':
            start, _, rest = body.partition("\n")
            content, _, indent = rest.rpartition("\n")
            if start.strip() or indent.strip() or not rest:
                raise Unsupported(node, "Unexpected Swift multiline closing delimiter")
            body = "\n".join(line[len(indent):] if line.startswith(indent) else line
                             for line in content.split("\n"))
        marker = "\\" + pounds + "("
        if marker not in body:
            return csharp_string(swift_escapes(body, pounds, node))
        if quotes != '"' or pounds:
            raise Unsupported(node, "Swift raw or multiline interpolation needs an adapter")
        pieces = []
        for item in children(node):
            if item.type == "interpolated_expression":
                fields = item.children_by_field_name("value")
                if len(fields) != 1:
                    raise Unsupported(item, "Formatted Swift interpolation needs an adapter")
                pieces.append("{(" + self.expression(fields[0], context) + ")}")
            else:
                literal = csharp_string(swift_escapes(text(item), "", item))[1:-1]
                pieces.append(literal.replace("{", "{{").replace("}", "}}"))
        return '$"' + "".join(pieces) + '"'
