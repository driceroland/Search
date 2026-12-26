// Generated from Sources/DevToolsFull/DeveloperNetworkResponseView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperResponseSourceView : View
{
    private SourceDocument document;

    private readonly SourceEditorActions actions;

    public DeveloperResponseSourceView(string text, string url, string? mimeType, Action<string> evaluate)
    {
        _document = new StateObject(wrappedValue: new SourceDocument(text: text, url: url, type: Self.resourceType(mimeType: mimeType)));
        var actions = new SourceEditorActions();
        actions.evaluate = evaluate;
        actions.canPrettyPrint = true;
        actions.canSetBreakpoints = false;
        this.actions = actions;
    }

    public static string resourceType(string? mimeType)
    {
        var mime = (mimeType?.lowercased() ?? "");
        if ((mime.contains("javascript") || mime.contains("ecmascript")))
        {
            return "Script";
        }
        if (mime.contains("css"))
        {
            return "Stylesheet";
        }
        if (((mime.contains("html") || mime.contains("xml")) || mime.contains("svg")))
        {
            return "Document";
        }
        return "";
    }

    private SourceEditorActions currentActions
    {
        get
        {
            var document = document;
            actions.isPretty = document.pretty;
            actions.canPrettyPrint = document.language.canPrettyPrint;
            actions.togglePretty = () => document.togglePretty();
            return actions;
        }
    }
}
