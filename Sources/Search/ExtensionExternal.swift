import Foundation

// A website talking to an extension that lists it (#496).
//
// An extension's manifest can name websites under `externally_connectable`,
// and those pages may send it messages: claude.ai hands Claude in Chrome its
// sign-in that way, with chrome.runtime.sendMessage(extensionId, …). WebKit
// already does the work: it puts a `browser.runtime` in the page's own world,
// and what a listed page sends reaches the extension's
// runtime.onMessageExternal with the page's origin and address as the sender
// (a page that isn't listed is answered with nothing). What it doesn't do is
// name it `chrome`, the name every page written for Chrome calls.
//
// WebKit gives every page that `browser` once any extension is loaded, so the
// name can't simply follow it: a `chrome` on every site would tell them all
// this is Chrome. Only a page some loaded extension lists, by the same rules
// as Chrome's match patterns, gets `chrome.runtime` — the same two calls,
// with Chrome's callbacks as well as promises — and only if it has no
// `chrome` of its own. The list is read again for every page that loads.
//
// A message for an extension that isn't there, or doesn't list the page,
// fails as in Chrome ("Receiving end does not exist") instead of going to
// WebKit, which answers it with nothing. claude.ai's sign-in tries Anthropic's
// own build of Claude in Chrome first and takes any answer but a refusal for
// done: given nothing, it never asked the real one and spun for good.

//
// Recall's website picks the name it calls its extension by from the browser's
// user agent, so in Search it calls the one inside its Safari app, heard
// nothing, and said the extension isn't installed (idea 1159). `SafariName`.

enum ExtensionExternal {
    /// A site that asks for its Safari extension, by the name Safari gives it,
    /// though the one installed here is the same maker's from the Chrome Web
    /// Store. On that origin alone, a message to that one name goes to the
    /// store's extension, when it is installed from there, on, and lists the
    /// page itself: it hears what it would have heard had the site called it
    /// by its own id, and nothing else changes.
    struct SafariName: Equatable {
        let origin: String
        let safari: String
        let store: String
    }

    nonisolated static let safariNames = [
        SafariName(origin: "https://app.recall.it", safari: "com.wiki.recall.SafariExtension.Extension (25UGTC8NG3)",
                   store: "ldbooahljamnocpaahaidnmlgfklbben"),
    ]

    /// Those whose extension is among `ids`: from the store, on and loaded.
    nonisolated static func safariNames(for ids: Set<String>) -> [SafariName] {
        safariNames.filter { ids.contains($0.store) }
    }

    /// The `externally_connectable` patterns of every extension loaded now,
    /// those Chrome would take and no others, by the extension's id.
    @available(macOS 15.4, *)
    @MainActor static func listings(for owner: Extensions) -> [String: [String]] {
        var found: [String: [String]] = [:]
        for (id, context) in owner.contexts {
            let patterns = patterns(in: context.webExtension.manifest)
            if !patterns.isEmpty { found[id] = Array(Set(patterns)).sorted() }
        }
        return found
    }

    nonisolated static func patterns(in manifest: [String: Any]) -> [String] {
        let listed = manifest["externally_connectable"] as? [String: Any]
        return ((listed?["matches"] as? [String]) ?? []).filter(allowed)
    }

    /// The extensions a page still needs before it can start loading.
    nonisolated static func pendingIDs(for url: URL, in listings: [String: [String]]) -> Set<String> {
        Set(listings.compactMap { id, patterns in patterns.contains { lists($0, url) } ? id : nil })
    }

    /// Keep this in step with `listed` below. WebKit's location omits a
    /// default port, uses an escaped path and query, and leaves out the fragment.
    nonisolated static func lists(_ pattern: String, _ url: URL) -> Bool {
        guard let separator = pattern.range(of: "://"),
              let pathStart = pattern[separator.upperBound...].firstIndex(of: "/"),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let hostname = url.host?.lowercased(), !hostname.isEmpty,
              let address = URLComponents(url: url, resolvingAgainstBaseURL: true)
        else { return false }
        let wantedScheme = pattern[..<separator.lowerBound]
        guard wantedScheme == "*" || wantedScheme == scheme else { return false }

        var host = pattern[separator.upperBound..<pathStart]
        let defaultPort = scheme == "https" ? 443 : 80
        if let colon = host.lastIndex(of: ":"), colon > host.startIndex,
           host.lastIndex(of: "]").map({ $0 < colon }) ?? true {
            let port = host[host.index(after: colon)...]
            if !port.isEmpty, port != "*" {
                guard let actual = address.port, actual != defaultPort, port == String(actual) else { return false }
            }
            host = host[..<colon]
        }
        let here = hostname.contains(":") ? "[" + hostname + "]" : hostname
        if host.hasPrefix("*.") {
            let base = host.dropFirst(2)
            guard base.contains("."), here == base || here.hasSuffix("." + base) else { return false }
        } else if host != here {
            return false
        }

        let path = address.percentEncodedPath.isEmpty ? "/" : address.percentEncodedPath
        let query = address.percentEncodedQuery.flatMap { $0.isEmpty ? nil : "?" + $0 } ?? ""
        let target = path + query
        let glob = pattern[pathStart...].split(separator: "*", omittingEmptySubsequences: false)
        guard glob.count > 1 else { return target == pattern[pathStart...] }

        // Find the literal pieces in order. Each star can cover any gap.
        let prefix = glob[0], suffix = glob[glob.count - 1]
        guard target.hasPrefix(prefix) else { return false }
        let afterPrefix = target.dropFirst(prefix.count)
        guard afterPrefix.hasSuffix(suffix) else { return false }
        var between = afterPrefix.dropLast(suffix.count)
        for piece in glob.dropFirst().dropLast() where !piece.isEmpty {
            guard let found = between.range(of: piece, options: .literal) else { return false }
            between = between[found.upperBound...]
        }
        return true
    }

