import SwiftUI

// A blank tab's grid: the sites of the bookmark folder called Home, each a
// tile with its saved title. On unless Settings › Tabs turns it off; nothing
// is drawn without such a folder.
struct HomeGrid: View {
    let browser: Browser
    @ObservedObject private var typing: FieldState
    @ObservedObject private var prefs: Preferences
    @Environment(\.blankPreview) private var preview

    init(browser: Browser) {
        self.browser = browser
        typing = browser.typing
        prefs = browser.prefs
    }

    static func showsSites(_ browser: Browser, preview: Bool = false) -> Bool {
        preview || (browser.active?.isBlank == true && browser.typing.typed.isEmpty)
    }

    /// How tall the grid stands under the field, nought when it isn't
    /// drawn: the open tabs an empty side of a Split View offers go under
    /// it, where they lay over its tiles (#1381).
    static func height(_ browser: Browser) -> CGFloat {
        // Settings › Site tiles on a new tab: the same folder, drawn as
        // tiles with icons that can be changed there (HomeTiles.swift).
        if browser.prefs.homeTiles {
            return HomeTiles.height(browser)
        }
        guard browser.prefs.homeGrid, showsSites(browser) else {
            return 0
        }
        let count = browser.bookmarks.homeSites.count
        guard count > 0 else {
            return 0
        }
        let rows = CGFloat((count + 3) / 4)
        return rows * 50 + (rows - 1) * 8
    }

    var body: some View {
        // The switches first: off, the bookmarks aren't walked at each key.
        if prefs.homeTiles {
            HomeTiles(browser: browser)
        } else if prefs.homeGrid,
                  Self.showsSites(browser, preview: preview),
                  case let sites = browser.bookmarks.homeSites,
                  !sites.isEmpty {
            // Hang the grid under the field at its width.
            GeometryReader { page in
                let tuning = Omnibox.themedTuning(prefs, high: !prefs.splitView && prefs.newTabFieldHigh)
                let field = Omnibox.fieldLayout(in: page.size, tuning: tuning)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(sites) { site in
                        Button { site.address.map(browser.openBookmark) } label: {
                            Text(site.label)
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.muted)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .frame(maxWidth: .infinity, minHeight: 50, maxHeight: 50)
                                .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline))
                                .background(WallBacking(shape: RoundedRectangle(cornerRadius: 14)))
                                .contentShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(width: field.width)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, field.bottom + 10)
            }
        }
    }
}
