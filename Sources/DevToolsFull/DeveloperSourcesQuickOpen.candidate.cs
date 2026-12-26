// Generated from Sources/DevToolsFull/DeveloperSourcesQuickOpen.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct SourceSymbol(string name, long offset);

internal static class SourceOutline
{
    private static List<SourceSymbol> css(UnsafeBufferPointer<ushort> u)
    {
        return cssRange(u, 0, u.count);
    }
}

internal record struct QuickOpenFile(string id, string name, string detail);

internal sealed class SourceQuickOpenView : NSView, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate
{
    private record struct Row(string title, string detail, Action perform);

    private List<Row> rows = new List<Row> {  };

    private NSLayoutConstraint heightConstraint;

    public Func<long> currentLine = () => 1;

    public Func<long> lineCount = () => 1;

    public long numberOfRows(NSTableView @in)
    {
        return rows.count;
    }

    public void controlTextDidChange(Notification notification)
    {
        refresh();
    }

    private void clicked()
    {
        choose(table.clickedRow);
    }

    public void choose(long row)
    {
        if (!((row >= 0) && (row < rows.count)))
        {
            return;
        }
        var perform = rows[row].perform;
        close();
        perform();
    }
}
