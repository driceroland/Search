import SwiftUI

enum PullRequestStatus: String, Codable {
    case open, draft, merged, closed

    var label: String { "Pull request \(rawValue)" }

    /// The conversation path identifies the PR across GitHub's tabbed views.
    static func path(for url: URL?) -> String? {
        guard let url, url.scheme?.lowercased() == "https", url.host()?.lowercased() == "github.com",
              url.port == nil || url.port == 443, url.user == nil, url.password == nil else { return nil }
        let path = url.path(percentEncoded: true)
        let route = #/(?<pr>/[A-Za-z0-9-]+/[A-Za-z0-9_.-]+/pull/[1-9][0-9]*)(?:/(?:checks|(?:files|changes|commits)(?:/[0-9a-fA-F]{40})?))?/?/#
        guard let match = path.wholeMatch(of: route) else { return nil }
        return match.pr.lowercased()
    }

    /// GitHub's React header identifies the PR by its Conversation link. The
    /// older Files header puts the same identity on the state partial itself.
    /// Never read labels in comments, related issues or timeline events.
    static let readHeader = """
    const header = document.querySelector('[data-telemetry-action="pull_requests.header.region"]');
    if (header) {
      const conversation = header.querySelector('a[data-telemetry-action="pull_requests.navigation.conversation"]');
      if (conversation?.getAttribute('href')?.toLowerCase() !== path) return null;
      const label = header.querySelector('[data-component="PageHeader.Description"] [data-component="StateLabel"]');
      switch (label?.dataset.status) {
        case 'pullOpened': return 'open';
        case 'pullClosed': return 'closed';
        case 'pullMerged': return 'merged';
        case 'draft': return 'draft';
        default: return null;
      }
    }
    const partial = document.querySelector('#pull-state');
    if (partial?.dataset.url?.toLowerCase() !== path + '/partials/state') return null;
    switch (partial.querySelector(':scope > .State')?.title) {
      case 'Status: Open': return 'open';
      case 'Status: Closed': return 'closed';
      case 'Status: Merged': return 'merged';
      case 'Status: Draft': return 'draft';
      default: return null;
    }
    """

    static let inspect = """
    const href = new URL(address).href;
    if (location.href !== href) return null;
    const read = () => {
      \(readHeader)
    };
    const state = read();
    if (state) return state;
    // pushState can arrive before the replacement header. Wait for the DOM,
    // only during that transition, without polling or waking another page.
    return await new Promise(resolve => {
      const finish = value => {
        observer.disconnect();
        clearTimeout(timeout);
        delete window.__searchCancelPRRead;
        resolve(value);
      };
      const observer = new MutationObserver(() => {
        if (location.href !== href) { finish(null); return; }
        const state = read();
        if (state) finish(state);
      });
      const timeout = setTimeout(() => finish(null), 10000);
      window.__searchCancelPRRead = () => finish(null);
      observer.observe(document, {subtree: true, childList: true, attributes: true,
                                  attributeFilter: ['href', 'data-url', 'data-status', 'title']});
    });
    """
}

extension View {
    /// Fit inside the title's actual share, after numbers, buttons and other
    /// signs have taken theirs. The fallback is the original title alone.
    @ViewBuilder
    func pullRequestSign(_ state: PullRequestStatus?, spacing: CGFloat, idealTitleWidth: CGFloat? = Metrics.tabTitleRoom,
                         trailingClearance: CGFloat = 0) -> some View {
        if let state {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: spacing) {
                    self.frame(idealWidth: idealTitleWidth, alignment: .leading)
                    PullRequestSign(state: state)
                }
                .padding(.trailing, trailingClearance)
                self
            }
        } else {
            self
        }
    }
}

/// GitHub's mark, tinted by its container, for a pull request inbox folder
/// and its rows.
struct GitHubMark: View {
    var size: CGFloat = 14
    private static let image: NSImage? = {
        guard let image = NSImage(data: Data(Octicons.markGithub.utf8)) else { return nil }
        image.size = NSSize(width: 16, height: 16)
        return image
    }()

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "cat")
                .font(.system(size: size * 0.8))
                .accessibilityHidden(true)
        }
    }
}

/// GitHub's small Octicons, tinted as template images in the tab's appearance.
struct PullRequestSign: View {
    let state: PullRequestStatus
    @Environment(\.colorScheme) private var scheme

    private static let images: [PullRequestStatus: NSImage] = Octicons.svg.compactMapValues { svg in
        guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
        image.size = NSSize(width: Metrics.tabGlyph, height: Metrics.tabGlyph)
        return image
    }

    private var colour: Color {
        let dark = scheme == .dark
        switch state {
        case .open: return Color(hex: dark ? "#3fb950" : "#1a7f37")
        case .merged: return Color(hex: dark ? "#ab7df8" : "#8250df")
        case .closed: return Color(hex: dark ? "#f85149" : "#d1242f")
        case .draft: return Color(hex: dark ? "#9198a1" : "#59636e")
        }
    }

    var body: some View {
        if let image = Self.images[state] {
            Image(nsImage: image)
                .renderingMode(.template)
                .foregroundStyle(colour)
                .frame(width: Metrics.tabGlyph, height: Metrics.tabGlyph)
                .accessibilityLabel(state.label)
                .help(state.label)
        }
    }
}
