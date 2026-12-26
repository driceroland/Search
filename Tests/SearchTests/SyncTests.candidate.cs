// Generated from Tests/SearchTests/SyncTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SyncTests
{
    private Uri folder;

    public sealed class Mac
    {
        public readonly string device;

        public Dictionary<string, string> items;

        public Dictionary<string, SyncEntry>? @base;

        public double skew = 0;

        public readonly string scope;

        public readonly Uri folder;

        public Uri @file
        {
            get
            {
                return folder.appendingPathComponent((device + ".json"));
            }
        }
    }

    private Mac mac(string device, Dictionary<string, string> items = new Dictionary<string, string> {  }, string scope = "app")
    {
        return new Mac(device, items, scope: scope, folder: folder);
    }

    private Space space(string name, Guid id = Guid.NewGuid(), long colour = 0, string? icon = null, bool? shares = true)
    {
        return new Space(id: id, name: name, colour: colour, icon: icon, sharesSignIns: shares, downloads: null, profile: null);
    }

    [global::Xunit.Fact]
    public void testWhatIsOnlyThisMacsStaysAndSignInsNeverChangeOnASpaceThatExists()
    {
        var mine = space("Work", shares: false);
        mine.downloads = "/Users/me/Work";
        var theirs = mine;
        theirs.name = "Studio";
        theirs.sharesSignIns = true;
        theirs.downloads = "/Users/them/Elsewhere";
        var after = SyncItems.applySpaces(SyncItems.spaces(new[] { Space.first(), theirs }), to: new[] { Space.first(), mine }, profile: Profile.personalID, home: Space.firstID);
        ((Action)(() => { var __swiftActual1 = after[1].name; var __swiftExpected1 = "Studio"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = after[1].downloads; var __swiftExpected2 = "/Users/me/Work"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = after[1].sharesSignIns; var __swiftExpected3 = false; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        var agreed = SyncItems.spaces(new[] { Space.first(), theirs });
        ((Action)(() => { var __swiftActual4 = SyncItems.spaces(after, @base: agreed); var __swiftExpected4 = agreed; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    private PinDef pin(string letter, string home, string title = "Title", bool? listed = null)
    {
        return new PinDef(id: Guid.NewGuid(), letter: letter, home: home, title: title, name: null, listed: listed);
    }

    public sealed class Rows
    {
        public readonly Mac mac;

        public readonly Guid space;

        public readonly bool old;

        public List<PinDef> pins = new List<PinDef> {  };

        public List<PinFolder> folders = new List<PinFolder> {  };

        public Rows(Mac mac, Guid space, bool old = false)
        {
            this.mac = mac;
            this.space = space;
            this.old = old;
        }

        public static bool before(string key, string text)
        {
            return (((!key.hasPrefix)("pinfolder") && (!key.hasPrefix)("infolder:")) && SyncItems.understood(key, text));
        }
    }
}
