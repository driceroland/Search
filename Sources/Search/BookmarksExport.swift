import AppKit
import UniformTypeIdentifiers

// File › Export Bookmarks…: a profile's bookmarks saved as the bookmarks
// page every browser brings in (BookmarksFile.html), the counterpart of
// bringing one in.
//
// The window's profile, one profile to a file, as Chrome does it: here,
// as in Chrome, each profile keeps bookmarks of its own (Safari's profiles
// share one set, so its export has nothing to choose). Another profile's
// are exported from one of its windows. No profile menu in the save panel:
// the panel runs in another process, and a name changed to follow the
// menu while it is up never reaches the field shown, so Work's bookmarks
// went out under Personal's name. There is no every-profile file either:
// bringing that in would run the sets together.
//
// The way back is Bring Things Over › Replace Bookmarks… (see
// Browser.importFile): a file exported, tidied elsewhere and brought back
// takes the place of the bookmarks it came from rather than adding to them.

extension Browser {
    func exportBookmarks() {
        let profiles = Profiles.shared
        let profile = profiles.profile(profileID)
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.directoryURL = downloadsFolder
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = Browser.bookmarksFileName(profile, several: profiles.several)
        panel.message = profiles.several
            ? "\(profile.name)'s bookmarks as a bookmarks file (.html) any browser can import."
            : "Your bookmarks as a bookmarks file (.html) any browser can import."
        let id = profileID
        let save: (NSApplication.ModalResponse) -> Void = { [weak self] answer in
            guard answer == .OK, let file = panel.url, let self else {
                return
            }
            self.announce(self.exportBookmarks(id, to: file), file: file)
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: save)
        } else {
            save(panel.runModal())
        }
    }

    /// The file's name: the profile's in it once there are several, so
    /// each profile's file can sit beside the others'.
    static func bookmarksFileName(_ profile: Profile, several: Bool) -> String {
        several ? "Search Bookmarks (\(profile.name)).html" : "Search Bookmarks.html"
    }

    /// Writes the profile's bookmarks to the file. Says what it wrote.
    @discardableResult
    func exportBookmarks(_ profile: UUID, to file: URL) -> String {
        let roots = Profiles.bookmarks(profile).roots
        do {
            try Data(BookmarksFile.html(roots).utf8).write(to: file, options: .atomic)
        } catch {
            return "Couldn't save the bookmarks: \(error.localizedDescription)"
        }
        let count = Bookmarks.count(roots)
        return count == 1 ? "1 bookmark exported" : "\(count.formatted()) bookmarks exported"
    }
}