    /// Chrome refuses a pattern for every site (`*://*/*`) and a wildcard
    /// over a whole top-level domain (`*.com`): a wildcard needs a domain
    /// with a dot in it, which fails closed where Chrome reads the public
    /// suffix list. Google's sites are left out too: a page there with a
    /// partial `chrome` and a Safari name is what its sign-in and reCAPTCHA
    /// look for to turn a browser away, the reason Search keeps its own
    /// names out of pages (and nothing that needs this lives there).
    nonisolated static func allowed(_ pattern: String) -> Bool {
        guard let start = pattern.range(of: "://") else { return false }
        let scheme = pattern[..<start.lowerBound]
        guard ["*", "http", "https"].contains(scheme) else { return false }
        let rest = pattern[start.upperBound...]
        var host = String(rest.prefix { $0 != "/" }).lowercased()
        guard rest.dropFirst(host.count).hasPrefix("/") else { return false }
        if let colon = host.lastIndex(of: ":"), !host.hasSuffix("]") { host = String(host[..<colon]) }
        guard host != "*", !host.isEmpty else { return false }
        if host.hasPrefix("*.") {
            let base = host.dropFirst(2)
            guard base.contains("."), !base.contains("*") else { return false }
        } else if host.contains("*") {
            return false
        }
        let labels = host.split(separator: ".")
        return !labels.dropLast().contains("google")
    }

    /// For the page about to load, in its own world before any of its
    /// scripts; nil with nothing listed anywhere.
    @available(macOS 15.4, *)
    @MainActor static func script(for owner: Extensions) -> String? {
        let store = Set(owner.installed.filter { $0.fromStore && $0.enabled && owner.contexts[$0.id] != nil }.map(\.id))
        return script(listings: listings(for: owner), names: safariNames(for: store))
    }

    nonisolated static func script(listings found: [String: [String]], names: [SafariName]) -> String? {
        let called = names.map { ["origin": $0.origin, "safari": $0.safari, "store": $0.store] }
        guard !found.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: found, options: .sortedKeys),
              let list = String(data: data, encoding: .utf8),
              let named = try? JSONSerialization.data(withJSONObject: called, options: .sortedKeys),
              let names = String(data: named, encoding: .utf8)
        else { return nil }
        return """
        (function (listings, names) {
          var made = window.browser, runtime = made && made.runtime;
          if (typeof window.chrome !== 'undefined' || !runtime || typeof runtime.sendMessage !== 'function') return;
          // Chrome's match patterns: scheme, host, then path. A host with a
          // port matches that port only; one without, any.
          var glob = function (text) {
            return new RegExp('^' + text.replace(/[.+?^${}()|[\\]\\\\]/g, '\\\\$&').replace(/\\*/g, '.*') + '$');
          };
          var listed = function (pattern) {
            var parts = /^(\\*|https?):\\/\\/([^\\/]+)(\\/.*)$/.exec(pattern);
            if (!parts) return false;
            var scheme = location.protocol.slice(0, -1);
            if (parts[1] === '*' ? scheme !== 'http' && scheme !== 'https' : parts[1] !== scheme) return false;
            var host = parts[2], port = '';
            var colon = host.lastIndexOf(':');
            if (colon > 0 && host.indexOf(']') < colon) { port = host.slice(colon + 1); host = host.slice(0, colon); }
            if (port && port !== '*' && port !== location.port) return false;
            var here = location.hostname;
            if (host.indexOf('*.') === 0) {
              var base = host.slice(2);
              if (base.indexOf('.') < 0) return false;
              if (here !== base && here.slice(-base.length - 1) !== '.' + base) return false;
            } else if (host !== here) return false;
            return glob(parts[3]).test(location.pathname + location.search);
          };
          // The extensions that list this page: the only ones it can reach.
          var reached = Object.keys(listings).filter(function (id) { return listings[id].some(listed); });
          if (!reached.length) return;
          // A site asking for its Safari extension by name (SafariName): the
          // store's, if it lists this page. Such a site calls `browser`.
          names.forEach(function (name) {
            if (location.origin !== name.origin || reached.indexOf(name.store) < 0) return;
            var send = runtime.sendMessage;
            var renamed = function () {
              var args = Array.prototype.slice.call(arguments);
              if (args[0] === name.safari) args[0] = name.store;
              return send.apply(runtime, args);
            };
            try { Object.defineProperty(runtime, 'sendMessage', { value: renamed, configurable: true, writable: true, enumerable: true }); } catch (e) {}
          });
          var chromeRuntime = {
            sendMessage: function (id, message, options, callback) {
              if (typeof options === 'function') { callback = options; options = undefined; }
              var sent = reached.indexOf(id) < 0
                ? Promise.reject(new Error('Could not establish connection. Receiving end does not exist.'))
                : options === undefined ? runtime.sendMessage(id, message) : runtime.sendMessage(id, message, options);
              if (typeof callback !== 'function') return sent;
              Promise.resolve(sent).then(function (reply) { callback(reply); }, function (error) {
                chromeRuntime.lastError = { message: String(error && error.message || error) };
                try { callback(); } finally { delete chromeRuntime.lastError; }
              });
            }
          };
          if (typeof runtime.connect === 'function') {
            chromeRuntime.connect = function () { return runtime.connect.apply(runtime, arguments); };
          }
          try {
            Object.defineProperty(window, 'chrome', {
              value: { runtime: chromeRuntime }, configurable: true, writable: true, enumerable: false
            });
          } catch (e) {}
        })(\(list), \(names));
        """
    }
}
