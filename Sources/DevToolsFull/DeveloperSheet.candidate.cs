// Generated from Sources/DevToolsFull/DeveloperSheet.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperSheets : ObservableObject
{
    public record struct Front(Guid id, AnyView content, Action close)
    {
        public Guid id { get; init; } = id;
        public AnyView content { get; init; } = content;
        public Action close { get; init; } = close;
    }

    public Front? front;

    public (CGSize card, CGSize room)? drawn;

    public void present(Guid id, AnyView content, Action close)
    {
        front = new Front(id: id, content: content, close: close);
    }

    public void withdraw(Guid id)
    {
        if ((front?.id == id))
        {
            front = null;
        }
    }

    public void closeFront()
    {
        front?.close();
    }
}

internal struct DeveloperDismissAction
{
    public void callAsFunction()
    {
        close();
    }
}

internal struct DeveloperSheetLayer : View
{
    public DeveloperSheetLayer() { }

    private bool here
    {
        get
        {
            return (tools.session != null);
        }
    }
}
