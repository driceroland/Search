import AppKit
import Combine
import Foundation
import SwiftUI
import WebKit

// Your own page scripts: .js files in ~/Library/Application Support/Search/Scripts/
// with a standard // ==UserScript== header declaring where they run (@match).
//
// Off by default (Settings › Browsing › Pages › Run your own page scripts).
// Off, Search reads nothing from the folder and injects nothing. On, each
// script runs only on http/https pages matching its @match rules (and not its
// @exclude / @exclude-match rules), never in private tabs and never on
// Search's own internal pages.
//
// Isolation: scripts run in their own WKContentWorld ("Search User Scripts") by
// default, or in the page's world when a script explicitly asks for
// `// @inject-into page` (for example, to wrap fetch/JSON on a video site).
// Neither world has Search's privileged message handlers (Web.world).

/// One compiled URL match or exclude pattern for a user script.
struct UserScriptPattern: Equatable, Sendable {
    let raw: String
    let regexPattern: String
    private let regex: NSRegularExpression

    init?(raw: String, regexPattern: String) {
        guard let compiled = try? NSRegularExpression(pattern: regexPattern, options: []) else {
            return nil
        }
        self.raw = raw
        self.regexPattern = regexPattern
        self.regex = compiled
    }

    static func == (lhs: UserScriptPattern, rhs: UserScriptPattern) -> Bool {
        lhs.raw == rhs.raw && lhs.regexPattern == rhs.regexPattern
    }

    /// Whether a normalized `http(s)://host/path?query` URL matches this pattern.
    func matches(_ normalizedURL: String) -> Bool {
        let range = NSRange(normalizedURL.startIndex..<normalizedURL.endIndex, in: normalizedURL)
        return regex.firstMatch(in: normalizedURL, options: [], range: range) != nil
    }

    /// Normalizes a web URL to `scheme://host/path?query` (lowercased scheme and
    /// host, port omitted, empty path normalized to `/`). Returns nil for
    /// non-http(s) URLs so user scripts never match search://, file://, or data:.
    static func normalized(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        guard let host = url.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        // The path as the page has it (trailing slash and %-escapes kept), as Chrome matches.
        let rawPath = unescapingUnreserved(url.path(percentEncoded: true))
        let path = rawPath.isEmpty ? "/" : rawPath
        let query = url.query(percentEncoded: true).map { "?\($0)" } ?? ""
        return "\(scheme)://\(host)\(path)\(query)"
    }

