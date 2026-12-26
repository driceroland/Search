// Generated from Sources/DevToolsFull/DeveloperCommandMenu.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperCommandMenuMode
{
    files,
    commands,
    snippets,
    line,
    symbols,
    help,
}

internal static class DeveloperCommandMenuModeRawValues
{
    public static string RawValue(DeveloperCommandMenuMode value) => value switch
    {
        DeveloperCommandMenuMode.files => "",
        DeveloperCommandMenuMode.commands => ">",
        DeveloperCommandMenuMode.snippets => "!",
        DeveloperCommandMenuMode.line => ":",
        DeveloperCommandMenuMode.symbols => "@",
        DeveloperCommandMenuMode.help => "?",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperCommandItem(string title, string category, string detail, string shortcut, bool keepsOpen, bool inert, Action run)
{
    public string title { get; init; } = title;
    public Action run { get; init; } = run;
    public string id
    {
        get
        {
            return ((category + "\n") + title);
        }
    }
}

internal static class DeveloperCommandMenu
{
    public static void run(DeveloperCommandMenuState menu, DeveloperToolsContext @in)
    {
        var rows = items(@for: menu.query, @in: @in);
        if (!(rows.indices.contains(menu.selection)))
        {
            return;
        }
        run(rows[menu.selection], @in: @in);
    }

    public static void run(DeveloperCommandItem item, DeveloperToolsContext @in)
    {
        if (!((!item.inert)))
        {
            return;
        }
        if ((!item.keepsOpen))
        {
            @in.shell.commandMenu = null;
        }
        item.run();
    }
}

internal record struct DeveloperCommandMenuView(DeveloperToolsContext context) : View
{
    public DeveloperToolsContext context { get; init; } = context;
    public DeveloperToolsShell shell;

    private bool focused;
}
