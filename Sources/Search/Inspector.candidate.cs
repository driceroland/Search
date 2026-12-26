// Generated from Sources/Search/Inspector.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public void toggleInspector()
    {
        if (DevToolsPackages.shared.take("devtools", @in: this))
        {
            return;
        }
        toggleWebInspector();
    }

    public void showConsole()
    {
        if (DevToolsPackages.shared.take("console", @in: this))
        {
            return;
        }
        showWebConsole();
    }

    public void inspectElement()
    {
        if (DevToolsPackages.shared.take("pick", @in: this))
        {
            return;
        }
        inspectWebElement();
    }

    private static void send(NSObject inspector, string name)
    {
        var selector = new NSSelectorFromString(name);
        if (!(inspector.responds(to: selector)))
        {
            return;
        }
        inspector.perform(selector);
    }

    public static bool webInspectorOpen(WKWebView on)
    {
        return (inspector(of: on).map((__swiftArg5_0) => asks(__swiftArg5_0, "isVisible")) ?? false);
    }

    public static void coatOpenInspectors()
    {
        foreach (var browser in Browsers.all)
        {
            browser.coatInspectors();
        }
    }

    private static bool touched = false;

    private static readonly string clearScript = "(function(){\n  if (!document.documentElement) return \"wait\";\n  var node = document.getElementById(\"search-inspector-skin\");\n  if (node) node.remove();\n  return \"ok\";\n})()";

    private static readonly string skin = ":root {\n  --search-accent: #0b57d0;\n  --search-on-accent: #fff;\n  --search-tab: #f1f3f4;\n  --search-line: #dadce0;\n  --search-muted: #5f6368;\n  --search-title: #202124;\n  --search-hover: rgba(32, 33, 36, 0.06);\n  --search-page: #fff;\n  --search-panel: #f8f9fa;\n  --search-input: #fff;\n}\n@media (prefers-color-scheme: dark) {\n  :root, body {\n    --search-accent: #a8c7fa;\n    --search-on-accent: #062e6f;\n    --search-tab: #262626;\n    --search-line: #444746;\n    --search-muted: #9aa0a6;\n    --search-title: #e8eaed;\n    --search-hover: rgba(255, 255, 255, 0.06);\n    --search-page: #1f1f1f;\n    --search-panel: #262626;\n    --search-input: #1f1f1f;\n    --foreground-lightness: 100% !important;\n    --text-color: #e3e3e3 !important;\n    --text-color-active: #fff !important;\n    --text-color-secondary: #c4c7c5 !important;\n    --text-color-tertiary: #8e918f !important;\n    --text-color-quaternary: #5e615f !important;\n    --separator-color: #444746 !important;\n    --background-color: #1f1f1f !important;\n    --background-color-content: #1f1f1f !important;\n    --background-color-secondary: #262626 !important;\n    --background-color-tertiary: #313131 !important;\n    --background-color-intermediate: #262626 !important;\n    --background-color-selected: #004a77 !important;\n    --panel-background-color: #262626 !important;\n    --panel-background-color-light: #2a2a2a !important;\n    --link-text-color: #a8c7fa !important;\n    --selected-foreground-color: #c2e7ff !important;\n    --selected-background-color: #004a77 !important;\n    --selected-background-color-unfocused: #004a77 !important;\n    --selected-background-color-active: #005a92 !important;\n    --selected-background-color-hover: rgba(168, 199, 250, 0.24) !important;\n    --glyph-color: #c4c7c5 !important;\n    --glyph-color-active: #a8c7fa !important;\n    --glyph-color-disabled: rgba(196, 199, 197, 0.38) !important;\n    --border-color: #444746 !important;\n    --border-color-secondary: #333 !important;\n    --button-background-color: #313131 !important;\n    --button-background-color-hover: #3c4043 !important;\n    --button-background-color-pressed: #444746 !important;\n    --syntax-highlight-number-color: #b5cea8 !important;\n    --syntax-highlight-bigint-color: #b5cea8 !important;\n    --syntax-highlight-boolean-color: #9cdcfe !important;\n    --syntax-highlight-string-color: #ce9178 !important;\n    --syntax-highlight-link-color: #a8c7fa !important;\n    --syntax-highlight-regexp-color: #d16969 !important;\n    --syntax-highlight-symbol-color: #4ec9b0 !important;\n    --syntax-highlight-comment-color: #6a9955 !important;\n    --console-secondary-text-color: #9aa0a6 !important;\n    --error-text-color: #f2b8b5 !important;\n    --popover-background-color: #262626 !important;\n    --popover-border-color: #444746 !important;\n    --overlay-background: #262626 !important;\n  }\n}\n@media (prefers-color-scheme: light) {\n  :root, body {\n    --text-color: #202124 !important;\n    --text-color-active: #202124 !important;\n    --text-color-secondary: #5f6368 !important;\n    --text-color-tertiary: #80868b !important;\n    --text-color-quaternary: #bdc1c6 !important;\n    --separator-color: #dadce0 !important;\n    --background-color: #fff !important;\n    --background-color-content: #fff !important;\n    --background-color-secondary: #f8f9fa !important;\n    --background-color-tertiary: #f1f3f4 !important;\n    --background-color-intermediate: #f8f9fa !important;\n    --background-color-selected: #d3e3fd !important;\n    --panel-background-color: #f8f9fa !important;\n    --panel-background-color-light: #fff !important;\n    --link-text-color: #0b57d0 !important;\n    --selected-foreground-color: #041e49 !important;\n    --selected-background-color: #d3e3fd !important;\n    --selected-background-color-unfocused: #d3e3fd !important;\n    --selected-background-color-active: #a8c7fa !important;\n    --selected-background-color-hover: rgba(11, 87, 208, 0.12) !important;\n    --glyph-color: #444746 !important;\n    --glyph-color-active: #0b57d0 !important;\n    --border-color: #dadce0 !important;\n    --border-color-secondary: #e8eaed !important;\n    --button-background-color: #fff !important;\n    --button-background-color-hover: #f1f3f4 !important;\n    --button-background-color-pressed: #e8eaed !important;\n    --syntax-highlight-number-color: #098658 !important;\n    --syntax-highlight-bigint-color: #098658 !important;\n    --syntax-highlight-boolean-color: #0451a5 !important;\n    --syntax-highlight-string-color: #a31515 !important;\n    --syntax-highlight-link-color: #0b57d0 !important;\n    --syntax-highlight-regexp-color: #811f3f !important;\n    --syntax-highlight-symbol-color: #0070c1 !important;\n    --syntax-highlight-comment-color: #008000 !important;\n    --console-secondary-text-color: #5f6368 !important;\n    --popover-background-color: #fff !important;\n    --popover-border-color: #dadce0 !important;\n  }\n}\n\nhtml, body, #main, #content, #tab-browser {\n  background-color: var(--search-page) !important;\n  color: var(--search-title) !important;\n}\nbody { font-size: 12px !important; }\n.cm-s-default, .syntax-highlighted, .spreadsheet-css-declaration { font-size: 11px !important; }\n\nbody.mac-platform .tab-bar, .tab-bar {\n  --tab-bar-background: var(--search-tab);\n  --tab-item-background: transparent;\n  --tab-item-medium-border-color: transparent;\n  --tab-item-light-border-color: transparent;\n  --tab-item-dark-border-color: transparent;\n  --tab-item-border-color: transparent;\n  --tab-item-medium-border-style: none;\n  background: var(--search-tab) !important;\n  border-bottom: 1px solid var(--search-line) !important;\n  height: 28px !important;\n}\n.tab-bar > .border { display: none !important; }\n.tab-bar > .tabs {\n  flex-wrap: nowrap !important;\n  justify-content: flex-start !important;\n  align-items: stretch !important;\n}\n.tab-bar > .tabs > .item {\n  flex: 0 0 auto !important;\n  border: none !important;\n  background: transparent !important;\n  color: var(--search-muted) !important;\n  font-size: 12px !important;\n  font-weight: 500 !important;\n  padding: 0 12px !important;\n  box-shadow: none !important;\n}\nbody.mac-platform .tab-bar > .tabs > .item:not(.disabled).selected,\n.tab-bar > .tabs > .item.selected {\n  --tab-item-background: transparent;\n  background: transparent !important;\n  color: var(--search-title) !important;\n  box-shadow: inset 0 -2px 0 var(--search-accent) !important;\n}\n.tab-bar > .tabs > .item:not(.selected):hover {\n  --tab-item-background: transparent;\n  background: var(--search-hover) !important;\n  color: var(--search-title) !important;\n}\n\n.sidebar { background-color: var(--search-panel) !important; }\n.navigation-bar, .quick-console, #console-prompt, .console-drawer > .navigation-bar {\n  background-color: var(--search-tab) !important;\n  border-color: var(--search-line) !important;\n}\n.spreadsheet-css-declaration {\n  background: var(--search-page) !important;\n  border-bottom-color: var(--search-line) !important;\n}\n.details-section > .header {\n  font-size: 11px !important;\n  font-weight: 600 !important;\n  color: var(--search-muted) !important;\n}\n.tree-outline.dom li.selected .selection-area {\n  background-color: var(--selected-background-color) !important;\n}\n.tree-outline.dom li.selected, .tree-outline.dom li.selected * {\n  color: var(--selected-foreground-color) !important;\n}\n.navigation-bar .item.radio.button.text-only.selected,\n.options-container > .toggle.selected {\n  color: var(--search-on-accent) !important;\n}\n.navigation-bar .item.radio.button.text-only.selected::before,\n.options-container > .toggle.selected::before {\n  background-color: var(--search-accent) !important;\n  opacity: 1 !important;\n}\ninput, input[type=\"search\"], textarea {\n  background-color: var(--search-input) !important;\n  color: var(--search-title) !important;\n  border-color: var(--search-line) !important;\n}";
}