    /// Decodes the %-escapes of letters, digits, `-`, `_` and `~` in a path, as
    /// Chrome's URL canonicalization does, so `/%61dmin/` meets an `@exclude`
    /// written for `/admin/`. The page-world guard in `wrap` does the same.
    static func unescapingUnreserved(_ path: String) -> String {
        guard path.contains("%") else {
            return path
        }
        let bytes = Array(path.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        func hex(_ b: UInt8) -> UInt8? {
            switch b {
            case 0x30...0x39:
                return b - 0x30
            case 0x41...0x46:
                return b - 0x37
            case 0x61...0x66:
                return b - 0x57
            default:
                return nil
            }
        }
        while i < bytes.count {
            if bytes[i] == 0x25, i + 2 < bytes.count, let hi = hex(bytes[i + 1]), let lo = hex(bytes[i + 2]) {
                let c = hi << 4 | lo
                if (0x30...0x39).contains(c) || (0x41...0x5A).contains(c) || (0x61...0x7A).contains(c)
                    || c == 0x2D || c == 0x5F || c == 0x7E {
                    out.append(c)
                    i += 3
                    continue
                }
            }
            out.append(bytes[i])
            i += 1
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// Parses a Chrome / Greasemonkey `@match` pattern: `<scheme>://<host>/<path>`.
    /// Only `http`, `https`, and `*` (meaning `http` or `https`) schemes are allowed.
    static func match(_ raw: String) -> UserScriptPattern? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("\r"),
              !trimmed.contains("\n"),
              let schemeEnd = trimmed.range(of: "://")
        else {
            return nil
        }

        let schemePart = trimmed[..<schemeEnd.lowerBound].lowercased()
        let schemeRegex: String
        switch schemePart {
        case "http":
            schemeRegex = "http"
        case "https":
            schemeRegex = "https"
        case "*":
            schemeRegex = "https?"
        default:
            return nil
        }

        let remainder = trimmed[schemeEnd.upperBound...]
        guard let slash = remainder.firstIndex(of: "/") else {
            return nil
        }
        let hostPart = remainder[..<slash].lowercased()
        let pathPart = String(remainder[slash...])
        guard !hostPart.isEmpty, !pathPart.isEmpty else {
            return nil
        }

        let hostRegex: String
        if hostPart == "*" {
            hostRegex = "[^/]+"
        } else if hostPart.hasPrefix("*.") {
            let base = String(hostPart.dropFirst(2))
            guard validHost(base) else {
                return nil
            }
            hostRegex = "(?:[^/]+\\.)?" + escapeRegex(base)
        } else {
            guard validHost(hostPart) else {
                return nil
            }
            hostRegex = escapeRegex(hostPart)
        }

        let pathRegex = globToRegex(pathPart)
        return UserScriptPattern(raw: trimmed, regexPattern: "^\(schemeRegex)://\(hostRegex)\(pathRegex)$")
    }

    /// Parses an `@exclude` or `@exclude-match` pattern. Uses `@match` syntax when
    /// valid, otherwise falls back to a standard Greasemonkey `*` URL glob.
    static func exclude(_ raw: String) -> UserScriptPattern? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\r"), !trimmed.contains("\n") else {
            return nil
        }
        if let standard = match(trimmed) {
            return standard
        }

        // Lowercase any literal scheme/host prefix before converting wildcards so
        // exclusions compare consistently against `normalized(_:)`.
        let lowered: String
        if let schemeEnd = trimmed.range(of: "://") {
            let scheme = trimmed[..<schemeEnd.lowerBound].lowercased()
            let afterScheme = trimmed[schemeEnd.upperBound...]
            if let slash = afterScheme.firstIndex(of: "/") {
                let host = afterScheme[..<slash].lowercased()
                let rest = afterScheme[slash...]
                lowered = "\(scheme)://\(host)\(rest)"
            } else {
                lowered = "\(scheme)://\(afterScheme.lowercased())"
            }
        } else {
            lowered = trimmed
        }
        return UserScriptPattern(raw: trimmed, regexPattern: "^\(globToRegex(lowered))$")
    }

    private static func validHost(_ host: String) -> Bool {
        guard !host.isEmpty,
              !host.hasPrefix("."),
              !host.hasSuffix("."),
              !host.contains("..")
        else {
            return false
        }
        return host.unicodeScalars.allSatisfy { scalar in
            (scalar >= "a" && scalar <= "z")
                || (scalar >= "0" && scalar <= "9")
                || scalar == "-" || scalar == "."
        }
    }

    private static func escapeRegex(_ literal: String) -> String {
        NSRegularExpression.escapedPattern(for: literal)
    }

    private static func globToRegex(_ glob: String) -> String {
        var out = ""
        for ch in glob {
            if ch == "*" {
                out += ".*"
            } else {
                out += escapeRegex(String(ch))
            }
        }
        return out
    }
}

/// One validated user script loaded from the Scripts folder.
@MainActor
final class UserScript: Identifiable {
    enum RunAt: String, Equatable, Sendable {
        case documentStart = "document-start"
        case documentEnd = "document-end"
        case documentIdle = "document-idle"

        var injectionTime: WKUserScriptInjectionTime {
            self == .documentStart ? .atDocumentStart : .atDocumentEnd
        }
    }

    enum World: String, Equatable, Sendable {
        case content
        case page

        @MainActor var contentWorld: WKContentWorld {
            self == .page ? .page : UserScripts.world
        }
    }

    struct Header: Equatable, Sendable {
        var name: String?
        var description: String?
        var matches: [UserScriptPattern] = []
        var excludes: [UserScriptPattern] = []
        var runAt: RunAt = .documentEnd
        var noFrames = false
        var world: World = .content
    }

    let id: String
    let file: URL
    let name: String
    let description: String?
    let matches: [UserScriptPattern]
    let excludes: [UserScriptPattern]
    let runAt: RunAt
    let noFrames: Bool
    let world: World
    let source: String
    let wrapped: String
    let script: WKUserScript

