import Foundation

// A bookmarks file, as every browser exports one: Chrome, Safari, Firefox,
// Arc and the rest all write the same old Netscape format, an HTML page of
// nested lists. It is the one way in from a browser Search can't read
// directly, or from another Mac.
//
//     <DT><H3>Folder</H3>
//     <DL><p>
//         <DT><A HREF="https://example.com/">Example</A>
//     </DL><p>
//
// Read loosely, as browsers write it loosely: tags in any case, paragraphs
// and closing tags left out, attributes in any order. Only http and https
// addresses are kept, as the other imports do.

enum BookmarksFile {
    /// Links a read left out for not being web addresses (javascript:
    /// bookmarklets, file: and the like), for Replace Bookmarks… to say.
    final class Dropped { var count = 0 }

    /// A cancellable form used by the file importer. The progress closure gets
    /// stage names and work deltas, never bookmark contents.
    static func read(
        _ url: URL,
        control: ImportFile.Control,
        progress: (String, Int, Int?) -> Void = { _, _, _ in },
        dropped: Dropped? = nil
    ) throws -> [Bookmark]? {
        let data = try ImportFile.readData(url, control: control) { completed, total in
            progress("Reading bookmark file", completed, total)
        }
        try control.checkCancellation()
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              text.range(of: "<DL", options: .caseInsensitive) != nil
        else {
            return nil
        }
        return try parse(text, control: control, progress: progress, dropped: dropped)
    }

    static func parse(_ text: String) -> [Bookmark] {
        (try? parse(text, control: ImportFile.Control())) ?? []
    }

    /// Parses matching tags as they are found, so cancellation remains
    /// responsive even for very large exported bookmark files.
    static func parse(
        _ text: String,
        control: ImportFile.Control,
        progress: (String, Int, Int?) -> Void = { _, _, _ in },
        dropped: Dropped? = nil
    ) throws -> [Bookmark] {
        try control.checkCancellation()
        // One pass over the tags that matter. A folder's heading is kept
        // until its list opens; a list that closes hands its pages to the
        // folder that holds it.
        let ns = text as NSString

        var stack: [(title: String?, nodes: [Bookmark])] = []
        var root: [Bookmark] = []
        var heading: String?
        // The bookmarks bar, as Chrome and Firefox mark it: its pages go to
        // the top, as bringing Chrome's in directly puts them.
        var bar = false

        func append(_ node: Bookmark) {
            if stack.isEmpty {
                root.append(node)
            } else {
                stack[stack.count - 1].nodes.append(node)
            }
        }

        var parsedThrough = 0
        var failure: Error?
        tagExpression.enumerateMatches(
            in: text,
            options: [.reportProgress],
            range: NSRange(location: 0, length: ns.length)
        ) { match, flags, stop in
            do {
                try control.checkCancellation()
            } catch {
                failure = error
                stop.pointee = true
                return
            }
            guard let match else {
                if flags.contains(.progress) {
                    progress("Parsing bookmarks", parsedThrough, ns.length)
                }
                return
            }
            parsedThrough = max(parsedThrough, NSMaxRange(match.range))
            if match.range(at: 1).location != NSNotFound {
                let tag = ns.substring(with: match.range(at: 1)).uppercased()
                let attributes = ns.substring(with: match.range(at: 2))
                let title = clean(ns.substring(with: match.range(at: 3)))
                if tag == "H3" {
                    heading = title
                    bar = attribute(toolbarExpression, in: attributes)?.lowercased() == "true"
                } else if let href = attribute(hrefExpression, in: attributes) {
                    if let url = webAddress(href) {
                        append(.site(title.isEmpty ? (url.host() ?? href) : title, url))
                    } else {
                        dropped?.count += 1
                    }
                }
            } else if ns.substring(with: match.range(at: 4)).isEmpty {
                // <DL>: the list of the folder just named — or, the first
                // time, of the file itself. Past a depth no one files at,
                // a list's pages join the folder that holds it, so a file
                // nested without end can't be too deep to keep.
                if stack.count >= 64 {
                    stack.append((nil, []))
                } else if heading == nil, stack.isEmpty, root.isEmpty {
                    stack.append((nil, []))
                } else if bar, stack.count <= 1 {
                    stack.append((nil, []))
                } else {
                    stack.append((heading ?? "Folder", []))
                }
                heading = nil
                bar = false
            } else if let list = stack.popLast() {
                // </DL>
                if let title = list.title {
                    append(.folder(title, list.nodes))
                } else if stack.isEmpty {
                    root += list.nodes
                } else {
                    stack[stack.count - 1].nodes += list.nodes
                }
            }
            progress("Parsing bookmarks", parsedThrough, ns.length)
        }
        if let failure {
            throw failure
        }
        try control.checkCancellation()
        progress("Parsing bookmarks", ns.length, ns.length)
        // A file cut short: what was open still counts.
        while let list = stack.popLast() {
            try control.checkCancellation()
            if let title = list.title {
                append(.folder(title, list.nodes))
            } else if stack.isEmpty {
                root += list.nodes
            } else {
                stack[stack.count - 1].nodes += list.nodes
            }
        }
        return root
    }

