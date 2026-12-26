// Generated from Sources/DevToolsFull/DeveloperDrawer.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperDrawerTools
{
    private static Dictionary<DeveloperDrawerTool, Func<DeveloperToolsSession, AnyView>> builders = new Dictionary<DeveloperDrawerTool, Func<DeveloperToolsSession, AnyView>> {  };

    public static void register(DeveloperDrawerTool tool, Func<DeveloperToolsSession, AnyView> build)
    {
        builders[tool] = build;
    }

    public static AnyView? view(DeveloperDrawerTool tool, DeveloperToolsSession @for)
    {
        return builders[tool](@for);
    }
}

internal record struct DeveloperDrawerView(bool extensionPanelShown, Func<DeveloperPanel, AnyView> panel) : View
{
    public bool extensionPanelShown { get; init; } = extensionPanelShown;
    public Func<DeveloperPanel, AnyView> panel { get; init; } = panel;
    public DeveloperToolsSession session;

    public DeveloperToolsShell shell;
}

internal struct DeveloperNetworkConditionsView : View
{
    public DeveloperNetworkConditionsView() { }

    public DeveloperToolsSession session;

    public DeveloperNetworkTools tools;

    private string draft = "";

    public static readonly List<(string name, string agent)> presets = new List<(string name, string agent)> { ("Chrome — Mac", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"), ("Chrome — Windows", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"), ("Chrome — Android Mobile", "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"), ("Safari — iPhone", "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"), ("Safari — iPad", "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"), ("Firefox — Mac", "Mozilla/5.0 (Macintosh; Intel Mac OS X 14.7; rv:132.0) Gecko/20100101 Firefox/132.0"), ("Firefox — Windows", "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:132.0) Gecko/20100101 Firefox/132.0"), ("Googlebot", "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)") };
}