    init(id: String, file: URL, header: Header, source: String) {
        self.id = id
        self.file = file
        let fallback = file.deletingPathExtension().lastPathComponent
        self.name = header.name.flatMap { $0.isEmpty ? nil : $0 } ?? fallback
        self.description = header.description.flatMap { $0.isEmpty ? nil : $0 }
        self.matches = header.matches
        self.excludes = header.excludes
        self.runAt = header.runAt
        self.noFrames = header.noFrames
        self.world = header.world
        self.source = source
        // A page-world script shares the page's built-ins, which the page can
        // replace once its own scripts run. So its @match check always runs
        // at document start, before any of the page's script, with the
        // built-ins it needs taken then; one asking for document-end or
        // -idle then waits for DOMContentLoaded, and runs in the main frame
        // only, never in another site's frame.
        let deferred = header.world == .page && header.runAt != .documentStart
        self.wrapped = Self.wrap(source, matches: header.matches, excludes: header.excludes, deferred: deferred)
        self.script = WKUserScript(
            source: self.wrapped,
            injectionTime: deferred ? .atDocumentStart : header.runAt.injectionTime,
            forMainFrameOnly: Self.mainFrameOnly(header),
            in: header.world.contentWorld
        )
    }

    /// Main frame only with @noframes, and for a page-world script unless it
    /// runs at document start (where its check runs before the page's script).
    nonisolated static func mainFrameOnly(_ header: Header) -> Bool {
        header.noFrames || (header.world == .page && header.runAt != .documentStart)
    }

    /// Whether this script should run on `url`.
    func matches(_ url: URL?) -> Bool {
        guard let url, let target = UserScriptPattern.normalized(url) else {
            return false
        }
        guard matches.contains(where: { $0.matches(target) }) else {
            return false
        }
        return !excludes.contains(where: { $0.matches(target) })
    }

    /// Parses the `// ==UserScript==` ... `// ==/UserScript==` metadata block.
    nonisolated static func parseHeader(from source: String) -> Header {
        var header = Header()
        var inside = false
        for rawLine in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if !inside {
                if line == "// ==UserScript==" {
                    inside = true
                }
                continue
            }
            if line == "// ==/UserScript==" {
                break
            }
            guard line.hasPrefix("//") else {
                continue
            }
            let comment = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
            guard comment.hasPrefix("@") else {
                continue
            }
            let rest = comment.dropFirst()
            let keyEnd = rest.firstIndex(where: { $0 == " " || $0 == "\t" }) ?? rest.endIndex
            let key = rest[..<keyEnd].lowercased()
            let value = rest[keyEnd...].trimmingCharacters(in: .whitespaces)

            switch key {
            case "name":
                if !value.isEmpty {
                    header.name = value
                }
            case "description":
                if !value.isEmpty {
                    header.description = value
                }
            case "match":
                if let pattern = UserScriptPattern.match(value) {
                    header.matches.append(pattern)
                }
            case "exclude-match":
                if let pattern = UserScriptPattern.match(value) {
                    header.excludes.append(pattern)
                }
            case "exclude":
                if let pattern = UserScriptPattern.exclude(value) {
                    header.excludes.append(pattern)
                }
            case "run-at":
                if let timing = RunAt(rawValue: value.lowercased()) {
                    header.runAt = timing
                }
            case "noframes":
                header.noFrames = true
            case "inject-into":
                switch value.lowercased() {
                case "page":
                    header.world = .page
                case "content", "auto":
                    header.world = .content
                default:
                    break
                }
            default:
                break
            }
        }
        return header
    }

    /// Wraps user code with a runtime `location` check so cross-origin subframes
    /// and server redirects never execute a script outside its declared @match
    /// and @exclude rules, and isolates top-level declarations in a function scope.
    ///
    /// The check takes the built-ins it uses (RegExp, its test, Reflect.apply,
    /// toLowerCase, addEventListener) first thing and calls only those, with
    /// plain loops rather than Array methods, so a page that replaces them
    /// later can't change the answer. `deferred`: the check runs now (document
    /// start) and the script itself at DOMContentLoaded, for page-world
    /// scripts that asked for document-end or -idle.
    nonisolated static func wrap(
        _ source: String,
        matches: [UserScriptPattern],
        excludes: [UserScriptPattern],
        deferred: Bool = false
    ) -> String {
        let matchJSON = jsonArray(matches.map(\.regexPattern))
        let excludeJSON = jsonArray(excludes.map(\.regexPattern))
        return """
        (function () {
          var __R = RegExp, __test = RegExp.prototype.test, __apply = Reflect.apply,
              __lower = String.prototype.toLowerCase;
          var __on = typeof EventTarget === 'function' ? EventTarget.prototype.addEventListener : null;
          var __replace = String.prototype.replace, __char = String.fromCharCode, __int = parseInt;
          // %-escaped letters, digits, - _ ~ read as themselves, as in unescapingUnreserved.
          var __plain = function (path) {
            return __apply(__replace, path, [new __R('%([0-9A-Fa-f]{2})', 'g'), function (m, h) {
              var c = __int(h, 16);
              return (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
                || c === 45 || c === 95 || c === 126 ? __char(c) : m;
            }]);
          };
          var __any = function (list, u) {
            for (var i = 0; i < list.length; i++) { if (__apply(__test, new __R(list[i]), [u])) return true; }
            return false;
          };
          var __p = __apply(__lower, '' + (location.protocol || ''), []);
          if (__p !== 'http:' && __p !== 'https:') return;
          var __h = __apply(__lower, '' + (location.hostname || ''), []);
          if (!__h) return;
          var __u = __p + '//' + __h + __plain('' + (location.pathname || '/')) + (location.search || '');
          if (!__any(\(matchJSON), __u)) return;
          if (__any(\(excludeJSON), __u)) return;
          var __run = function () {
            (function () {
        \(source)
            })();
          };
          if (\(deferred ? "true" : "false") && typeof document === 'object' && document.readyState === 'loading' && __on) {
            __apply(__on, document, ['DOMContentLoaded', __run, { once: true, capture: true }]);
          } else {
            __run();
          }
        })();
        """
    }

    private nonisolated static func jsonArray(_ items: [String]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: items, options: []),
              let json = String(data: data, encoding: .utf8)
        else {
            return "[]"
        }
        return json
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}

