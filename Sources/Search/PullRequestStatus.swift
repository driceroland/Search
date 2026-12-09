import SwiftUI

enum PullRequestStatus: String {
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

/// Hollow endpoints on a branch, with a different right arm for each state.
struct PullRequestSign: View {
    let state: PullRequestStatus
    @Environment(\.colorScheme) private var scheme

    private var colour: Color {
        let dark = scheme == .dark
        switch state {
        case .open: return Color(hex: dark ? "#3fb950" : "#1a7f37")
        case .merged: return Color(hex: dark ? "#ab7df8" : "#8250df")
        case .closed: return Color(hex: dark ? "#f85149" : "#cf222e")
        case .draft: return Color(hex: dark ? "#9198a1" : "#59636e")
        }
    }

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 16, y: size.height / 16)
            var branch = Path()
            func line(_ x: CGFloat, _ y: CGFloat, _ endX: CGFloat, _ endY: CGFloat) {
                branch.move(to: CGPoint(x: x, y: y))
                branch.addLine(to: CGPoint(x: endX, y: endY))
            }
            func node(_ x: CGFloat, _ y: CGFloat) {
                branch.addEllipse(in: CGRect(x: x - 1.6, y: y - 1.6, width: 3.2, height: 3.2))
            }
            node(3, 3)
            node(3, 13)
            line(3, 4.6, 3, 11.4)
            if state != .merged { node(12.5, 13) }
            switch state {
            case .merged:
                node(13, 9)
                branch.move(to: CGPoint(x: 3.5, y: 4.5))
                branch.addQuadCurve(to: CGPoint(x: 11.4, y: 9), control: CGPoint(x: 5.5, y: 9))
            case .open:
                line(8, 4, 10.5, 1.5)
                line(8, 4, 10.5, 6.5)
                branch.move(to: CGPoint(x: 8, y: 4))
                branch.addQuadCurve(to: CGPoint(x: 12.5, y: 8), control: CGPoint(x: 12.5, y: 3.5))
                branch.addLine(to: CGPoint(x: 12.5, y: 11.4))
            case .closed:
                line(10.5, 2, 14.5, 6)
                line(14.5, 2, 10.5, 6)
                line(12.5, 8.5, 12.5, 11.4)
            case .draft:
                for y: CGFloat in [2, 6.5] {
                    context.fill(Path(ellipseIn: CGRect(x: 11.3, y: y, width: 2.4, height: 2.4)), with: .color(colour))
                }
            }
            context.stroke(branch, with: .color(colour), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        .frame(width: Metrics.tabGlyph, height: Metrics.tabGlyph)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(state.label)
        .help(state.label)
    }
}
