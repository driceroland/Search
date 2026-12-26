// Generated from Sources/Search/SafariApps.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class SafariApps
{
    public static readonly string key = "extensions.safariApps";

    public static readonly string point = "com.apple.Safari.web-extension";

    public record struct Found(string app, string appPath, string name, Uri folder, string id)
    {
        public string app { get; init; } = app;
        public string appPath { get; init; } = appPath;
        public string name { get; init; } = name;
        public Uri folder { get; init; } = folder;
        public string id { get; init; } = id;
    }

    public static bool on
    {
        get
        {
            return Store.settings.@bool(forKey: key);
        }
    }

    public static List<Uri> places
    {
        get
        {
            return new[] { new URL(fileURLWithPath: "/Applications", isDirectory: true), FileManager.@default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true) };
        }
    }

    public static bool still(Uri folder)
    {
        var real = new URL(fileURLWithPath: Crx.realPath(of: folder), isDirectory: true);
        if (!((real.path == folder.path) && (real.lastPathComponent == "Resources")))
        {
            return false;
        }
        var appex = real.deletingLastPathComponent().deletingLastPathComponent();
        var app = appex.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent();
        if (!((appex.pathExtension == "appex") && (app.pathExtension == "app")))
        {
            return false;
        }
        return extensions(@in: app).contains((__swiftArg3_0) => (__swiftArg3_0.folder.path == real.path));
    }

    public static Installed? twin(string of, string? id = null, List<Installed> among)
    {
        return among.first((__swiftArg4_0) => ((__swiftArg4_0.id != id) && same(__swiftArg4_0.name, of)));
    }

    public static string twinLine(Installed twin)
    {
        var how = (twin.fromApp.map((__swiftArg5_0) => $"from the Safari extension in “{(__swiftArg5_0)}”") ?? ((twin.fromStore ? "from the Chrome Web Store" : "already")));
        return $"“{(twin.name)}” is added {(how)}: with this one too, both would run.";
    }
}