/// Manages user-provided page scripts stored in `Store.folder/Scripts`.
@MainActor
final class UserScripts: ObservableObject {
    static let shared = UserScripts(folder: UserScripts.folder)

    /// `~/Library/Application Support/Search/Scripts` in normal runs, and an
    /// isolated `Scripts` folder inside the test world under `Store.testing`.
    static var folder: URL {
        Store.folder.appendingPathComponent("Scripts", isDirectory: true)
    }

    /// Dedicated isolated world for user scripts — completely separate from
    /// `Web.world`, so user scripts never see Search's privileged handlers.
    static let world = WKContentWorld.world(name: "Search User Scripts")

    /// Maximum size of a single user script file (1 MiB).
    nonisolated static let sizeLimit = 1_048_576

    struct Skipped: Identifiable, Equatable, Sendable {
        let id: String
        let reason: String
    }

    /// Settings › Browsing › Pages › Run your own page scripts. Off by default.
    var on = false {
        didSet {
            guard on != oldValue else {
                return
            }
            if on {
                reload()
            } else {
                loaded = []
                skipped = []
                changed.send()
            }
        }
    }

    @Published private(set) var loaded: [UserScript] = []
    @Published private(set) var skipped: [Skipped] = []

    /// Fires whenever scripts are toggled on/off or reloaded, so open tabs rearm.
    let changed = PassthroughSubject<Void, Never>()

    let directory: URL

    init(folder: URL) {
        self.directory = folder
    }

    /// At most this many `.js` files are read from the folder; the rest are
    /// listed as one skipped line.
    nonisolated static let fileLimit = 100

    /// One file read and parsed off the main thread, before its WKUserScript is made.
    struct Found: Sendable {
        let id: String
        let file: URL
        let header: UserScript.Header
        let source: String
    }

    /// Bumped on every reload, so a slower, older scan never lands over a newer one.
    private var generation = 0

