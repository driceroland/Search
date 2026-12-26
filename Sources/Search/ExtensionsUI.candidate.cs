// Generated from Sources/Search/ExtensionsUI.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct ExtensionsPage : View
{
    public Browser browser;

    private struct Installer : View
    {
        public Installer() { }

        public Browser browser;

        public Extensions extensions;

        private string link = "";

        private string scope
        {
            get
            {
                var personal = profiles.profile(Profile.personalID).name;
                if ((prefs.profileExtensions != Extensions.separate))
                {
                    return (prefs.profileExtensions ? $"Restart Search to separate extensions. Existing ones stay in {(personal)}. Add extensions in each other profile." : $"Restart Search to share {(personal)}’s extensions again. Each profile keeps its own data.");
                }
                return (Extensions.separate ? $"Changes here apply only to {(profiles.profile(browser.profileID).name)}. Extensions may still use accounts from other apps on your Mac." : "All profiles use the same extensions and their data. Changing this takes effect after restarting Search.");
            }
        }

        private void add()
        {
            if (!((Crx.id(@in: link) != null)))
            {
                return;
            }
            extensions.install(from: link);
            link = "";
        }
    }

    private struct FromSafariApps : View
    {
        public FromSafariApps() { }

        public Extensions extensions;

        public Profiles profiles;

        private Guid? destination;

        private List<SafariApps.Found> found = new List<SafariApps.Found> {  };
    }

    private record struct SafariChoices(List<SafariApps.Found> found) : View
    {
        public List<SafariApps.Found> found { get; init; } = found;
        public Extensions extensions;
    }

    private record struct FromPersonal(string name) : View
    {
        public string name { get; init; } = name;
        public Extensions personal;

        public Extensions extensions;
    }

    private record struct Recorders(Extensions extensions) : View
    {
        public Extensions extensions { get; init; } = extensions;
    }

    private record struct Row(Installed item) : View
    {
        public Installed item { get; init; } = item;
        public Extensions extensions;

        private bool hovering = false;

        private string folder
        {
            get
            {
                return (item.source.map((__swiftArg7_0) => $"From “{(new URL(fileURLWithPath: __swiftArg7_0).lastPathComponent)}”") ?? "From a folder");
            }
        }
    }
}

private record struct RunsOn(Installed item) : View
{
    public Installed item { get; init; } = item;
    public Extensions extensions;
}

private record struct SiteList(Installed item) : View
{
    public Installed item { get; init; } = item;
    public Extensions extensions;

    private string typed = "";
}

internal struct StoreOffer : View
{
    public Browser browser;

    private struct Watch : View
    {
        public Tab tab;

        public Extensions extensions;
    }

    public static bool isStorePage(Uri url)
    {
        if (!((url.scheme?.lowercased() == "https") && (url.user == null) && (url.password == null)))
        {
            return false;
        }
        var host = (url.host()?.lowercased() ?? "");
        return ((host == "chromewebstore.google.com") || (((host == "chrome.google.com") && url.path.hasPrefix("/webstore"))));
    }
}

internal record struct HomePageLine(Guid profile) : View
{
    public Guid profile { get; init; } = profile;
    private struct Chooser : View
    {
        public Extensions extensions;
    }
}

internal record struct ExtensionImportProfile(Guid current) : View
{
    public Guid current { get; init; } = current;
    public Profiles profiles;

    public Guid? choice;
}
