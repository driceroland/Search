// Generated from Sources/DevToolsFull/DeveloperNetworkToolbar.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperNetworkToolbar
{
    public enum Item
    {
        keepLog,
        disableCache,
        conditions,
        files,
    }

    public static List<Item> shown(double width, string conditionLabel)
    {
        var spacing = DeveloperToolsStyle.controlSpacing;
        var @fixed = ((((DeveloperToolsStyle.gutter * 2) + (DeveloperToolsStyle.controlHeight * 5)) + (spacing * 5)) + 5);
        var overflow = (DeveloperToolsStyle.controlHeight + spacing);
        var all = Item.allCases;
        if ((all.reduce(@fixed, (__swiftArg1_0, __swiftArg1_1) => (__swiftArg1_0 + __swiftArg1_1.width)(conditionLabel: conditionLabel)) <= width))
        {
            return all;
        }
        List<Item> shown = new List<Item> {  };
        var used = (@fixed + overflow);
        foreach (var item in all)
        {
            var next = item.width(conditionLabel: conditionLabel);
            if (!(((used + next) <= width)))
            {
                break;
            }
            shown.append(item);
            used += next;
        }
        return shown;
    }

    public static readonly double compactFilterWidth = 420;

    public static bool chipsShareFilterRow(double width)
    {
        return (width >= 1_000);
    }
}
