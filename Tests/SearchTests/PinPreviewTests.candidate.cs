// Generated from Tests/SearchTests/PinPreviewTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PinPreviewTests
{
    [global::Xunit.Fact]
    public void testUnreadFromTitles()
    {
        ((Action)(() => { var __swiftActual1 = Glance.unread(title: "Inbox (3) - someone@example.com - Gmail", host: "mail.google.com"); var __swiftExpected1 = "3"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = Glance.unread(title: "Boîte de réception (1 204) - someone@example.com - Gmail", host: "mail.google.com"); var __swiftExpected2 = "99+"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = Glance.unread(title: "Inbox (1,204) - someone@example.com - Gmail", host: "mail.google.com"); var __swiftExpected3 = "99+"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        global::Xunit.Assert.Null(Glance.unread(title: "Inbox - someone@example.com - Gmail", host: "mail.google.com"));
        ((Action)(() => { var __swiftActual4 = Glance.unread(title: "(12) WhatsApp", host: "web.whatsapp.com"); var __swiftExpected4 = "12"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = Glance.unread(title: "(2) Mail - Someone - Outlook", host: "outlook.office.com"); var __swiftExpected5 = "2"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        global::Xunit.Assert.Null(Glance.unread(title: "Dune (2021) - IMDb", host: "www.imdb.com"));
        global::Xunit.Assert.Null(Glance.unread(title: "Notes (3) - Docs", host: "docs.google.com"));
        global::Xunit.Assert.Null(Glance.unread(title: "Inbox - Meeting (2) - Gmail", host: "mail.google.com"));
    }

    [global::Xunit.Fact]
    public void testOnByDefault()
    {
        var store = Store.settings;
        var saved = store.@object(forKey: "pins.preview");
        try
        {
            store.removeObject(forKey: "pins.preview");
            global::Xunit.Assert.True(new Preferences().pinPreviews);
            store.set(false, forKey: "pins.preview");
            global::Xunit.Assert.False(new Preferences().pinPreviews);
            global::Xunit.Assert.NotNull(SettingsIndex.items.first((__swiftArg6_0) => (__swiftArg6_0.id == "pins.preview")));
            var saved2 = store.@object(forKey: "tabs.preview");
            try
            {
                store.removeObject(forKey: "tabs.preview");
                global::Xunit.Assert.False(new Preferences().tabPreviews);
                var item = SettingsIndex.items.first((__swiftArg7_0) => (__swiftArg7_0.id == "tabs.preview"));
                ((Action)(() => { var __swiftActual8 = item?.within; var __swiftExpected8 = "pins.folderPeek"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
                ((Action)(() => { var __swiftActual9 = item?.findOnly; var __swiftExpected9 = false; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
                global::Xunit.Assert.False(new Preferences().screenshotsInDownloads);
            }
            finally
            {
                if ((saved2 is { } __swiftOptional10))
                {
                    store.set(__swiftOptional10, forKey: "tabs.preview");
                }
                else
                {
                    store.removeObject(forKey: "tabs.preview");
                }
            }
        }
        finally
        {
            if ((saved is { } __swiftOptional11))
            {
                store.set(__swiftOptional11, forKey: "pins.preview");
            }
            else
            {
                store.removeObject(forKey: "pins.preview");
            }
        }
    }
}
