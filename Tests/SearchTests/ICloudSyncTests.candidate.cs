// Generated from Tests/SearchTests/ICloudSyncTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ICloudSyncTests
{
    public static class Callback
    {
        public static bool inside = false;
    }

    public sealed class FakeEngine : ICloudEngine
    {
        public List<(string key, Data data, DateTimeOffset at)> cloud = new List<(string key, Data data, DateTimeOffset at)> {  };

        public List<string> saved = new List<string> {  };

        public List<string> deleted = new List<string> {  };

        public long fetches = 0;

        public bool failing = false;

        public bool erased = false;

        public ICloudSync.Account state = ICloudSync.Account.signedIn;

        public List<string> awaitedInside = new List<string> {  };

        public long sends = 0;

        private void check(string name)
        {
            if (Callback.inside)
            {
                awaitedInside.append(name);
            }
        }

        public void save(List<string> keys)
        {
            saved += keys;
        }

        public void delete(List<string> keys)
        {
            deleted += keys;
        }

        public async Task send()
        {
            check("send");
            sends += 1;
        }

        public async Task eraseZone()
        {
            check("eraseZone");
            erased = true;
        }

        public long accountAsks = 0;

        public async Task<ICloudSync.Account> account()
        {
            check("account");
            accountAsks += 1;
            return state;
        }

        public void close()
        {
        }
    }

    public sealed class FakeMac : ICloudLocal
    {
        public string deviceName = "Test Mac";

        public List<DeviceTabs.Page> tabs = new List<DeviceTabs.Page> {  };

        public List<Space> spaceList = new List<Space> { Space.first() };

        public Dictionary<Guid, List<PinDef>> pinList = new Dictionary<Guid, List<PinDef>> {  };

        public Dictionary<Guid, List<PinFolder>> folderList = new Dictionary<Guid, List<PinFolder>> {  };

        public List<Bookmark> marks = new List<Bookmark> {  };

        public List<string> adopted = new List<string> {  };

        public bool removedSpaces = false;

        public List<DeviceTabs.Page> openTabs()
        {
            return tabs;
        }

        public List<DeviceTabs.Group>? groupList;

        public List<DeviceTabs.Group>? openGroups(List<DeviceTabs.Page> @for)
        {
            return groupList;
        }

        public List<Space> spaces()
        {
            return spaceList;
        }

        public void adopt(List<Space> spaces, bool removing)
        {
            spaceList = spaces;
            removedSpaces = removing;
            adopted.append("spaces");
        }

        public void adopt(List<PinDef> pins, Guid space)
        {
            pinList[space] = pins;
            adopted.append("pins");
        }

        public void adopt(List<PinFolder> pinFolders, Guid space)
        {
            folderList[space] = PinTree.sanitized(pinFolders);
            adopted.append("folders");
        }

        public bool? rows = null;

        public void showRows()
        {
            if ((rows == null))
            {
                rows = true;
            }
        }

        public List<Bookmark> bookmarks()
        {
            return marks;
        }

        public void adopt(List<Bookmark> bookmarks)
        {
            marks = bookmarks;
            adopted.append("bookmarks");
        }

        public SharedSettings settings()
        {
            return shared;
        }

        public void adopt(SharedSettings settings)
        {
            shared = settings;
            adopted.append("settings");
        }

        public bool spacesOn = true;

        public bool? spacesSwitched = null;

        public void showSpaces()
        {
            if ((spacesSwitched == null))
            {
                spacesOn = true;
            }
        }

        public Guid home()
        {
            return homeID;
        }

        public void take(Guid home)
        {
            var old = homeID;
            homeID = home;
            adopted.append("home");
            if (pins(old).isEmpty && pinFolders(old).isEmpty)
            {
                spaceList.removeAll((__swiftArg1_0) => (__swiftArg1_0.id == old));
            }
        }
    }

    private UserDefaults defaults;

    private string suite;

    private async Task<ICloudSync> joined(FakeMac mac, FakeEngine engine)
    {
        var sync = make(mac, engine);
        sync.turnOn();
        await sync.join();
        global::Xunit.Assert.True(sync.joined);
        return sync;
    }

    private string text(Data? data)
    {
        return (data.map((__swiftArg2_0) => new String(decoding: __swiftArg2_0, @as: UTF8.self)) ?? "nil");
    }

    private PinDef pin(string letter, string home, Guid id = Guid.NewGuid())
    {
        return new PinDef(id: id, letter: letter, home: home, title: letter);
    }

    public record struct PhonePin(Guid id, string letter, string home, string title, string? name = null);

    public record struct PhoneBookmark(Guid id, string title, string? url = null, List<PhoneBookmark>? children = null);

    public record struct PhoneSpace(Guid id, string name, string? icon = null);

    private static readonly List<(string key, string json)> examples = new List<(string key, string json)> { ("device.6F1C0000-0000-4000-8000-000000000001", "{\"at\":785164000,\"name\":\"iPhone\",\"platform\":\"ios\",\"tabs\":[{\"title\":\"Example Domain\",\"url\":\"https://example.com/\"}]}"), ("pins.00000000-0000-0000-0000-000000000001", ("[{\"home\":\"https://mail.google.com/\",\"id\":\"0E4B0000-0000-4000-8000-000000000002\",\"letter\":\"M\",\"title\":\"Inbox\"}," + "{\"folder\":\"F0F00000-0000-4000-8000-000000000003\",\"home\":\"https://github.com/\",\"id\":\"7A2D0000-0000-4000-8000-000000000004\",\"letter\":\"G\",\"listed\":true,\"title\":\"GitHub\"}]")), ("bookmarks", ("[{\"id\":\"B0000000-0000-4000-8000-000000000005\",\"title\":\"Reading\",\"children\":[{\"id\":\"B0000000-0000-4000-8000-000000000006\",\"title\":\"Example\",\"url\":\"https://example.com/\"}]}," + "{\"id\":\"B0000000-0000-4000-8000-000000000007\",\"title\":\"Office Commun\",\"url\":\"https://officecommun.com/\"}]")), ("spaces", ("[{\"id\":\"00000000-0000-0000-0000-000000000001\",\"name\":\"Personal\",\"colour\":0,\"icon\":\"house\"}," + "{\"id\":\"5BAC0000-0000-4000-8000-000000000008\",\"name\":\"Work\",\"colour\":3,\"icon\":\"briefcase\"}]")), ("settings", "{\"custom\":\"\",\"engine\":\"duckduckgo\",\"look\":\"system\",\"suggest\":\"\"}") };

    [global::Xunit.Fact]
    public void testPrivatePinnedAndOtherTabsNeverGo()
    {
        var pages = ICloudMerge.pages(new[] { (url: new URL(@string: "https://a.example/"), title: "A", shy: false, pinned: false), (url: new URL(@string: "https://secret.example/"), title: "Private", shy: true, pinned: false), (url: new URL(@string: "https://pinned.example/"), title: "Pinned", shy: false, pinned: true), (url: new URL(@string: "file:///Users/someone/notes.html"), title: "File", shy: false, pinned: false), (url: new URL(@string: "about:blank"), title: "", shy: false, pinned: false), (url: null, title: "Nothing yet", shy: false, pinned: false), (url: new URL(@string: "http://b.example/"), title: "B", shy: false, pinned: false), (url: new URL(@string: "https://a.example/"), title: "A again", shy: false, pinned: false) });
        ((Action)(() => { var __swiftActual5 = pages; var __swiftExpected5 = new[] { new DeviceTabs.Page(url: "https://a.example/", title: "A"), new DeviceTabs.Page(url: "http://b.example/", title: "B") }; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    public record struct OldDeviceTabs(string name, string platform, DateTimeOffset at, List<Page> tabs)
    {
        public record struct Page(string url, string title);
    }

    [global::Xunit.Fact]
    public void testABuildWithoutICloudCantTurnItOn()
    {
        var sync = make(new FakeMac(), new FakeEngine(), available: false);
        sync.turnOn();
        global::Xunit.Assert.False(sync.on);
        global::Xunit.Assert.False(sync.isScheduled);
        ((Action)(() => { var __swiftActual6 = sync.summary(otherwise: "x"); var __swiftExpected6 = "Needs a build of Search signed for iCloud"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    private PinDef row(string letter, Guid? @in)
    {
        var def = pin(letter, $"https://{(letter)}.example/");
        def.listed = true;
        def.folder = @in;
        return def;
    }

    [global::Xunit.Fact]
    public void testTheRowSaysWhichProfileSyncs()
    {
        global::Xunit.Assert.True((ICloudSync.profileLine(several: false, name: "Personal", elsewhere: false)) is null, "one profile: nothing about profiles");
        ((Action)(() => { var __swiftActual14 = ICloudSync.profileLine(several: true, name: "Personal", elsewhere: false); var __swiftExpected14 = "Syncs the Personal profile"; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
        ((Action)(() => { var __swiftActual15 = ICloudSync.profileLine(several: true, name: "Me", elsewhere: true); var __swiftExpected15 = "Syncs the Me profile · Switch to Me to sync"; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
    }

    [global::Xunit.Fact]
    public async Task testTheLineGoesWhenRecordsGoUpAgain()
    {
        var sync = await joined(new FakeMac(), new FakeEngine());
        sync.failed("Couldn’t send bookmarks: too big");
        global::Xunit.Assert.NotNull(sync.problem);
        sync.sent();
        global::Xunit.Assert.Null(sync.problem);
    }
}
