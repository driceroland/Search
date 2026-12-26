// Generated from Tests/SearchTests/AddressDeleteLineTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AddressDeleteLineTests
{
    private Browser browser;

    private AddressField.Coordinator coordinator;

    private void typeWithEnding()
    {
        browser.typing.ending = "gle.com";
        editor.@string = "google.com";
        editor.setSelectedRange(new NSRange(location: 3, length: 7));
        field.stringValue = editor.@string;
    }

    private void press(Selector command)
    {
        if ((!coordinator.control)(field, textView: editor, doCommandBy: command))
        {
            editor.doCommand(by: command);
        }
        field.stringValue = editor.@string;
        coordinator.controlTextDidChange(new Notification(name: NSControl.textDidChangeNotification, @object: field));
    }
}
