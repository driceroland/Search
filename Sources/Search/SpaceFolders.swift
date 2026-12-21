import Foundation

// A bookmarks folder made into a space, and a space made into a bookmarks
// folder. Each is asked about first, since each takes the one it came from
// away once the other is made: nothing in it is lost, it only changes form.
//
// Folder to Space: the new-space card comes in with the folder's name in it
// and the folder at its foot, so it's plain what the space is being made
// from; Create pins every link in the folder (its folders' links too, in
// order) as a row in the new space, then the folder goes. Cancel leaves
// the folder where it was.
//
// Space to Folder: a folder of the space's name at the top of the
// bookmarks, holding its pins, then its open tabs, then the space goes, as
// Delete does. A profile's last space can't go, so its folder is made and
// the space stays.

extension Browser {
    /// Whether this window can turn a folder into a space: Spaces on, and
    /// not the private window, which has no spaces of its own.
    var convertsFolders: Bool { prefs.usesSpaces && regularWindow }

    /// "Convert to Space…" on a folder's menu.
    func askSpaceFromFolder(_ folder: Bookmark) {
        guard folder.isFolder, convertsFolders else { return }
        let links = Browser.links(in: folder.children ?? [])
        let count = links.count == 1 ? "Its link becomes a row" : "Its \(links.count) links become rows"
        Ask.sure("Convert “\(folder.title)” to a Space?",
                 detail: links.isEmpty
                     ? "A new space is made in its place, and the empty folder is removed from your bookmarks."
                     : "\(count) pinned in a new space, and the folder is removed from your bookmarks.",
                 confirm: "Continue") { [weak self] in
            guard let self else { return }
            self.spaceFromFolder = folder
            self.askForSpace { [weak self] space in
                guard let self else { return }
                self.spaceFromFolder = nil
                self.pinRows(links, into: space.id)
                self.bookmarks.remove(folder.id)
                self.switchSpace(to: space.id)
                self.pinsChanged(in: space.id)
            }
        }
    }

    /// "Convert to Folder…" on a space's menus.
    func askFolderFromSpace(_ id: UUID) {
        guard regularWindow, let space = spaces.first(where: { $0.id == id }) else { return }
        let pages = pages(of: id)
        let stays = !canDeleteSpace(id)
        let what = pages.isEmpty ? "An empty bookmarks folder named “\(space.name)” is made"
            : pages.count == 1 ? "Its pinned and open page goes into a bookmarks folder named “\(space.name)”"
            : "Its \(pages.count) pinned and open pages go into a bookmarks folder named “\(space.name)”"
        let after = stays ? " It is your only space, so it stays as it is."
            : Spaces.ownsStore(id) ? " Then the space is deleted: its tabs close, and its cookies and sign-ins are erased from this Mac."
            : " Then the space is deleted, and its tabs and pins close."
        Ask.sure("Convert “\(space.name)” to a Folder?", detail: what + "." + after,
                 confirm: "Convert", returnCancels: !stays) { [weak self] in
            guard let self else { return }
            _ = self.bookmarks.insert(.folder(space.name, pages), into: nil)
            if !stays { self.deleteSpace(id) }
            self.announce("“\(space.name)” is in your bookmarks")
        }
    }

    /// Every link in these bookmarks, depth first, as a folder lists them.
    static func links(in nodes: [Bookmark]) -> [(title: String, url: URL)] {
        nodes.flatMap { node -> [(title: String, url: URL)] in
            if node.isFolder { return links(in: node.children ?? []) }
            guard let url = node.url.flatMap(URL.init(string:)) else { return [] }
            return [(node.title, url)]
        }
    }

    /// The links as pinned rows at the end of a space's pins, a page that is
    /// pinned there already left as it is.
    private func pinRows(_ links: [(title: String, url: URL)], into space: UUID) {
        var defs = Pins.defs(space)
        let had = defs
        for link in links where !had.contains(where: { Browser.samePin($0, link.url) })
            && !defs.contains(where: { $0.home == link.url.absoluteString }) {
            let host = link.url.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
            defs.append(PinDef(id: UUID(), letter: host.first.map { String($0).uppercased() } ?? "•",
                               home: link.url.absoluteString, title: link.title, listed: true, titled: true))
        }
        Pins.set(space, defs, from: self)
    }

    /// A space's pages as bookmarks: its own pins (not the ones every space
    /// shows), then its open tabs, each page once. Only pages a bookmark can
    /// open again: not a blank tab, nor one of Search's own pages.
    private func pages(of id: UUID) -> [Bookmark] {
        var seen = Set<String>()
        var out: [Bookmark] = []
        func add(_ title: String, _ address: String?) {
            guard let address, let url = URL(string: address),
                  let scheme = url.scheme?.lowercased(), ["http", "https", "file"].contains(scheme),
                  seen.insert(url.absoluteString).inserted else { return }
            out.append(.site(title.isEmpty ? (url.host() ?? address) : title, url))
        }
        for def in Pins.defs(id) { add(def.name ?? def.title, def.home) }
        let own = Set(Pins.defs(id).map(\.id))
        if let row = id == spaceID ? tabs : parked[id]?.tabs {
            for tab in row where tab.pin == nil && !tab.shy {
                add(tab.label, (tab.address ?? tab.pending)?.absoluteString)
            }
        } else {
            for entry in Session.read(space: id).tabs where entry.pin == nil && !(entry.pinID.map(own.contains) ?? false) {
                add(entry.name ?? entry.title, entry.url)
            }
        }
        return out
    }
}
