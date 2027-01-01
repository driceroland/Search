import Foundation

// An answer with nothing in it and no type, which nobody asked to keep.
//
// WebKit reads one two ways that end in Downloads. A page that came past the
// site's service worker and is moved to a new process as it arrives can be
// handed over blank, with no address or no type: youtube.com does it when
// its worker has gone to sleep (#1387). And an answer with no Content-Type
// and `nosniff` is given WebKit's own guess, application/octet-stream, which
// it can't show: a frame a site opens only to count a visit, answered 204
// with nothing, was then a file of zero bytes named after its address, as
// LinkedIn's "dtag" and "feed" were (#2874).

enum EmptyAnswer {
    enum Verdict: Equatable {
        /// Something is in it, or someone asked to keep it: as any answer.
        case keep
        /// Nothing to show and nothing to save: the page stays as it is.
        case ignore
        /// The tab's own page came with nothing in it: asked for once more.
        case askAgain
    }

    static func verdict(_ response: URLResponse, mainFrame: Bool, showable: Bool) -> Verdict {
        let http = response as? HTTPURLResponse
        return verdict(url: response.url, mime: response.mimeType, status: http?.statusCode,
                       length: response.expectedContentLength,
                       type: http?.value(forHTTPHeaderField: "Content-Type"),
                       disposition: http?.value(forHTTPHeaderField: "Content-Disposition"),
                       mainFrame: mainFrame, showable: showable)
    }

    /// `length` is what the server said, -1 when it said nothing: an answer
    /// that might have something in it is never taken for an empty one.
    static func verdict(url: URL?, mime: String?, status: Int?, length: Int64, type: String?,
                        disposition: String?, mainFrame: Bool, showable: Bool) -> Verdict {
        guard let url else { return mainFrame ? .askAgain : .ignore }
        guard !showable, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return .keep }
        // Named or marked as a file by the server: a file, empty or not.
        guard blank(disposition) else { return .keep }
        // No Content, Reset Content: there is never anything in these, and
        // the page that asked stays where it is.
        if status == 204 || status == 205 { return .ignore }
        // WebKit gives every answer off the network a type: with none, it is
        // one of its own blank ones.
        let handedBlank = blank(mime) && length <= 0
        let sentBlank = blank(type) && length == 0
        guard handedBlank || sentBlank else { return .keep }
        return mainFrame ? .askAgain : .ignore
    }

    private static func blank(_ text: String?) -> Bool {
        (text ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Said in the page's place when asking again brought nothing either.
    static let nothing = "The site sent an empty page."
}
