// Generated from Sources/Search/TypedPassword.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct TypedPasswordBox(long tag, Action submit) : View
{
    public string password;

    public bool shown = false;

    public void toggle()
    {
        shown.toggle();
        if ((!shown))
        {
            focus.wrappedValue = tag;
        }
    }
}

internal record struct ClearPassword(Action submit) : NSViewRepresentable
{
    public string text;

    public Coordinator makeCoordinator()
    {
        return new Coordinator(this);
    }

    public void updateNSView(NSTextField field, Context context)
    {
        context.coordinator.parent = this;
        if ((!field.stringValue.unicodeScalars.elementsEqual)(text.unicodeScalars))
        {
            field.stringValue = text;
        }
    }

    public sealed class Coordinator : NSObject, NSTextFieldDelegate
    {
        public ClearPassword parent;

        public Coordinator(ClearPassword parent)
        {
            this.parent = parent;
        }
    }
}
