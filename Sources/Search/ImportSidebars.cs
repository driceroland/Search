namespace Search.Core;

public static class ImportSidebars
{
    public sealed record SpacesResult(int Spaces, int Pins, int Tabs, Workspace? FirstSpace);

    public static SpacesResult SearchSpaces(SpacesExport.Bundle bundle, WindowSession destination,
        IEnumerable<Workspace> otherSpaces, Func<string, Library> library, bool showSharedPins)
    {
        var oldHome = destination.Spaces.FirstOrDefault();
        var currentProfile = destination.Spaces.FirstOrDefault(space => space.Id == destination.SpaceId)?.Profile ?? "Default";
        var workspaces = destination.Spaces.Concat(otherSpaces).DistinctBy(space => (space.Profile, space.Id)).ToList();
        var labels = workspaces.GroupBy(space => space.Profile)
            .Select(profile => (Id: profile.Key, Name: library(profile.Key).ProfileLabel ??
                (profile.Key == "Default" ? "Personal" : profile.First().Name)))
            .Where(profile => profile.Id != currentProfile)
            .DistinctBy(profile => profile.Name, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(profile => profile.Name, profile => profile.Id, StringComparer.OrdinalIgnoreCase);
        var byName = workspaces.ToLookup(space => space.Profile).ToDictionary(group => group.Key, group =>
            group.DistinctBy(space => space.Name, StringComparer.OrdinalIgnoreCase)
                .ToDictionary(space => space.Name, StringComparer.OrdinalIgnoreCase));
        var targets = new HashSet<Workspace>();
        Workspace? first = null;
        var totalSpaces = 0;
        var totalPins = 0;
        var totalTabs = 0;
        for (var index = 0; index < bundle.Profiles.Count; index++)
        {
            var profile = bundle.Profiles[index];
            if (index != 0 && profile.Spaces.Count == 0) continue;
            var id = index == 0 ? currentProfile : ProfileFor(profile.Name);
            if (index != 0) library(id).ProfileLabel ??= profile.Name;
            if (!byName.TryGetValue(id, out var named))
                byName[id] = named = new Dictionary<string, Workspace>(StringComparer.OrdinalIgnoreCase);

            var shared = profile.EverySpace.Select(SafePin).OfType<SpacesExport.Pin>()
                .Select(pin => pin with { Folder = null, Listed = false }).ToArray();
            if (index == 0 && showSharedPins)
            {
                totalPins += MergeShared(library(id).SharedPins, shared);
                shared = [];
            }

            foreach (var space in profile.Spaces)
            {
                if (!named.TryGetValue(space.Name, out var target))
                {
                    named[space.Name] = target = new Workspace
                    {
                        Name = space.Name, Profile = id, Icon = space.Icon, Gradient = space.Gradient,
                        Color = space.WindowsColour ?? SpacePalette.Colour(space.Colour),
                    };
                    destination.Spaces.Add(target);
                    totalSpaces++;
                }
                targets.Add(target);
                first ??= target;
                var (pins, tabs) = MergeWorkspace(space, target, shared);
                totalPins += pins;
                totalTabs += tabs;
            }
        }

        if (oldHome is not null && oldHome.Profile == currentProfile && !targets.Contains(oldHome) &&
            targets.Any(space => space.Profile == currentProfile && destination.Spaces.Contains(space)) &&
            IsUntouchedHome(oldHome))
        {
            destination.Spaces.Remove(oldHome);
            if (destination.SpaceId == oldHome.Id)
                destination.SpaceId = destination.Spaces.First(space => space.Profile == currentProfile).Id;
        }

        return new(totalSpaces, totalPins, totalTabs, first);

        string ProfileFor(string label)
        {
            if (!labels.TryGetValue(label, out var id))
                labels[label] = id = "Profile-" + Guid.NewGuid().ToString("N");
            return id;
        }
    }

    private static bool IsUntouchedHome(Workspace space) =>
        space.Name == "Personal" && space.Color.Length == 0 && space.Icon is null && space.Gradient is null &&
        space.Groups.Count == 0 && space.LandHere.Count == 0 &&
        space.Tabs.All(tab => !tab.Private && !tab.Pinned && tab.SharedPinUrl is null &&
            (tab.Url == Address.Blank || Address.IsInternal(tab.Url)));

    private static (int Pins, int Tabs) MergeWorkspace(SpacesExport.Space source, Workspace target, SpacesExport.Pin[] carriedPins)
    {
        var existingPins = target.Tabs.Where(tab => tab.Pinned && !tab.Private)
            .Select(tab => ImportArc.Page(tab.PinHome ?? tab.Url)).OfType<Uri>().ToArray();
        var pinAddresses = existingPins.Select(url => url.AbsoluteUri).ToHashSet(StringComparer.Ordinal);
        var tabAddresses = target.Tabs.Where(tab => !tab.Private)
            .Select(tab => ImportArc.Page(tab.Url)?.AbsoluteUri).OfType<string>().ToHashSet(StringComparer.Ordinal);
        var existing = target.Groups.Select(group => group.Id).ToHashSet();
        var existingFolders = PinFolders(target);
        var folders = new Dictionary<string, TabGroup>(StringComparer.Ordinal);
        var pins = 0;
        var tabs = 0;

        foreach (var (folder, parent) in SpacesExport.FolderOrder(source))
        {
            var parentId = folders.GetValueOrDefault(parent)?.Id;
            var matching = target.Groups.FirstOrDefault(group => existingFolders.Contains(group.Id) && !group.IsLive &&
                group.ParentId == parentId && group.Name.Equals(folder.Name, StringComparison.OrdinalIgnoreCase));
            if (matching is null)
            {
                matching = new TabGroup { Name = folder.Name, ParentId = parentId, PinFolder = true, FolderColour = folder.Color };
                target.Groups.Add(matching);
                existingFolders.Add(matching.Id);
            }
            folders[folder.Id] = matching;
            foreach (var item in folder.Items ?? [])
                AddPin(new SpacesExport.Pin(item.Title, item.Url, true, folder.Id));
        }
        foreach (var pin in carriedPins.Concat(source.Pins)) AddPin(pin);
        RemoveEmptyNewFolders(target, existing, folders.Values);

        var groupNames = source.Groups.DistinctBy(group => group.Id).ToDictionary(group => group.Id, group => group.Name);
        var namedGroups = target.Groups.Where(group => !existingFolders.Contains(group.Id) && group.ParentId is null)
            .DistinctBy(group => group.Name, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(group => group.Name, StringComparer.OrdinalIgnoreCase);
        foreach (var page in source.Tabs)
        {
            if (ImportArc.Page(page.Url) is not { } address || !tabAddresses.Add(address.AbsoluteUri)) continue;
            Guid? group = null;
            if (page.Group is { } key && groupNames.TryGetValue(key, out var name))
            {
                if (!namedGroups.TryGetValue(name, out var known))
                {
                    known = new TabGroup { Name = name };
                    namedGroups[name] = known;
                    target.Groups.Add(known);
                }
                group = known.Id;
            }
            target.Tabs.Add(new Tab { Title = Label(page.Title, address), Url = address.AbsoluteUri, GroupId = group });
            tabs++;
        }
        PinTree.Normalize(target);
        return (pins, tabs);

        void AddPin(SpacesExport.Pin item)
        {
            if (ImportArc.Page(item.Url) is not { } address || existingPins.Any(pin => SamePin(pin, address)) ||
                !pinAddresses.Add(address.AbsoluteUri)) return;
            var folderId = item.Listed && item.Folder is { } key ? folders.GetValueOrDefault(key)?.Id : null;
            target.Tabs.Add(new Tab
            {
                Title = Label(item.Title, address), PinTitle = Label(item.Title, address), PinHome = address.AbsoluteUri, Url = address.AbsoluteUri,
                Pinned = true, PinnedAsRow = item.Listed, GroupId = folderId,
            });
            tabAddresses.Add(address.AbsoluteUri);
            pins++;
        }
    }

    private static HashSet<Guid> PinFolders(Workspace target)
    {
        var groups = target.Groups.DistinctBy(group => group.Id).ToDictionary(group => group.Id);
        var folders = groups.Values.Where(group => group.PinFolder).Select(group => group.Id).ToHashSet();
        foreach (var tab in target.Tabs.Where(tab => tab.Pinned))
            AppendPath(tab.GroupId, groups, folders);
        return folders;
    }

    private static void RemoveEmptyNewFolders(Workspace target, HashSet<Guid> existing, IEnumerable<TabGroup> added)
    {
        var groups = target.Groups.DistinctBy(group => group.Id).ToDictionary(group => group.Id);
        var used = new HashSet<Guid>();
        foreach (var tab in target.Tabs)
            AppendPath(tab.GroupId, groups, used);
        var empty = added.Where(group => !existing.Contains(group.Id) && !used.Contains(group.Id)).Select(group => group.Id).ToHashSet();
        target.Groups.RemoveAll(group => empty.Contains(group.Id));
    }

    private static void AppendPath(Guid? start, Dictionary<Guid, TabGroup> groups, HashSet<Guid> used)
    {
        for (var id = start; id is Guid next && groups.TryGetValue(next, out var group) && used.Add(next); id = group.ParentId)
        {
            // Existing and imported rows can reference nested folders.
        }
    }

    private static int MergeShared(List<SpacesExport.Pin> destination, IEnumerable<SpacesExport.Pin> imported)
    {
        var existing = destination.Select(pin => ImportArc.Page(pin.Url)).OfType<Uri>().ToArray();
        var addresses = destination.Select(pin => pin.Url).ToHashSet(StringComparer.Ordinal);
        var added = 0;
        foreach (var item in imported)
        {
            if (ImportArc.Page(item.Url) is not { } address || existing.Any(pin => SamePin(pin, address)) ||
                !addresses.Add(address.AbsoluteUri)) continue;
            destination.Add(item);
            added++;
        }
        return added;
    }

    private static SpacesExport.Pin? SafePin(SpacesExport.Pin pin) =>
        ImportArc.Page(pin.Url) is { } address ? pin with { Url = address.AbsoluteUri, Title = Label(pin.Title, address) } : null;

    internal static bool SamePin(Uri left, Uri right)
    {
        static string Site(Uri url) => url.IdnHost.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? url.IdnHost[4..] : url.IdnHost;
        if (!Site(left).Equals(Site(right), StringComparison.OrdinalIgnoreCase) ||
            (left.IsDefaultPort ? -1 : left.Port) != (right.IsDefaultPort ? -1 : right.Port)) return false;
        var a = left.AbsolutePath.TrimEnd('/') + "/";
        var b = right.AbsolutePath.TrimEnd('/') + "/";
        return a.StartsWith(b, StringComparison.OrdinalIgnoreCase) || b.StartsWith(a, StringComparison.OrdinalIgnoreCase);
    }

    private static string Label(string title, Uri address) => title.Length == 0 ? address.IdnHost : title;
}