    /// The scheme is case-insensitive. Keep the path and query as exported.
    private static func webAddress(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme else {
            return nil
        }
        let lower = scheme.lowercased()
        guard lower == "http" || lower == "https" else {
            return nil
        }
        if lower == scheme {
            return url
        }
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        parts.scheme = lower
        return parts.url
    }

    private static let tagExpression = try! NSRegularExpression(
        pattern: #"<(H3|A)\b([^>]*)>(.*?)</\1\s*>|<(/?)DL\b[^>]*>"#,
        options: [
            .caseInsensitive,
            .dotMatchesLineSeparators,
        ]
    )
    private static let hrefExpression = attributeExpression("HREF")
    private static let toolbarExpression = attributeExpression("PERSONAL_TOOLBAR_FOLDER")
    private static let numberedEntityExpression = try! NSRegularExpression(pattern: #"&#(x?)([0-9a-fA-F]+);"#)

    private static func attributeExpression(_ name: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: name + #"\s*=\s*("([^"]*)"|'([^']*)'|([^\s>]+))"#, options: .caseInsensitive)
    }

    private static func attribute(_ expression: NSRegularExpression, in text: String) -> String? {
        let ns = text as NSString
        guard let match = expression.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))
        else {
            return nil
        }
        for group in 2...4 where match.range(at: group).location != NSNotFound {
            return decode(ns.substring(with: match.range(at: group)))
        }
        return nil
    }

    /// A title without any markup left in it, its entities decoded.
    private static func clean(_ text: String) -> String {
        let bare = text.replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
        return decode(bare).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decode(_ text: String) -> String {
        guard text.contains("&") else {
            return text
        }
        var out = text
        for (entity, character) in [
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&nbsp;", " "),
        ] {
            out = out.replacingOccurrences(of: entity, with: character, options: .caseInsensitive)
        }
        // Numbered ones, then the ampersand itself last, so "&amp;lt;" stays "&lt;".
        let ns = out as NSString
        for match in numberedEntityExpression.matches(in: out, range: NSRange(location: 0, length: ns.length))
            .reversed() {
            let hex = ns.substring(with: match.range(at: 1)) == "x"
            let digits = ns.substring(with: match.range(at: 2))
            if let code = UInt32(digits, radix: hex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                out = (out as NSString).replacingCharacters(in: match.range, with: String(Character(scalar)))
            }
        }
        return out.replacingOccurrences(of: "&amp;", with: "&", options: .caseInsensitive)
    }

    // MARK: - writing one

    /// A profile's bookmarks as a bookmarks page, written as Chrome writes
    /// its own (bookmark_html_writer.cc), the shape every browser and every
    /// bookmark-tidying tool expects: the same header, and the top level
    /// in a "Bookmarks bar" folder marked PERSONAL_TOOLBAR_FOLDER, which
    /// `parse` lifts back to the top — so a file exported, tidied somewhere
    /// else and brought back in replacing comes back as it went. No dates
    /// (Search keeps none) and no icons (they would make a few thousand
    /// bookmarks a file of megabytes).
    static func html(_ roots: [Bookmark]) -> String {
        var out = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <!-- This is an automatically generated file.
             It will be read and overwritten.
             DO NOT EDIT! -->
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>

        """
        func line(_ depth: Int, _ text: String) {
            out += String(repeating: "    ", count: depth) + text + "\n"
        }
        func write(_ nodes: [Bookmark], _ depth: Int) {
            for node in nodes {
                if let url = node.url {
                    line(depth, "<DT><A HREF=\"\(SpacesExport.escape(url))\">\(SpacesExport.escape(node.title))</A>")
                } else {
                    line(depth, "<DT><H3>\(SpacesExport.escape(node.title))</H3>")
                    line(depth, "<DL><p>")
                    write(node.children ?? [], depth + 1)
                    line(depth, "</DL><p>")
                }
            }
        }
        line(1, "<DT><H3 PERSONAL_TOOLBAR_FOLDER=\"true\">Bookmarks bar</H3>")
        line(1, "<DL><p>")
        write(roots, 2)
        line(1, "</DL><p>")
        out += "</DL><p>\n"
        return out
    }
}
