// Generated from Tests/SearchTests/PictureMenuTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PictureMenuTests
{
    private NSMenu menu(List<string> ids)
    {
        var menu = new NSMenu();
        foreach (var id in ids)
        {
            var item = new NSMenuItem(title: id, action: null, keyEquivalent: "");
            item.identifier = new NSUserInterfaceItemIdentifier(id);
            menu.addItem(item);
        }
        return menu;
    }

    private List<NSMenuItem> own(Uri url)
    {
        return new[] { "Open Image in New Tab", "Copy Image", "Download Image", "Copy Image Address" }.map((__swiftArg1_0) => new NSMenuItem(title: __swiftArg1_0, action: null, keyEquivalent: ""));
    }

    private List<string> withAddress
    {
        get
        {
            return new[] { "WKMenuItemIdentifierOpenImageInNewWindow", "WKMenuItemIdentifierDownloadImage", "WKMenuItemIdentifierCopyImage", "Copy Image Address", "WKMenuItemIdentifierShareMenu" };
        }
    }
}