    /// Scans `directory` for `.js` files with valid `@match` headers, off the
    /// main thread (at most `fileLimit` files), then swaps the list in.
    /// Awaiting the returned task waits for the swap (tests).
    @discardableResult
    func reload() -> Task<Void, Never> {
        generation += 1
        let mine = generation
        guard on else {
            loaded = []
            skipped = []
            changed.send()
            return Task {}
        }
        let directory = directory
        return Task { [weak self] in
            let (found, skippedNow) = await Task.detached(priority: .utility) {
                Self.scan(directory)
            }.value
            guard let self, self.on, self.generation == mine else {
                return
            }
            self.loaded = found.map { UserScript(id: $0.id, file: $0.file, header: $0.header, source: $0.source) }
            self.skipped = skippedNow
            self.changed.send()
        }
    }

    /// Reads the folder: no main actor, no UI.
    nonisolated static func scan(_ directory: URL) -> ([Found], [Skipped]) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else {
            return ([], [])
        }

        let rootResolved = directory.resolvingSymlinksInPath().standardizedFileURL.path
        let rootPrefix = rootResolved.hasSuffix("/") ? rootResolved : rootResolved + "/"

        let urls = (try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        let scripts = urls
            .filter { $0.pathExtension.lowercased() == "js" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        var found: [Found] = []
        var skipped: [Skipped] = []

        for file in scripts.prefix(fileLimit) {
            let name = file.lastPathComponent

            let resolved = file.resolvingSymlinksInPath().standardizedFileURL
            guard resolved.path.hasPrefix(rootPrefix) else {
                skipped.append(Skipped(id: name, reason: "Link points outside Scripts folder"))
                continue
            }

            let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else {
                continue
            }

            if let size = values?.fileSize, size > sizeLimit {
                skipped.append(Skipped(id: name, reason: "Larger than 1 MB"))
                continue
            }

            guard let data = try? Data(contentsOf: resolved),
                  data.count <= sizeLimit,
                  let source = String(data: data, encoding: .utf8)
            else {
                skipped.append(Skipped(id: name, reason: "Couldn't read as UTF-8 text"))
                continue
            }

            let header = UserScript.parseHeader(from: source)
            guard !header.matches.isEmpty else {
                skipped.append(Skipped(id: name, reason: "No valid @match rule"))
                continue
            }

            found.append(Found(id: name, file: resolved, header: header, source: source))
        }
        if scripts.count > fileLimit {
            let more = scripts.count - fileLimit
            skipped.append(Skipped(
                id: "\(more) more file\(more == 1 ? "" : "s")",
                reason: "Only the first \(fileLimit) scripts are read"
            ))
        }
        return (found, skipped)
    }

    /// Matching `WKUserScript`s for a non-private tab loading `url`.
    /// Returns nothing when disabled, for private tabs, or for non-http(s) URLs.
    func scripts(for url: URL?, shy: Bool = false) -> [WKUserScript] {
        guard on, !shy, let url else {
            return []
        }
        return loaded.filter { $0.matches(url) }.map(\.script)
    }

    /// Creates the Scripts folder if needed and opens it in Finder.
    func openFolder() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(directory)
    }
}

/// Settings › Browsing › Pages › Run your own page scripts.
struct UserScriptsControl: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject private var scripts = UserScripts.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Switch(on: $prefs.userScripts)
                Pill("Open Folder") { scripts.openFolder() }
                if prefs.userScripts {
                    Pill("Reload") { scripts.reload() }
                }
                Spacer(minLength: 0)
            }
            if prefs.userScripts {
                if scripts.loaded.isEmpty, scripts.skipped.isEmpty {
                    Caption(
                        "No scripts found. Put .js files with a // @match header in the Scripts folder, then Reload."
                    )
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(scripts.loaded) { item in
                            HStack(spacing: 6) {
                                Text(item.name)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                Text(summary(for: item))
                                    .font(.system(size: 11))
                                    .foregroundStyle(Palette.muted)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        ForEach(scripts.skipped) { item in
                            HStack(spacing: 6) {
                                Text(item.id)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                                    .lineLimit(1)
                                Text("Skipped: \(item.reason)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Palette.muted)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .onAppear {
            if prefs.userScripts {
                scripts.reload()
            }
        }
    }

    private func summary(for item: UserScript) -> String {
        let first = item.matches.first?.raw ?? ""
        let count = item.matches.count
        let matchText = count == 1 ? first : "\(first) +\(count - 1)"
        return item.world == .page ? "\(matchText) · page" : matchText
    }
}
