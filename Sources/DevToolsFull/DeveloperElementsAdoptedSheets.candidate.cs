// Generated from Sources/DevToolsFull/DeveloperElementsAdoptedSheets.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

partial class DeveloperToolsSession
{
    private static readonly string adoptedSheetsScript = "function(index, text) {\n    const sheets = Array.from(this.adoptedStyleSheets ?? []).slice(0, 100);\n    if (text != null && sheets[index])\n        sheets[index].replaceSync(text);\n    let remaining = 256 * 1024;\n    return sheets.map((sheet) => {\n        try {\n            const rules = [];\n            if (sheet.cssRules.length > 500)\n                return null;\n            for (const rule of sheet.cssRules) {\n                const css = rule.cssText;\n                remaining -= css.length;\n                if (remaining < 0)\n                    return null;\n                rules.push(css);\n            }\n            return rules;\n        } catch {\n            return null;\n        }\n    });\n}";

    public static readonly string mathStepsScript = "function(property, steps) {\n    if (this.nodeType !== 1 || !this.parentNode)\n        return null;\n    const view = this.ownerDocument.defaultView;\n    const computed = view.getComputedStyle(this);\n    const probe = this.ownerDocument.createElement(\"div\");\n    probe.style.setProperty(\"visibility\", \"hidden\", \"important\");\n    probe.style.setProperty(\"pointer-events\", \"none\", \"important\");\n    for (const name of [\"font\", \"font-size\", \"line-height\", \"writing-mode\", \"direction\"])\n        probe.style.setProperty(name, computed.getPropertyValue(name), \"important\");\n    for (const name of Array.from(computed).filter((name) => name.startsWith(\"--\")).slice(0, 64))\n        probe.style.setProperty(name, computed.getPropertyValue(name));\n    try {\n        this.after(probe);\n        return steps.slice(0, 40).map((step) => {\n            const value = `calc(${step})`;\n            if (value.length > 4096 || !view.CSS.supports(property, value))\n                return null;\n            probe.style.setProperty(property, value, \"important\");\n            return view.getComputedStyle(probe).getPropertyValue(property).trim() || null;\n        });\n    } finally {\n        probe.remove();\n    }\n}";
}

private record struct DeveloperElementInspectionError(string? message) : LocalizedError
{
    public string? message { get; init; } = message;
    public string? errorDescription
    {
        get
        {
            return (message ?? "The page refused the Elements operation.");
        }
    }
}

internal record struct DeveloperAdoptedSheetRow(DeveloperDOMTreeModel.Row row, string line, bool selected, bool wraps, double width, Action toggle, Action select) : View
{
    public DeveloperDOMTreeModel.Row row { get; init; } = row;
    public string line { get; init; } = line;
    public bool selected { get; init; } = selected;
    public bool wraps { get; init; } = wraps;
    public double width { get; init; } = width;
    public Action toggle { get; init; } = toggle;
    public Action select { get; init; } = select;
    private bool hovering = false;

    private double height
    {
        get
        {
            return DeveloperDOMTreeView.rowHeight;
        }
    }
}

internal record struct DeveloperAdoptedSheetPane(DeveloperDOMTreeModel.AdoptedSheet sheet) : View
{
    public DeveloperDOMTreeModel.AdoptedSheet sheet { get; init; } = sheet;
    public DeveloperToolsSession session;

    public DeveloperElementsState elements;

    private List<string> drafts = new List<string> {  };

    private Task<void, Never>? writing;
}
