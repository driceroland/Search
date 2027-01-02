import AppKit
import AVFoundation
import WebKit
import Combine
import NaturalLanguage
import UserNotifications
import IOKit.pwr_mgt
import CryptoKit

// The Chrome APIs WebKit doesn't have, filled in by the browser itself.
//
// Safari's extension engine covers tabs, storage, scripting, request rules,
// cookies, menus, alarms and messaging. Chrome extensions also reach for
// bookmarks, history, downloads, the side panel, offscreen documents, tab
// groups and OAuth — and fall over when those are undefined.
//
// So when an extension is installed, a small script is put at the front of
// its background and of every page it ships: `chrome.bookmarks` and the rest
// are defined there, and every call becomes a native message to this app,
// which answers from its own bookmarks, history and downloads. To the
// extension it looks like Chrome. The files are changed after the store's
// signature has been checked, and only by adding — but for request rules
// WebKit would carry out beyond the sites they name, which are taken out
// (see misreadByWebKit), and those past the number it holds (see fitRules).

@available(macOS 15.4, *)
@MainActor
enum ExtensionShims {
    /// The name native messages to the browser itself go to.
    static let application = "search"
    nonisolated static let file = "search-shim.js"
    nonisolated static let backgroundEntry = "search-background-entry.js"
    /// What content scripts carry instead: the shim up to the point where a
    /// content script's run of it returns, so the same code with nothing
    /// after it. A frame parses whatever its content scripts carry, every
    /// time it loads, once for each entry that names it; the whole shim is
    /// 230 KB, almost all of it for the worker and the extension's pages,
    /// and a content script never runs a line of that part (see contentShim).
    nonisolated static let contentFile = "search-shim-content.js"
    nonisolated static let contentEnd = "/* Search: a content script's shim ends here */"
    /// Search's passkey patch, put first in every script an extension runs in
    /// a page's own world (see Passkeys.swift, and `first` in the script).
    nonisolated static let passkeys = "search-passkeys.js"
    /// Written after the passkey patch in an extension's copy of it, so a
    /// page's own world gets it only where an extension runs a script there.
    /// WebKit has no requestIdleCallback (reverted, bug 287681), Chrome gives
    /// every page one, and the isolated worlds' fallback in `script` never
    /// reaches this world: Video Speed Controller's page script hands each
    /// DOM change to it, and threw on every one (#2442).
    nonisolated static let pageIdle = """
    (function () {
      if (typeof window.requestIdleCallback === 'function') return;
      var pending = new Set();
      window.requestIdleCallback = function (callback) {
        var id = setTimeout(function () {
          pending.delete(id);
          var start = Date.now();
          callback({ didTimeout: false, timeRemaining: function () { return Math.max(0, 50 - (Date.now() - start)); } });
        }, 1);
        pending.add(id);
        return id;
      };
      window.cancelIdleCallback = function (id) {
        if (pending.delete(id)) clearTimeout(id);
      };
    })();

    """
    /// Put before a file an extension injects with scripting.executeScript
    /// in its isolated world, where no shim runs: only `storageGuard`.
    nonisolated static let guardFile = "search-guard.js"
    /// What the guard file leaves as its result, by which its entries are
    /// told from the extension's own in what executeScript answers.
    nonisolated static let guardMark = "__search-guard__"
    /// The first line of a worker that already carries the shim.
    nonisolated static let marker = "/* Search: Chrome APIs WebKit lacks, filled in (ExtensionShims.swift) */"
    nonisolated static let ender = "/* Search: end of shim */"

    // MARK: - at install

    /// Written beside a prepared extension: which shim it carries. The same
    /// one needs nothing redone, which matters at launch — preparing reads
    /// every script and page an extension ships.
    nonisolated static let stamp = ".search-shim"
    /// Raised when `prepare` changes what it does to a package, so that
    /// extensions prepared before are prepared again.
    nonisolated private static let preparation = "14"
    nonisolated static let version: String = {
        SHA256.hash(data: Data((script + PasskeyRelay.page + pageIdle + preparation).utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() + (Store.testing ? "-test" : "")
    }()

    /// Chrome's least for a Manifest V3 extension's own pages, whatever its
    /// manifest asks: scripts only from the package, WebAssembly allowed.
    nonisolated static let minimumPagesPolicy = "script-src 'self' 'wasm-unsafe-eval'; object-src 'self'"

    /// A Manifest V3 manifest with its pages' policy held to that minimum,
    /// as Chrome holds it. WebKit uses the manifest's policy as it is, and
    /// one that names no script-src restricts no script. A policy already
    /// within the minimum is left alone; any other gets the minimum beside
    /// it, as a second policy a page has to satisfy as well, as Chrome adds
    /// its own.
    nonisolated static func holdingPagesPolicy(_ manifest: [String: Any]) -> [String: Any] {
        guard (manifest["manifest_version"] as? Int) == 3 else { return manifest }
        let held = { (policy: String) -> String in
            if policy.hasSuffix(", " + minimumPagesPolicy) || withinMinimum(policy) { return policy }
            let given = policy.trimmingCharacters(in: .whitespacesAndNewlines)
            return given.isEmpty ? minimumPagesPolicy : given + ", " + minimumPagesPolicy
        }
        var manifest = manifest
        if let policy = manifest["content_security_policy"] as? String {
            manifest["content_security_policy"] = held(policy)
        } else if var policies = manifest["content_security_policy"] as? [String: Any],
                  let policy = policies["extension_pages"] as? String {
            policies["extension_pages"] = held(policy)
            manifest["content_security_policy"] = policies
        }
        return manifest
    }

    /// One policy, with a script-src, whose script directives allow only
    /// what Chrome's minimum does, or a local server, as Chrome lets a
    /// package in development.
    nonisolated static func withinMinimum(_ policy: String) -> Bool {
        guard !policy.contains(",") else { return false }
        let scripts: Set = ["script-src", "script-src-elem", "script-src-attr", "worker-src", "object-src"]
        let allowed: Set = ["'self'", "'wasm-unsafe-eval'", "'none'", "'inline-speculation-rules'"]
        let local = #/https?://(localhost|127\.0\.0\.1)(:(\d+|\*))?/?/#
        let directives = policy.split(separator: ";").map { $0.split(whereSeparator: \.isWhitespace).map { $0.lowercased() } }
        guard directives.contains(where: { $0.first == "script-src" }) else { return false }
        return directives.allSatisfy { words in
            guard let name = words.first, scripts.contains(name) else { return true }
            return words.dropFirst().allSatisfy { allowed.contains($0) || $0.wholeMatch(of: local) != nil }
        }
    }

    /// `fresh`: a package just unpacked or copied in. What only Search writes
    /// beside an extension — which permissions it added, which shim it
    /// carries — is Search's to say, never the package's: anything by those
    /// names that came inside it goes before a word of it is read.
    nonisolated static func prepare(_ folder: URL, id: String? = nil, fresh: Bool = false, workerGeneration: Int = 0) throws {
        let files = FileManager.default
        if fresh {
            for name in [stamp, ".search-added"] { try? files.removeItem(at: folder.appendingPathComponent(name)) }
        }
        let stampURL = folder.appendingPathComponent(stamp)
        let revision = version + "-worker-\(workerGeneration)"
        if (try? String(contentsOf: stampURL, encoding: .utf8)) == revision { return }
        defer { try? revision.write(to: stampURL, atomically: true, encoding: .utf8) }
        let manifestURL = folder.appendingPathComponent("manifest.json")
        guard var manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any]
        else { throw Crx.Refused.unpack }

        let script = shim(for: folder).replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: String(workerGeneration))
        try script.write(to: folder.appendingPathComponent(file), atomically: true, encoding: .utf8)
        try contentShim(script).write(to: folder.appendingPathComponent(contentFile), atomically: true, encoding: .utf8)
        try (PasskeyRelay.page + "\n" + pageIdle).write(to: folder.appendingPathComponent(passkeys), atomically: true, encoding: .utf8)
        try (storageGuard + "\"\(guardMark)\";\n").write(to: folder.appendingPathComponent(guardFile), atomically: true, encoding: .utf8)
        if ExtensionDevtools.page(in: manifest) != nil {
            try withShim(ExtensionDevtools.probePage).write(to: folder.appendingPathComponent(ExtensionDevtools.probeFile),
                                                           atomically: true, encoding: .utf8)
        }

        // Native messaging is how the shim reaches the browser; user scripts
        // are carried out through WebKit's registered content scripts, which
        // need scripting. What is added is written down, so the extension is
        // described by what it asked for, not by what Search gave it.
        var permissions = manifest["permissions"] as? [Any] ?? []
        let asked = Set(permissions.compactMap { $0 as? String })
        var added = (try? JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(".search-added")))) as? [String] ?? []
        for needed in ["nativeMessaging"] + (asked.contains("userScripts") ? ["scripting"] : []) where !asked.contains(needed) {
            permissions.append(needed)
            added.append(needed)
        }
        manifest["permissions"] = permissions
        if let data = try? JSONSerialization.data(withJSONObject: Array(Set(added)).sorted()) {
            try? data.write(to: folder.appendingPathComponent(".search-added"))
        }

        // The background, whichever kind it is, gets the shim first. A
        // classic service worker gets it written at the top of its own file;
        // a module one imports it first, as its imports run before anything
        // written above them.
        if var background = manifest["background"] as? [String: Any] {
            // A manifest is not a way out of its own package: a worker path
            // that resolves outside the folder, or is a link, is left alone.
            if let worker = background["service_worker"] as? String { unlink(worker, in: folder) }
            if let worker = background["service_worker"] as? String,
               let path = inside(worker, of: folder) {
                if var source = try? String(contentsOf: path, encoding: .utf8) {
                    // Already carrying one: take the old one off, so a newer
                    // Search puts its newer shim in its place.
                    if source.hasPrefix(marker), let end = source.range(of: ender) {
                        source = String(source[end.upperBound...]).trimmingPrefix("\n").description
                    }
                    // A copy from before there was an end marker: it ends
                    // where its function does, the first `})();` that
                    // starts a line.
                    while source.hasPrefix(marker), let end = source.range(of: "\n})();\n") {
                        source = String(source[end.upperBound...])
                    }
                    let first = "import \"/\(file)\";\n"
                    while source.hasPrefix(first) { source.removeFirst(first.count) }
                    let module = (background["type"] as? String) == "module"
                    try (module ? first + source : marker + "\n" + script + "\n" + ender + "\n" + source).write(to: path, atomically: true, encoding: .utf8)
                    let scripts = background["scripts"] as? [String]
                    if manifest["manifest_version"] as? Int == 3,
                       background["scripts"] == nil || (module && (scripts == [file, worker] || scripts == [file, backgroundEntry])),
                       background["page"] == nil, background["preferred_environment"] == nil,
                       !worker.hasPrefix("//"), worker.wholeMatch(of: #/[A-Za-z0-9_.\/-]+/#) != nil,
                       needsKeyStorage(source, id: id) {
                        if module {
                            // Older WebKit runs the next generated script even
                            // if the shim threw. Do not list the entry module
                            // where WebKit can evaluate it independently.
                            let entry = "/" + worker.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                            let guardModule = """
                            import "/\(file)";
                            if (globalThis.chrome?.extension?.getBackgroundPage() === globalThis)
                                await import("\(entry)");
                            """
                            try guardModule.write(to: folder.appendingPathComponent(backgroundEntry), atomically: true, encoding: .utf8)
                            background["scripts"] = [backgroundEntry]
                        } else {
                            background["scripts"] = [worker]
                        }
                    }
                }
            }
            // Scripts, alone or beside a worker — WebKit runs them as a page
            // when a manifest names both.
            if var scripts = background["scripts"] as? [String] {
                if scripts.first != file { scripts.insert(file, at: 0) }
                background["scripts"] = scripts
            }
            manifest["background"] = background
        }

        // Content scripts too — there only Chrome's behaviour is mended, so
        // they carry only the part of the shim a content script runs
        // (contentShim). One that runs in the page's own world has Search's
        // passkey patch before it instead: a password manager's there keeps
        // a reference to navigator.credentials as it finds it, and that has
        // to be Search's, not WebKit's (see Passkeys.swift). It used to carry
        // the shim as well, which a page's world has no extension APIs for:
        // the shim returned at its first check, after every frame of every
        // page had parsed all of it.
        //
        // Entries that run in the same place at the same time share one copy
        // rather than each carrying its own: WebKit parses a content script
        // once per entry per frame, and even a content script's part of the
        // shim is 70 KB, so a manifest with three <all_urls> entries paid for
        // it three times in every frame of a page. Only `matches` is pooled, and only between entries
        // that agree on everything else, so the shared copy never reaches a
        // page the extension's own scripts would not: Catppuccin's one entry
        // names eight forges, and would otherwise have carried the shim
        // everywhere.
        //
        // An entry with nothing to share keeps the copy inside it, as before.
        // Lifting it out would leave two entries where the manifest had one,
        // and an entry of its own costs a page a little even when it carries
        // nothing new.
        //
        // The shared entries go first, which is what puts the shim before the
        // scripts it is there for: WebKit runs a frame's entries in manifest
        // order within a `run_at`, in the page's own world as in an isolated
        // one.
        if let entries = manifest["content_scripts"] as? [[String: Any]] {
            // What an earlier preparation left: its shared entries, and its
            // copies inside the extension's own. Both come off first, so a
            // newer shim takes an older one's place instead of stacking on
            // it.
            var own: [[String: Any]] = []
            for var entry in entries {
                guard var js = entry["js"] as? [String] else { own.append(entry); continue }
                if entry["css"] == nil, [[file], [passkeys, file], [contentFile], [passkeys, contentFile]].contains(js) { continue }
                js.removeAll { $0 == file || $0 == contentFile || $0 == passkeys }
                if js.isEmpty, entry["css"] == nil { continue }
                entry["js"] = js
                own.append(entry)
            }

            // Grouped by everything that decides where and when an entry
            // runs. An unknown key counts, so a manifest Search does not
            // understand yet groups on its own rather than being pooled on a
            // guess.
            func place(_ entry: [String: Any]) -> String {
                var place = entry
                for key in ["matches", "js", "css"] { place.removeValue(forKey: key) }
                guard let data = try? JSONSerialization.data(withJSONObject: place, options: [.sortedKeys]),
                      let key = String(data: data, encoding: .utf8)
                else { return UUID().uuidString }
                return key
            }

            var order: [String] = []
            var pools: [String: (place: [String: Any], matches: [String], count: Int)] = [:]
            for entry in own where entry["js"] is [String] {
                let key = place(entry)
                if pools[key] == nil {
                    order.append(key)
                    var bare = entry
                    for name in ["matches", "js", "css"] { bare.removeValue(forKey: name) }
                    pools[key] = (bare, [], 0)
                }
                pools[key]?.count += 1
                for match in entry["matches"] as? [String] ?? [] where !(pools[key]?.matches.contains(match) ?? true) {
                    pools[key]?.matches.append(match)
                }
            }

            let shared = Set(order.filter { (pools[$0]?.count ?? 0) > 1 })
            var shimmed: [[String: Any]] = []
            for key in order where shared.contains(key) {
                guard let pool = pools[key] else { continue }
                var entry = pool.place
                entry["matches"] = pool.matches
                entry["js"] = (pool.place["world"] as? String)?.uppercased() == "MAIN" ? [passkeys] : [contentFile]
                shimmed.append(entry)
            }
            manifest["content_scripts"] = shimmed + own.map { entry -> [String: Any] in
                var entry = entry
                guard var js = entry["js"] as? [String], !shared.contains(place(entry)) else { return entry }
                if (entry["world"] as? String)?.uppercased() == "MAIN" {
                    js.insert(passkeys, at: 0)
                } else {
                    js.insert(contentFile, at: 0)
                }
                entry["js"] = js
                return entry
            }
        }

        manifest = holdingPagesPolicy(manifest)

        dropMisreadRules(manifest, in: folder)
        // Search's to say, not the package's. Prepared again, its lists
        // already fit and the number from the first time stays.
        if fresh { manifest[leftOutKey] = nil }
        let left = fitRules(manifest, in: folder)
        if left > 0 { manifest[leftOutKey] = (manifest[leftOutKey] as? Int ?? 0).addingReportingOverflow(left).partialValue }

        let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .withoutEscapingSlashes])
        try data.write(to: manifestURL, options: .atomic)

        // Every page it ships — popup, options, background page, side panel —
        // and scripts a content script may insert into a website. WebKit
        // decodes those in the site's encoding unless the resource says
        // otherwise: Backpack's Unicode regexes break on a windows-1252
        // page. A UTF-8 signature keeps the script's text independent of
        // the page without changing the page's own encoding or scripts.
        let signature = Data([0xEF, 0xBB, 0xBF])
        let framesSandbox = ExtensionSandbox.sandboxPages(manifest)?.isEmpty == false
        let walker = files.enumerator(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        while let url = walker?.nextObject() as? URL {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  inside(String(url.path.dropFirst(folder.path.count)), of: folder) != nil
            else { continue }
            if ["js", "mjs"].contains(url.pathExtension.lowercased()) {
                guard let bytes = try? Data(contentsOf: url),
                      !bytes.starts(with: signature), bytes.contains(where: { $0 >= 0x80 }),
                      String(data: bytes, encoding: .utf8) != nil,
                      // A hashbang must stay at the very first character.
                      !bytes.starts(with: [0x23, 0x21])
                else { continue }
                // As every other rewrite here: one that fails leaves the
                // file as it was, and the stamp is still written (see the
                // defer above), so it isn't tried again at every launch.
                try? (signature + bytes).write(to: url, options: .atomic)
                continue
            }
            guard ["html", "htm"].contains(url.pathExtension.lowercased()),
                  let bytes = try? Data(contentsOf: url),
                  let page = String(data: bytes, encoding: .utf8)
            else { continue }
            // Reading drops a page's byte order mark; it is written back,
            // as it is what tells WebKit the page is UTF-8 when nothing
            // else in it does.
            var html = page.hasPrefix("\u{FEFF}") || !bytes.starts(with: signature) ? page : "\u{FEFF}" + page
            if let chained = chainModules(html, page: url, folder: folder) { html = chained }
            html = withShim(html)
            if framesSandbox { html = ExtensionSandbox.widened(html) }
            let written = Data(html.utf8)
            guard written != bytes else { continue }
            try? written.write(to: url, options: .atomic)
        }
    }

    /// WebKit gives `scripts` precedence over `service_worker` and runs them
    /// in a non-persistent background document. That document uses the same
    /// origin and native IndexedDB, without the worker's synchronous hop to
    /// its own thread when WebKit wraps or unwraps a CryptoKey. Only switch
    /// backgrounds whose entry point names both APIs and no worker-only
    /// facilities; leave other workers on the guard below.
    ///
    /// A word that reads like a worker's is enough to leave one there, but
    /// for those in `readClosely`: NordPass's background has "registration"
    /// in its addresses, "clients" in an error's text and a "message"
    /// listener on a Worker it holds, and stayed on the guard, so the key it
    /// seals its storage with was never kept. Theirs count only used as the
    /// worker's own global.
    nonisolated static func needsKeyStorage(_ source: String, id: String?) -> Bool {
        let database = #/\bindexedDB\b/#.wordBoundaryKind(.simple)
        let key = #/\bsubtle\s*\.\s*(generateKey|importKey|deriveKey|unwrapKey)\s*\(/#.wordBoundaryKind(.simple)
        guard source.contains(database), source.contains(key) else { return false }
        guard let id, readClosely.contains(id) else {
            let workerAPI = #/\b(importScripts|ServiceWorkerGlobalScope|skipWaiting|clients|registration|oninstall|onactivate|onfetch|onpush)\b|\baddEventListener\s*\(\s*['"](install|activate|fetch|push|sync|message|notificationclick)['"]/#.wordBoundaryKind(.simple)
            return !source.contains(workerAPI)
        }
        guard let workerOnly else { return false }
        return workerOnly.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) == nil
    }

    /// Store extensions seen to work with their background as a page, whose
    /// words alone would leave them a worker. By id, as the closer reading
    /// would move others nobody has tried so: Zoho Vault, Trust Wallet and
    /// Xverse, of some fifty looked at. A folder's id is never one of these
    /// (Crx.unpackedID).
    nonisolated static let readClosely: Set<String> = [
        "eiaeiblijfjekdanodkjadfinkhbfgcd", // NordPass
    ]

    /// What only a service worker's global has, called or set as such.
    /// NSRegularExpression, for the look behind: another object's `clients`
    /// or `registration`, and a name right after a quote, don't count.
    ///
    /// When in doubt it is a worker's. One kept on the guard is as it was; a
    /// worker run as a page without what it uses breaks. So a call on an
    /// object that may be the global by another name counts, and so does one
    /// in a comment: telling those apart takes reading the script whole.
    nonisolated private static let workerOnly: NSRegularExpression? = {
        let bare = #"(?<![\w$."'`/-])"#
        let unquoted = #"(?<!["'`])"#
        let global = #"(?<![\w$."'`])(?:self|globalThis)\s*\.\s*"#
        let patterns = [
            // In brackets, as Zoho Vault asks for its clients, or taken out
            // of the global by name.
            #"\b(?:self|globalThis)\s*\[\s*["'`](?:clients|registration|skipWaiting|importScripts|on(?:install|activate|fetch|push|sync|message|notificationclick|notificationclose))["'`]\s*\]"#,
            #"[{,]\s*(?:clients|registration|skipWaiting|importScripts)\b[^{}]{0,200}\}\s*=\s*(?:self|globalThis)\b"#,
            unquoted + #"\bimportScripts\s*\("#,
            #"\bServiceWorkerGlobalScope\b"#,
            unquoted + #"\bskipWaiting\s*\("#,
            global + #"(?:clients|registration)\b"#,
            bare + #"clients\s*\.\s*(?:matchAll|claim|openWindow|get)\s*\("#,
            bare + #"registration\s*\.\s*(?:showNotification|getNotifications|update|unregister|pushManager|sync|periodicSync|navigationPreload|scope|active|waiting|installing|addEventListener)\b"#,
            "(?:" + bare + "|" + global + #")on(?:install|activate|fetch|push|sync|message|notificationclick|notificationclose)\s*=(?!=)"#,
            // Lifecycle events come to nothing else, whatever the global is
            // called here; a message comes to any Worker or port as well.
            #"\baddEventListener\s*\(\s*['"`](?:install|activate|fetch|push|sync|notificationclick|notificationclose)['"`]"#,
            "(?:" + bare + "|" + global + #")addEventListener\s*\(\s*['"`]message['"`]"#,
        ]
        return try? NSRegularExpression(pattern: patterns.joined(separator: "|"))
    }()

    /// An extension page with the shim's tag as the first thing in its head,
    /// before any script of its own. A page with no `<head>` tag gets it
    /// after its doctype and its `<html>` tag, where the parser starts the
    /// head it leaves out: put in front of the doctype, it left the page in
    /// quirks mode (compatMode "BackCompat"), and its layout with it. A byte
    /// order mark, comments and white space before the doctype stay where
    /// they are. A page an earlier Search put the tag in front of is
    /// mended, and one already right is returned as it was.
    nonisolated static func withShim(_ page: String) -> String {
        let tag = "<script src=\"/\(file)\"></script>"
        var html = page
        // Only the tag Search writes is taken off, wherever it was put.
        if html.contains(tag) { html = html.replacingOccurrences(of: tag, with: "") }
        // `<head>` with or without attributes, never `<header>`.
        if let head = html.range(of: #"<head(\s[^>]*)?>"#, options: [.regularExpression, .caseInsensitive]) {
            html.insert(contentsOf: tag, at: head.upperBound)
            return html
        }
        // What may come before the head: a byte order mark, white space,
        // comments, the doctype, then the `<html>` tag.
        var at = html.startIndex
        if html.hasPrefix("\u{FEFF}") { at = html.index(after: at) }
        let prolog = [#"\s+"#, #"<!--[\s\S]*?-->"#, #"<!doctype[^>]*>"#]
        var pastHTML = false
        while at < html.endIndex {
            let rest = html[at...]
            if let found = prolog.lazy.compactMap({ rest.range(of: $0, options: [.regularExpression, .caseInsensitive, .anchored]) }).first {
                at = found.upperBound
            } else if !pastHTML, let found = rest.range(of: #"<html(\s[^>]*)?>"#, options: [.regularExpression, .caseInsensitive, .anchored]) {
                at = found.upperBound
                pastHTML = true
            } else {
                break
            }
        }
        html.insert(contentsOf: tag, at: at)
        return html
    }

    // MARK: - request rules WebKit would misread

    /// A redirect or header rule with a pattern (`regexFilter`) beside a
    /// list of sites (`requestDomains`). WebKit drops the list from such a
    /// rule and carries it out on every address the pattern matches. Since
    /// Search grants "declarativeNetRequestWithHostAccess" with
    /// "declarativeNetRequest" (Norma's block page), WebKit carries out
    /// redirects, and uBlock Origin Lite's strict blocking — `^https?://.*`
    /// beside thousands of named sites, to its warning page — took every
    /// page ~30 s after launch, leaving the tab blank (#709). Such a rule
    /// is left out: nothing is rewritten into something the extension
    /// didn't write, and nothing acts beyond what it named. A block or an
    /// allow of that shape is left as WebKit reads it, as before (a block
    /// goes only from lists too long for WebKit, see fitRules). The shim
    /// leaves out the same rules added while the extension runs (`misread`).
    ///
    /// A rule that hangs on a response's headers (`responseHeaders`,
    /// `excludedResponseHeaders`), whatever it does. WebKit has no such
    /// condition, drops it, and carries out the rest on every request it
    /// matches: uBlock Origin Lite's block of a site's own `.bundle.js`
    /// when the server answers with an anti-adblock header took every
    /// webpack bundle GitLab serves, and its pages stayed empty.
    ///
    /// A rule that sends a site's own audio, loaded as `media`, to a
    /// stand-in, on a site whose music WebKit plays through its own HLS
    /// (`ownAudioSites`). In Chrome, Spotify's web player decrypts with
    /// Widevine and feeds its music through Media Source Extensions: the
    /// files are fetched (`xmlhttprequest`), and uBlock Origin Lite's
    /// `||scdn.co/audio/$media,redirect=noop-1s.mp4,domain=open.spotify.com`
    /// and its siblings only ever meet an ad played from a plain `src`.
    /// WebKit has FairPlay, for which the player hands the media element an
    /// HLS playlist instead, and the element loads every segment of the song
    /// itself, as `media`, from those same paths: each went to the one
    /// second of silence, the player stayed greyed out at -:-- (#1892).
    /// Rules on the ad servers themselves (`requestDomains`) are kept.
    nonisolated static func misreadByWebKit(_ rule: [String: Any]) -> Bool {
        guard let condition = rule["condition"] as? [String: Any] else { return false }
        if condition["responseHeaders"] != nil || condition["excludedResponseHeaders"] != nil { return true }
        if takesOwnAudio(rule) { return true }
        guard condition["regexFilter"] is String, condition["requestDomains"] != nil,
              let type = (rule["action"] as? [String: Any])?["type"] as? String
        else { return false }
        return type == "redirect" || type == "modifyHeaders"
    }

    /// Sites whose music WebKit plays as HLS that the media element loads
    /// itself, from paths a blocker's ad rules name (see misreadByWebKit).
    /// Named exactly as a rule lists them.
    nonisolated static let ownAudioSites = ["open.spotify.com", "spotify.com"]

    /// A redirect or block, `media` only, for pages of `ownAudioSites` and
    /// no other site, on an `/audio/` path: that is the song itself in
    /// WebKit. An allow, or a list naming any other site too, is kept.
    nonisolated static func takesOwnAudio(_ rule: [String: Any]) -> Bool {
        guard let type = (rule["action"] as? [String: Any])?["type"] as? String, type == "redirect" || type == "block",
              let condition = rule["condition"] as? [String: Any],
              let types = condition["resourceTypes"] as? [String], types == ["media"],
              let sites = condition["initiatorDomains"] as? [String], !sites.isEmpty,
              sites.allSatisfy({ ownAudioSites.contains($0) })
        else { return false }
        let pattern = (condition["urlFilter"] as? String) ?? (condition["regexFilter"] as? String) ?? ""
        return pattern.contains("/audio/")
    }

    /// The rulesets a manifest declares, without the rules WebKit would
    /// misread. Only ever takes rules out; a ruleset with none is left as
    /// it is, so preparing again changes nothing.
    nonisolated static func dropMisreadRules(_ manifest: [String: Any], in folder: URL) {
        guard let dnr = manifest["declarative_net_request"] as? [String: Any],
              let resources = dnr["rule_resources"] as? [[String: Any]] else { return }
        for resource in resources {
            // Only a file with the words in it is read as rules: a blocker
            // ships tens of megabytes of them.
            guard let name = resource["path"] as? String, let url = inside(name, of: folder),
                  let data = try? Data(contentsOf: url),
                  data.range(of: Data("ResponseHeaders".utf8)) != nil || data.range(of: Data("responseHeaders".utf8)) != nil
                    || ownAudioSites.contains(where: { data.range(of: Data($0.utf8)) != nil })
                    || (data.range(of: Data("regexFilter".utf8)) != nil && data.range(of: Data("requestDomains".utf8)) != nil),
                  let rules = (try? JSONSerialization.jsonObject(with: data)) as? [Any]
            else { continue }
            let kept = rules.filter { !(($0 as? [String: Any]).map(misreadByWebKit) ?? false) }
            guard kept.count < rules.count,
                  let written = try? JSONSerialization.data(withJSONObject: kept, options: [.withoutEscapingSlashes])
            else { continue }
            try? written.write(to: url, options: .atomic)
        }
    }

    // MARK: - more request rules than WebKit takes

    /// WebKit makes one list of all the rules an extension has, its rulesets'
    /// and those it adds while it runs, and refuses the whole of it past this
    /// many. It writes a rule for every site in a rule's `requestDomains`, so
    /// 33,000 of Surfshark's became 640,000: not one request was blocked, and
    /// WebKit worked for 16 s at each start to find that out.
    nonisolated static let ruleLimit = 150_000
    /// What the rulesets a package has on from the start are cut to. The rest
    /// is for one it turns on later and for the rules it adds.
    nonisolated static let ruleRoom = 130_000
    /// Where the manifest keeps how many were left out, for Settings to say
    /// (see Extensions.cantDo). WebKit passes over a key it doesn't know.
    nonisolated static let leftOutKey = "search_left_out"

    /// How many of WebKit's rules one of Chrome's becomes.
    nonisolated static func cost(_ rule: [String: Any]) -> Int {
        guard let condition = rule["condition"] as? [String: Any] else { return 0 }
        func count(_ key: String) -> Int { (condition[key] as? [Any])?.count ?? 0 }
        let sites = condition["regexFilter"] == nil ? max(1, count("requestDomains")) : 1
        var made = sites * max(1, count("requestMethods"))
        made += count("excludedRequestDomains") * max(1, count("excludedRequestMethods"))
        if count("excludedRequestDomains") == 0 { made += count("excludedRequestMethods") }
        if count("initiatorDomains") > 0, count("excludedInitiatorDomains") > 0 { made *= 2 }
        return (rule["action"] as? [String: Any])?["type"] as? String == "upgradeScheme" ? made * 2 : made
    }

    /// The sites of a rule that does nothing but block a list of them: one
    /// fewer there blocks one site less and changes nothing else. Nil for any
    /// other rule.
    nonisolated static func plainSites(_ rule: [String: Any]) -> [String]? {
        guard (rule["action"] as? [String: Any])?["type"] as? String == "block",
              let condition = rule["condition"] as? [String: Any],
              Set(condition.keys).isSubset(of: ["requestDomains", "resourceTypes", "excludedResourceTypes", "domainType"])
        else { return nil }
        return condition["requestDomains"] as? [String]
    }

    /// A block with a pattern beside a list of sites, whose pattern can match
    /// on others: WebKit drops the list (see misreadByWebKit). One whose
    /// pattern ends the address's host on a listed site, `\.site\.com\/`,
    /// acts where it says, list or no list. When in doubt it is the former.
    nonisolated static func blocksBeyondItsSites(_ rule: [String: Any]) -> Bool {
        guard (rule["action"] as? [String: Any])?["type"] as? String == "block",
              let condition = rule["condition"] as? [String: Any],
              let pattern = condition["regexFilter"] as? String,
              let sites = condition["requestDomains"] as? [String]
        else { return false }
        // Another choice (`|`) may name another host.
        guard !pattern.contains("|") else { return true }
        let text = pattern.replacingOccurrences(of: "\\/", with: "/")
        let scheme = text.range(of: "://")
        let parts = text[(scheme?.upperBound ?? text.startIndex)...].split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        // With its slash optional, `\.com\/?` is the start of `.community` too.
        guard parts.count == 2, !["?", "*", "{"].contains(parts[1].first) else { return true }
        // A group still open at the slash, `(\.site\.com\/)?`, may be optional.
        guard parts[0].filter({ "([".contains($0) }).count == parts[0].filter({ ")]".contains($0) }).count else { return true }
        return !sites.contains { site in
            let name = site.replacingOccurrences(of: ".", with: "\\.")
            return parts[0].hasSuffix("\\." + name) || (scheme != nil && parts[0] == name)
        }
    }

    /// The rulesets a package has on from the start, cut to `ruleRoom` when
    /// they come to more than WebKit takes; how many of WebKit's rules that
    /// left out. Blocking part of the lists beats blocking nothing, which is
    /// what WebKit makes of them whole.
    ///
    /// Only blocks go: first those that would act beyond their sites, which
    /// did no harm while nothing loaded, then single sites, those blocked for
    /// some kinds of request before those blocked for all, and the longest
    /// names first (`a.b.example.com` before `example.com`, which covers
    /// more). Among equals the lists' own order decides, so the same package
    /// always gives the same result, and one already cut is left as it is.
    ///
    /// Lists that can't all be read or written, or that cutting wouldn't bring
    /// under the limit, stay as they came.
    nonisolated static func fitRules(_ manifest: [String: Any], in folder: URL) -> Int {
        guard let dnr = manifest["declarative_net_request"] as? [String: Any],
              let resources = dnr["rule_resources"] as? [[String: Any]] else { return 0 }
        let on = resources.filter { $0["enabled"] as? Bool == true }.map { ($0["path"] as? String).flatMap { inside($0, of: folder) } }
        // No site is written in under six characters or makes more than 36
        // rules (nine request methods, and see cost): an ordinary extension's
        // lists aren't read at all.
        let size = on.reduce(0) { $0 + ((try? $1?.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        guard size > ruleLimit / 6 else { return 0 }
        var lists: [(url: URL, rules: [[String: Any]])] = []
        for url in on {
            guard let url, !lists.contains(where: { $0.url == url }), let data = try? Data(contentsOf: url),
                  let rules = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return 0 }
            lists.append((url, rules))
        }
        func total(_ rules: [[String: Any]]) -> Int { rules.reduce(0) { $0 + cost($1) } }
        guard lists.reduce(0, { $0 + total($1.rules) }) > ruleLimit else { return 0 }

        // `some`: blocked for some kinds of request only.
        func rank(_ site: String, _ some: Bool) -> Int { (some ? 1000 : 0) + min(999, site.split(separator: ".").count) }
        let within = lists.map { $0.rules.filter { !blocksBeyondItsSites($0) } }
        var sites: [Int: Int] = [:]
        for rule in within.joined() {
            let some = (rule["condition"] as? [String: Any])?["resourceTypes"] != nil
            for site in plainSites(rule) ?? [] { sites[rank(site, some), default: 0] += 1 }
        }
        let whole = within.reduce(0) { $0 + total($1) }
        guard whole - sites.values.reduce(0, +) <= ruleLimit else { return 0 }
        // How many go of each rank, the narrowest first.
        var over = whole - ruleRoom
        var going: [Int: Int] = [:]
        for (key, count) in sites.sorted(by: { $0.key > $1.key }) where over > 0 {
            going[key] = min(over, count)
            over -= min(over, count)
        }

        var left = 0
        var cut: [(url: URL, new: URL, data: Data)] = []
        for (list, rules) in zip(lists, within) {
            let kept = rules.compactMap { rule -> [String: Any]? in
                guard let sites = plainSites(rule), var condition = rule["condition"] as? [String: Any] else { return rule }
                let some = condition["resourceTypes"] != nil
                let staying = sites.filter { site in
                    let key = rank(site, some)
                    guard let more = going[key], more > 0 else { return true }
                    going[key] = more - 1
                    return false
                }
                guard staying.count < sites.count else { return rule }
                // No sites at all would block every one.
                guard !staying.isEmpty else { return nil }
                condition["requestDomains"] = staying
                return rule.merging(["condition": condition]) { $1 }
            }
            let fewer = total(list.rules) - total(kept)
            guard fewer > 0 else { continue }
            guard let data = try? JSONSerialization.data(withJSONObject: kept, options: [.withoutEscapingSlashes, .sortedKeys]) else { return 0 }
            cut.append((list.url, list.url.appendingPathExtension("search-cut"), data))
            left += fewer
        }
        // All of them or none: each is written beside its list before the
        // first takes its place, so a full disk leaves the lists whole.
        // One that can't be replaced puts back those already done, which are
        // kept beside until then.
        let files = FileManager.default
        func beside(_ url: URL) -> URL { url.appendingPathExtension("search-whole") }
        var done: [URL] = []
        defer { for list in cut { for url in [list.new, beside(list.url)] { try? files.removeItem(at: url) } } }
        do {
            for list in cut { try list.data.write(to: list.new, options: .atomic) }
            for list in cut {
                _ = try files.replaceItemAt(list.url, withItemAt: list.new, backupItemName: beside(list.url).lastPathComponent,
                                            options: .withoutDeletingBackupItem)
                done.append(list.url)
            }
        } catch {
            for url in done { _ = try? files.replaceItemAt(url, withItemAt: beside(url)) }
            return 0
        }
        return left
    }

    /// The request-header rules of each ruleset a manifest declares, by its
    /// id, with the allow rules beside them that can outrank them: what the
    /// shim hands over with the extension's own fetches the browser sends
    /// (see headerRules there). A ruleset's file is read only when it has
    /// the word in it, so a blocker's lists of tens of megabytes cost a
    /// search, not a parse; a ruleset without any is left out.
    nonisolated static func staticHeaderRules(_ manifest: [String: Any], in folder: URL) -> [String: [[String: Any]]] {
        guard let dnr = manifest["declarative_net_request"] as? [String: Any],
              let resources = dnr["rule_resources"] as? [[String: Any]] else { return [:] }
        var sets: [String: [[String: Any]]] = [:]
        for resource in resources {
            guard let set = resource["id"] as? String, let name = resource["path"] as? String,
                  let url = inside(name, of: folder),
                  let data = try? Data(contentsOf: url), data.range(of: Data("requestHeaders".utf8)) != nil,
                  let rules = (try? JSONSerialization.jsonObject(with: data)) as? [Any]
            else { continue }
            var kept: [[String: Any]] = []
            var headers = false
            for case let rule as [String: Any] in rules {
                guard let action = rule["action"] as? [String: Any], let type = action["type"] as? String else { continue }
                if type == "modifyHeaders", action["requestHeaders"] is [Any] {
                    headers = true
                    kept.append(rule)
                } else if type == "allow" {
                    kept.append(rule)
                }
            }
            if headers { sets[set] = kept }
        }
        return sets
    }

    /// staticHeaderRules for each extension, read once per version.
    private static var staticHeaders: [String: (version: String, sets: [String: [[String: Any]]])] = [:]

    nonisolated private static let scriptTagExpression = try! NSRegularExpression(pattern: #"<script\b([^>]*)>\s*</script>"#, options: [.caseInsensitive])
    nonisolated private static let moduleTypeExpression = try! NSRegularExpression(pattern: #"\btype\s*=\s*["']?module\b"#, options: [.caseInsensitive])
    nonisolated private static let srcExpression = try! NSRegularExpression(pattern: #"\bsrc\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#, options: [.caseInsensitive])
    nonisolated private static let asyncExpression = try! NSRegularExpression(pattern: #"(^|\s)async(\s|=|$)"#, options: [.caseInsensitive])

    /// A page's module scripts, two or more of them with one that awaits,
    /// made one module that imports them in their order: nil when there is
    /// nothing to do. Chrome waits for a module still at a top-level await
    /// before running a later tag's module that imports it; WebKit runs the
    /// later one at once, which then reads the first one's exports before
    /// they exist ("Cannot access 'd' before initialization"). Vimium C's
    /// options page lists five, the second awaiting its translations, and
    /// stayed blank. Inside one module's imports WebKit does wait, so the
    /// tags become one, in a file of Search's beside the page (named with
    /// `search-` like the shim). The modules themselves are not touched. Only
    /// plain tags: one marked async, or a src that isn't the package's own
    /// file, leaves the page as it is.
    nonisolated static func chainModules(_ html: String, page: URL, folder: URL) -> String? {
        let whole = NSRange(html.startIndex..., in: html)
        var found: [(range: Range<String.Index>, attributes: String, src: String)] = []
        for match in scriptTagExpression.matches(in: html, range: whole) {
            guard let range = Range(match.range, in: html), let inner = Range(match.range(at: 1), in: html) else { continue }
            let attributes = String(html[inner])
            let span = NSRange(attributes.startIndex..., in: attributes)
            guard moduleTypeExpression.firstMatch(in: attributes, range: span) != nil else { continue }
            guard asyncExpression.firstMatch(in: attributes, range: span) == nil,
                  let named = srcExpression.firstMatch(in: attributes, range: span),
                  let src = (1...3).lazy.compactMap({ Range(named.range(at: $0), in: attributes) }).first.map({ String(attributes[$0]) }),
                  !src.isEmpty, !src.contains(":"), !src.hasPrefix("//"), !src.contains(where: \.isNewline)
            else { return nil }
            found.append((range, attributes, src))
        }
        guard found.count >= 2 else { return nil }
        // The package's own files, and one of them awaiting at all: without
        // an await, every module has run by the time the next tag's does.
        let directory = page.deletingLastPathComponent()
        let root = folder.standardizedFileURL.path + "/"
        var awaits = false
        for entry in found {
            let path = entry.src.split(separator: "?").first.map(String.init) ?? entry.src
            let file = (path.hasPrefix("/") ? folder.appendingPathComponent(String(path.dropFirst())) : directory.appendingPathComponent(path)).standardizedFileURL
            guard file.path.hasPrefix(root), let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            if text.range(of: #"\bawait\b"#, options: .regularExpression) != nil { awaits = true }
        }
        guard awaits else { return nil }
        let name = "search-modules-" + page.deletingPathExtension().lastPathComponent + ".js"
        let imports = found.map { entry -> String in
            let spec = entry.src.hasPrefix("/") || entry.src.hasPrefix("./") || entry.src.hasPrefix("../") ? entry.src : "./" + entry.src
            return "import \"\(spec.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\";"
        }
        do {
            try ("// Search: this page's module scripts, in their order (ExtensionShims.chainModules).\n" + imports.joined(separator: "\n") + "\n")
                .write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        } catch { return nil }
        // The first tag, its other attributes kept (blocking="render"), now
        // naming the one module; the others gone.
        var html = html
        for (index, entry) in found.enumerated().reversed() {
            if index == 0 {
                let span = NSRange(entry.attributes.startIndex..., in: entry.attributes)
                let attributes = srcExpression.stringByReplacingMatches(in: entry.attributes, range: span, withTemplate: NSRegularExpression.escapedTemplate(for: "src=\"\(name)\""))
                html.replaceSubrange(entry.range, with: "<script\(attributes)></script>")
            } else {
                html.removeSubrange(entry.range)
            }
        }
        return html
    }

    /// A worker that is a link to another file of its own package
    /// (StopTheMadness ships `background-143.js` → `background.js`) is made
    /// a copy of that file, so it can carry the shim. A link that leads out
    /// of the package is left as it is, and so left alone.
    nonisolated private static func unlink(_ name: String, in folder: URL) {
        let path = folder.appendingPathComponent(name.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).standardizedFileURL
        guard path.path.hasPrefix(folder.standardizedFileURL.path + "/"),
              (try? path.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
        else { return }
        let root = folder.resolvingSymlinksInPath().path
        let parent = path.deletingLastPathComponent().resolvingSymlinksInPath().path
        let target = path.resolvingSymlinksInPath()
        guard parent == root || parent.hasPrefix(root + "/"),
              target.path.hasPrefix(root + "/"),
              (try? target.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let data = try? Data(contentsOf: target)
        else { return }
        try? FileManager.default.removeItem(at: path)
        try? data.write(to: path)
    }

    /// A path a package names, resolved and kept inside the folder it came
    /// in: `..` in a manifest is not a way out of the package. Nor is a
    /// symbolic link, which a folder install keeps as it is: the worker is
    /// read through it and written back over it as a regular file, so a
    /// link to a file elsewhere would put that file's bytes in the package.
    /// A folder on the way that is a link is caught by where it resolves.
    nonisolated static func inside(_ name: String, of folder: URL) -> URL? {
        let path = folder.appendingPathComponent(name.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).standardizedFileURL
        guard path.path.hasPrefix(folder.standardizedFileURL.path + "/"),
              (try? path.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true,
              path.resolvingSymlinksInPath().path.hasPrefix(folder.resolvingSymlinksInPath().path + "/")
        else { return nil }
        return path
    }

    nonisolated private static let eventExpression = try! NSRegularExpression(pattern: #"\.([a-zA-Z]+)\.(on[A-Z][A-Za-z]+)\b"#)

    /// The shim as this extension gets it: with the events its code mentions
    /// — `chrome.tabs.onUpdated`, `e.runtime.onInstalled` — so its worker
    /// can take their listeners late (see the end of the script).
    nonisolated static func shim(for folder: URL) -> String {
        var found = Set<String>()
        // Whether its own scripts ask for getBackgroundPage: only then does
        // its worker need `window` to be a name it can read (see the script).
        var namesWindow = false
        let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        while let url = walker?.nextObject() as? URL {
            guard url.pathExtension == "js", url.lastPathComponent != file,
                  var text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            // Not the shim's own words, in a worker that already carries it.
            if text.hasPrefix(marker), let end = text.range(of: ender) { text = String(text[end.upperBound...]) }
            if url.lastPathComponent != contentFile, text.contains("getBackgroundPage") { namesWindow = true }
            let range = NSRange(text.startIndex..., in: text)
            for match in eventExpression.matches(in: text, range: range) {
                guard let a = Range(match.range(at: 1), in: text), let b = Range(match.range(at: 2), in: text) else { continue }
                found.insert("\(text[a]).\(text[b])")
            }
        }
        let list = (try? JSONSerialization.data(withJSONObject: found.sorted())).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        // And the scripts it ships, so its worker can be told at once that
        // one isn't there (see importScripts in the script).
        var scripts: [String] = []
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        while let url = all?.nextObject() as? URL {
            guard url.pathExtension == "js" else { continue }
            let path = String(url.standardizedFileURL.path.dropFirst(folder.standardizedFileURL.path.count))
            // An empty one is marked: there is nothing to run in it.
            let empty = ((try? String(contentsOf: url, encoding: .utf8)) ?? "x").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            scripts.append((empty ? "-" : "") + path)
        }
        let shipped = (try? JSONSerialization.data(withJSONObject: scripts.sorted())).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        return script.replacingOccurrences(of: "__SEARCH_EVENTS__", with: list)
            .replacingOccurrences(of: "__SEARCH_SCRIPTS__", with: shipped)
            .replacingOccurrences(of: "__SEARCH_CHROME__", with: Crx.chromeVersion)
            .replacingOccurrences(of: "__SEARCH_VERBOSE__", with: Store.testing ? "true" : "false")
            .replacingOccurrences(of: "__SEARCH_NAMES_WINDOW__", with: namesWindow ? "yes" : "no")
    }

    /// The shim as a content script runs it: everything up to the `return`
    /// that ends a content script's run, then the function closed. Nothing
    /// after that point is declared before it (no function declarations to
    /// hoist; the names after it are only ever read after it), so a content
    /// script does exactly what it did with the whole file. Without the
    /// mark, the whole shim, as before.
    ///
    /// A frame often gets it more than once, from each entry that carries
    /// it (uBlock Origin Lite registers two for every frame); every copy
    /// after the first returns at its first check. Asked before the
    /// function rather than inside it, that check spares those copies
    /// compiling the function at all: it is only read, not built.
    nonisolated static func contentShim(_ full: String) -> String {
        guard let end = full.range(of: contentEnd) else { return full }
        return "if (!globalThis.__searchShim) " + String(full[..<end.lowerBound]) + "})();\n"
    }

    /// WebKit's web process crashes (JSStorage::defineOwnProperty, a null
    /// read) when a script defines a property on localStorage or
    /// sessionStorage with a descriptor that has `writable` but no `value`.
    /// In an isolated world nothing catches it: the page's process dies,
    /// Search loads the page again, the extension injects its script again,
    /// and the page reloads in a loop. Fabric's web clipper does exactly
    /// that on every page (`Object.defineProperty(localStorage, "getItem",
    /// { writable: true })`, idea 1199). So such a define is completed as
    /// Chrome reads it (WebIDL: a data descriptor sets the named item to its
    /// value, undefined when it has none; any other is refused) before it
    /// reaches WebKit. Nothing else about defineProperty changes.
    nonisolated static let storageGuard = #"""
    (() => {
      const root = globalThis;
      if (root.__searchStorageGuard || typeof root.Storage !== "function") return;
      try { Object.defineProperty(root, "__searchStorageGuard", { value: true }); } catch (e) { return; }
      const Storage = root.Storage, define = Object.defineProperty, defineAll = Object.defineProperties, reflect = Reflect.defineProperty;
      const own = Object.prototype.hasOwnProperty;
      // undefined: not a define this guard touches; false: refused; else the
      // descriptor to hand WebKit.
      const mend = (target, key, desc) => {
        if (typeof key === "symbol" || !desc || typeof desc !== "object") return undefined;
        let storage = false;
        try { storage = target instanceof Storage; } catch (e) {}
        if (!storage) return undefined;
        if (own.call(desc, "get") || own.call(desc, "set")) return false;
        if (own.call(desc, "value")) return undefined;
        if (!own.call(desc, "writable")) return false;
        return { ...desc, value: undefined };
      };
      const refused = (key) => new TypeError("Cannot define property " + String(key) + " on Storage");
      define(Object, "defineProperty", { configurable: true, writable: true, value: {
        defineProperty(target, key, desc) {
          const m = mend(target, key, desc);
          if (m === false) throw refused(key);
          return define(target, key, m || desc);
        } }.defineProperty });
      define(Reflect, "defineProperty", { configurable: true, writable: true, value: {
        defineProperty(target, key, desc) {
          const m = mend(target, key, desc);
          if (m === false) return false;
          return reflect(target, key, m || desc);
        } }.defineProperty });
      define(Object, "defineProperties", { configurable: true, writable: true, value: {
        defineProperties(target, props) {
          let storage = false;
          try { storage = target instanceof Storage; } catch (e) {}
          if (!storage || !props || typeof props !== "object") return defineAll(target, props);
          for (const key of Reflect.ownKeys(props)) {
            if (!Object.prototype.propertyIsEnumerable.call(props, key)) continue;
            const desc = props[key];
            const m = mend(target, key, desc);
            if (m === false) throw refused(key);
            define(target, key, m || desc);
          }
          return target;
        } }.defineProperties });
    })();
    """#

    /// Defines only what is missing, so the day WebKit implements an API,
    /// WebKit's is the one used.
    nonisolated static let script = #"""
    (() => {
      const root = globalThis;
      // Taken now, not looked up at each use: a sandbox that later locks
      // the globals away (MetaMask's LavaMoat) would break the shim's own
      // code that needs them — every fetch of a Request, every import.
      const { URL, FileReader, Response, Blob, File, DOMException, HTMLImageElement, HTMLAnchorElement, Element,
              HTMLIFrameElement, ReadableStream, atob, btoa, CryptoKey, WeakRef } = root;
      const chrome = root.chrome || root.browser;
      const isBackgroundPage = () => {
        try { return chrome?.extension?.getBackgroundPage() === root; } catch (e) { return false; }
      };
      // Even if a package gives a site access to all of its resources, only
      // WebKit's background view should run its generated background page.
      if (root.location?.protocol === "chrome-extension:") {
        let path = root.location.pathname;
        try { path = decodeURIComponent(path); } catch (e) {}
        if (path === "/_generated_background_page.html" && !isBackgroundPage())
          throw new Error("The background page can only run in its own view.");
      }
      // A page's own world, where an extension's MAIN-world script runs with
      // this before it, has no extension APIs. Nothing to mend there, and
      // nothing may be left there for a page to see: Safari leaves nothing.
      // (There, Search's passkey patch holds navigator.credentials.)
      const ours = (() => { try { return !!(chrome && chrome.runtime && chrome.runtime.id); } catch (e) { return false; } })();
      if (!ours || root.__searchShim) return;
      // Bitwarden's bundled TypeScript uses these as computed class keys
      // before it registers disposable resources. Define them before any
      // extension code runs; Symbol.for keeps the key shared by its frames.
      const symbol = root.Symbol;
      for (const name of ["dispose", "asyncDispose"]) {
        if (symbol[name] === undefined) Object.defineProperty(symbol, name, { value: symbol.for("Symbol." + name) });
      }
      // WebKit reverted `requestIdleCallback` after a page-load regression
      // (bug 287681), leaving Proton Pass's form detection without it.
      const nativeIdle = typeof root.requestIdleCallback === "function"
        ? root.requestIdleCallback.bind(root) : null;
      const nativeCancelIdle = typeof root.cancelIdleCallback === "function"
        ? root.cancelIdleCallback.bind(root) : null;
      if (!nativeIdle || !nativeCancelIdle) {
        const idle = new Map();
        let idleId = 0;
        root.requestIdleCallback = (callback, options) => {
          const id = ++idleId;
          if (nativeIdle) {
            const nativeId = nativeIdle((deadline) => {
              if (!idle.delete(id)) return;
              callback(deadline);
            }, options);
            idle.set(id, { nativeId });
          } else {
            // Let the requesting script finish first. Chrome's maximum
            // idle deadline is 50 ms; this fallback uses the full budget.
            const timer = setTimeout(() => {
              if (!idle.delete(id)) return;
              const start = Date.now();
              callback({ didTimeout: false, timeRemaining: () => Math.max(0, 50 - (Date.now() - start)) });
            }, 1);
            idle.set(id, { timer });
          }
          return id;
        };
        root.cancelIdleCallback = (id) => {
          const request = idle.get(id);
          if (request === undefined) {
            if (nativeCancelIdle) nativeCancelIdle(id);
            return;
          }
          idle.delete(id);
          if (request.timer !== undefined) clearTimeout(request.timer);
          else if (nativeCancelIdle) nativeCancelIdle(request.nativeId);
        };
      }
      // Keep the first credentials container alive so extension hooks
      // survive WebKit replacing an unreferenced container.
      const credentials = root.navigator && root.navigator.credentials;
      if (credentials && !Object.prototype.hasOwnProperty.call(root, "__searchCredentials")) {
        Object.defineProperty(root, "__searchCredentials", { value: credentials });
      }
      Object.defineProperty(root, "__searchShim", { value: true });
      // WebKit finds a page's extension APIs through the `chrome` and
      // `browser` globals when it delivers an event. A sandbox that locks
      // every global away (MetaMask's LavaMoat) cuts it off: nothing arrives
      // any more. Made fixed accessors, they can't be taken away, and code
      // that assigns its own polyfill to them still can.
      for (const key of ["browser", "chrome"]) {
        // SingleFile installs its own browser getter with __defineGetter__.
        // Keep chrome fixed for WebKit's listeners, but leave browser open
        // for that getter to replace it without killing the worker.
        if (key === "browser" && root.chrome?.runtime?.id === "mpiodijhokgodhhofbcjdecpffjipkle") continue;
        const d = Object.getOwnPropertyDescriptor(root, key);
        if (!d || !d.configurable) continue;
        let value = root[key];
        // A replacement that hides the APIs — a Proxy some extensions put
        // there to keep them from other code (Proton Pass) — would hide them
        // from WebKit too, and nothing would reach the extension again. A
        // replacement that still carries them is taken.
        const carries = (v) => { try { return !!(v && v.runtime && v.runtime.id); } catch (e) { return false; } };
        // `browser` stays configurable, as WebKit has it: a fixed global
        // can't be shadowed, and a page whose script starts with its own
        // `const browser` (Control Panel for YouTube's popup) threw before
        // a line of it ran. `chrome` alone keeps WebKit's listeners.
        // In the worker, though, `browser` keeps WebKit's own object. With a
        // replacement there WebKit stops handing the worker its events:
        // webextension-polyfill, which Cosmos's worker loads, doesn't take
        // WebKit's `browser` for a native one (its prototype isn't Object's)
        // and puts its wrapper of `chrome` there, and action.onClicked never
        // came again — Cosmos's button, and the one on its images, did
        // nothing. WebKit's `browser` already is what the polyfill makes.
        const ownBrowser = key === "browser" && typeof ServiceWorkerGlobalScope !== "undefined" && root instanceof ServiceWorkerGlobalScope;
        // The worker's goes on the global's prototype: LavaMoat takes only
        // own globals, so MetaMask's worker heard nothing once it started.
        const holder = ownBrowser ? Object.getPrototypeOf(root) : root;
        try {
          Object.defineProperty(holder, key, { configurable: key === "browser", enumerable: d.enumerable, get: () => value, set: (v) => { if (!ownBrowser && carries(v)) value = v; } });
          if (holder !== root) delete root[key];
        } catch (e) {}
      }
      // On a web page this is a content script: only Chrome's behaviour is
      // mended there, no API that Chrome doesn't give content scripts either.
      const inContent = typeof location !== "undefined" && !/^(chrome|webkit)-extension:$/.test(location.protocol);
      const runtime = chrome.runtime;
      // A define on localStorage that crashes the page's process (see
      // storageGuard), for content scripts.
      if (inContent) {
    \#(storageGuard)
      }
      // A <script src> of the extension's own that a content script puts in
      // the page runs there whatever the page's Content Security Policy, in
      // Chrome. WebKit holds it to the page's: YouTube's script-src names no
      // extension, and Language Reactor's and Ambient light's scripts never
      // ran — nothing of theirs showed. So a script element this content
      // script inserted, with its own extension's address, that the page's
      // policy refuses (a trusted securitypolicyviolation), is run by the
      // browser in the page instead (ExtensionPageScript: asked through a
      // handler only this extension's content scripts can reach; only a file
      // the manifest makes web-accessible to that page, only in the top
      // frame), and the element then hears load, or error, as it would have. Nothing else changes: a page without
      // such a policy loads the script itself, as before.
      if (inContent && runtime && typeof runtime.getURL === "function" && typeof document !== "undefined"
          && root.HTMLScriptElement && root.Node && Element) {
        const own = runtime.getURL("");
        // The address as the content script writes it: read back, WebKit
        // gives an extension's address masked (webkit-masked-url://hidden/),
        // the attribute as well as the property.
        const written = new WeakMap();
        const scriptSrc = Object.getOwnPropertyDescriptor(root.HTMLScriptElement.prototype, "src");
        if (scriptSrc && scriptSrc.set) {
          Object.defineProperty(root.HTMLScriptElement.prototype, "src", { ...scriptSrc, set(value) {
            try { written.set(this, String(value)); } catch (e) {}
            return scriptSrc.set.call(this, value);
          } });
        }
        const setAttribute = Element.prototype.setAttribute;
        Object.defineProperty(Element.prototype, "setAttribute", { configurable: true, writable: true, value: function (name, value) {
          try { if (this instanceof root.HTMLScriptElement && String(name).toLowerCase() === "src") written.set(this, String(value)); } catch (e) {}
          return setAttribute.apply(this, arguments);
        } });
        // Element → its address, while the page's policy may still refuse it.
        const ours = new Map();
        const note = (node) => {
          try {
            if (!(node instanceof root.HTMLScriptElement) || !written.has(node)) return;
            const address = new URL(written.get(node), document.baseURI).href;
            if (!address.startsWith(own)) return;
            ours.set(node, address);
            setTimeout(() => ours.delete(node), 30000);
          } catch (e) {}
        };
        const watch = (proto, name, all) => {
          const f = proto && proto[name];
          if (typeof f !== "function") return;
          Object.defineProperty(proto, name, { configurable: true, writable: true, value: function (...args) {
            if (all) args.forEach(note); else note(args[0]);
            return f.apply(this, args);
          } });
        };
        watch(root.Node.prototype, "appendChild");
        watch(root.Node.prototype, "insertBefore");
        watch(root.Node.prototype, "replaceChild");
        for (const name of ["append", "prepend", "after", "before", "replaceWith"]) watch(Element.prototype, name, true);
        if (Element.prototype.insertAdjacentElement) {
          const f = Element.prototype.insertAdjacentElement;
          Object.defineProperty(Element.prototype, "insertAdjacentElement", { configurable: true, writable: true, value: function (where, node) { note(node); return f.call(this, where, node); } });
        }
        // The page's own world reads the address masked too, its
        // document.currentScript.src included, where Chrome gives it: a
        // webpack bundle put in the page finds its other files from that
        // address, and FrankerFaceZ's styles, font and chunks pointed at
        // webkit-masked-url://hidden/ (#1727). Search's script in the page's
        // world (ExtensionPageScript.unmask) asks for a masked script
        // element's address by an event on it, and this world answers: only
        // for a script element this world gave its own extension's address,
        // and only once the page has that file — running now, loaded (a
        // trusted load: WebKit lets a page load only what is web-accessible
        // to it), or run for it by the browser after the same check (below).
        // What Chrome shows the page of that element, and nothing more.
        const shown = new WeakSet();
        document.addEventListener("load", (event) => {
          if (event.isTrusted && event.target instanceof root.HTMLScriptElement && written.has(event.target)) shown.add(event.target);
        }, true);
        // An extension that asked for use_dynamic_url hides its address
        // from pages, as Chrome does with a per-session one: never answered.
        let dynamic = false;
        try {
          const manifest = root.chrome && root.chrome.runtime && root.chrome.runtime.getManifest && root.chrome.runtime.getManifest();
          dynamic = !!(manifest && Array.isArray(manifest.web_accessible_resources) &&
            manifest.web_accessible_resources.some((entry) => entry && typeof entry === "object" && entry.use_dynamic_url === true));
        } catch (e) { dynamic = true; }
        if (!dynamic) document.addEventListener("search-extension-address", (event) => {
          const element = event.target;
          if (!(element instanceof root.HTMLScriptElement) || !written.has(element)) return;
          if (element !== document.currentScript && !shown.has(element)) return;
          let address;
          try { address = new URL(written.get(element), document.baseURI).href; } catch (e) { return; }
          if (!address.startsWith(own)) return;
          element.dispatchEvent(new CustomEvent("search-extension-address-is", { detail: address }));
        }, true);
        // Taken now: the page can't reach this world, and WebKit gives the
        // browser the tab and frame a message comes from.
        const pageScript = root.webkit && root.webkit.messageHandlers && root.webkit.messageHandlers.searchPageScript;
        document.addEventListener("securitypolicyviolation", (event) => {
          if (!pageScript || !event.isTrusted) return;
          if (event.disposition !== "enforce" || !/^script-src/.test(String(event.effectiveDirective || event.violatedDirective))) return;
          const element = ours.has(event.target) ? event.target : [...ours.keys()].find((s) => ours.get(s) === event.blockedURI);
          if (!element) return;
          const address = ours.get(element);
          ours.delete(element);
          const token = Array.from(crypto.getRandomValues(new Uint8Array(16)), (b) => b.toString(16).padStart(2, "0")).join("");
          const path = new URL(address).pathname;
          // The browser's script asks for its element by an event; this
          // world hands it over by dispatching on the element itself.
          const name = "search-page-script-" + token;
          const handOver = () => { shown.add(element); element.dispatchEvent(new Event(name)); };
          document.addEventListener(name + "-ask", handOver);
          const done = (ran) => {
            document.removeEventListener(name + "-ask", handOver);
            element.dispatchEvent(new Event(ran ? "load" : "error"));
          };
          if (element.type === "module") { done(false); return; }
          Promise.resolve(pageScript.postMessage({ path, token }))
            .then((reply) => done(!!(reply && reply.ran)), () => done(false));
        }, true);
      }
      // WebKit fills Chrome's enums on a worker but leaves them out of a
      // content script, where extensions read them as their code starts.
      // GPTZero's copy tracker, LMS bridge and recorder stopped on a missing
      // OnInstalledReason before either did anything. These members are
      // constants, so content scripts get them as well as the worker.
      if (runtime && inContent) {
        const missing = (key, value) => {
          let there;
          try { there = runtime[key]; } catch (e) {}
          if (there === undefined) Object.defineProperty(runtime, key, { value, configurable: true, writable: true, enumerable: true });
        };
        for (const [key, value] of Object.entries({
          OnInstalledReason: { INSTALL: "install", UPDATE: "update", CHROME_UPDATE: "chrome_update", SHARED_MODULE_UPDATE: "shared_module_update" },
          OnRestartRequiredReason: { APP_UPDATE: "app_update", OS_UPDATE: "os_update", PERIODIC: "periodic" },
          PlatformArch: { ARM: "arm", ARM64: "arm64", X86_32: "x86-32", X86_64: "x86-64", MIPS: "mips", MIPS64: "mips64" },
          PlatformNaclArch: { ARM: "arm", X86_32: "x86-32", X86_64: "x86-64", MIPS: "mips", MIPS64: "mips64" },
          PlatformOs: { MAC: "mac", WIN: "win", ANDROID: "android", CROS: "cros", LINUX: "linux", OPENBSD: "openbsd", FUCHSIA: "fuchsia" },
          RequestUpdateCheckStatus: { THROTTLED: "throttled", NO_UPDATE: "no_update", UPDATE_AVAILABLE: "update_available" },
        })) missing(key, value);
      }
      // One of the extension's pages in a frame of a website — Vimium's bar,
      // the list iCloud Passwords opens under a field. WebKit runs it in the
      // website's process, which it trusts with no more than a content
      // script: a single call to tabs, windows, scripting… and WebKit takes
      // the process for compromised and ends it. The page reloads, and a
      // frame that makes the call as it loads reloads it for ever. Chrome
      // gives such a frame everything, so here the worker makes those calls
      // for it (see `__searchCall`).
      const embedded = !inContent && typeof window !== "undefined" && window.top !== window && (() => {
        try { const a = location.ancestorOrigins; if (a && a.length) return [...a].some((o) => o !== location.origin); } catch (e) {}
        try { return window.top.location.origin !== location.origin; } catch (e) { return true; }
      })();

      // WebKit's objects are kept — WebKit finds an extension's listeners
      // through them, and a replacement would hide them. Members are set on
      // them instead: a method lives on the prototype, so an own property of
      // the same name takes its place.
      // WebKit's namespace and event objects are wrappers it doesn't keep
      // alive: once no script holds one, it is collected, and the next
      // `chrome.tabs` is a fresh object without what was set on it. So every
      // object touched here is held for good.
      const kept = new Set();
      try { Object.defineProperty(root, "__searchKept", { value: kept }); } catch (e) {}
      const put = (target, key, value) => {
        if (target && (typeof target === "object" || typeof target === "function")) kept.add(target);
        try { Object.defineProperty(target, key, { value, configurable: true, writable: true, enumerable: true }); }
        catch (e) { try { target[key] = value; } catch (e2) {} }
      };
      // Held from the start, before the extension's own code runs — its
      // polyfills set things on these objects too.
      const spaces = new Set(Object.keys(chrome));
      for (let o = Object.getPrototypeOf(chrome); o && o !== Object.prototype; o = Object.getPrototypeOf(o)) Object.getOwnPropertyNames(o).forEach((k) => spaces.add(k));
      for (const space of spaces) {
        let ns; try { ns = chrome[space]; } catch (e) { continue; }
        if (!ns || typeof ns !== "object") continue;
        kept.add(ns);
        // And the same object every time it is asked for: WebKit can hand
        // out a fresh one, without what was set on the last.
        if (!Object.prototype.hasOwnProperty.call(chrome, space) || Object.getOwnPropertyDescriptor(chrome, space).get) {
          try { Object.defineProperty(chrome, space, { value: ns, configurable: true, writable: true, enumerable: true }); } catch (e) {}
        }
        for (let o = ns; o && o !== Object.prototype; o = Object.getPrototypeOf(o)) {
          for (const key of Object.getOwnPropertyNames(o)) {
            if (!/^on[A-Z]/.test(key)) continue;
            try { const ev = ns[key]; if (ev && typeof ev === "object") kept.add(ev); } catch (e) {}
          }
        }
        for (const sub of ["local", "sync", "session", "managed"]) { try { if (ns[sub] && typeof ns[sub] === "object") kept.add(ns[sub]); } catch (e) {} }
      }
      const withLastError = (error, callback) => {
        put(runtime, "lastError", { message: String(error && error.message || error) });
        try { callback(); } finally { try { delete runtime.lastError; } catch (e) {} }
      };
      const native = (api, args) =>
        runtime.sendNativeMessage("search", { api, args: JSON.parse(JSON.stringify(args ?? [])) })
          .then((reply) => {
            if (reply && reply.error) throw new Error(reply.error);
            return reply ? reply.value : undefined;
          });
      // navigator.credentials on the extension's own pages: WebKit refuses
      // every WebAuthn request there, so the browser answers them as
      // Chrome's own authenticator does (ExtensionAuthenticator). NordPass
      // unlocks with Touch ID this way. Anything but a passkey, and a web
      // page, where Search's passkey patch is, stays WebKit's.
      if (!inContent && credentials && typeof document !== "undefined" && root.PublicKeyCredential && root.CredentialsContainer) {
        const { PublicKeyCredential, CredentialsContainer, AuthenticatorAttestationResponse, AuthenticatorAssertionResponse } = root;
        const encode = (source, what) => {
          // Bytes, or a TypeError as Chrome's: anything else made an empty
          // or a zeroed list of them here.
          const view = ArrayBuffer.isView(source);
          if (!view && Object.prototype.toString.call(source) !== "[object ArrayBuffer]") throw new TypeError(what + " must be an ArrayBuffer or a view of one.");
          const bytes = view ? new Uint8Array(source.buffer, source.byteOffset, source.byteLength) : new Uint8Array(source);
          let text = "";
          for (const byte of bytes) text += String.fromCharCode(byte);
          return btoa(text).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
        };
        const decode = (text) => Uint8Array.from(atob(text.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0)).buffer;
        const made = (prototype, values) => {
          const object = Object.create(prototype);
          for (const [key, value] of Object.entries(values)) Object.defineProperty(object, key, { value, enumerable: true, configurable: true });
          return object;
        };
        const credential = (r) => {
          const answer = r.attestationObject
            ? made(AuthenticatorAttestationResponse.prototype, {
              clientDataJSON: decode(r.clientDataJSON), attestationObject: decode(r.attestationObject),
              getAuthenticatorData: () => decode(r.authenticatorData), getPublicKey: () => decode(r.publicKey),
              getPublicKeyAlgorithm: () => -7, getTransports: () => ["internal"],
            })
            : made(AuthenticatorAssertionResponse.prototype, {
              clientDataJSON: decode(r.clientDataJSON), authenticatorData: decode(r.authenticatorData),
              signature: decode(r.signature), userHandle: r.userHandle ? decode(r.userHandle) : null,
            });
          const response = r.attestationObject
            ? { clientDataJSON: r.clientDataJSON, attestationObject: r.attestationObject, authenticatorData: r.authenticatorData,
                publicKey: r.publicKey, publicKeyAlgorithm: -7, transports: ["internal"] }
            : { clientDataJSON: r.clientDataJSON, authenticatorData: r.authenticatorData, signature: r.signature, userHandle: r.userHandle };
          return made(PublicKeyCredential.prototype, {
            id: r.id, rawId: decode(r.id), type: "public-key", authenticatorAttachment: r.attachment || "platform", response: answer,
            getClientExtensionResults: () => ({}),
            toJSON: () => ({ id: r.id, rawId: r.id, type: "public-key", authenticatorAttachment: r.attachment || "platform", clientExtensionResults: {}, response }),
          });
        };
        // The requests this page still waits for, each with how it is given
        // up. Search asks for one by its name before the Mac's question and
        // again after it: which page it is, and whether it is still there.
        const waiting = new Map();
        try {
          Object.defineProperty(root, Symbol.for("search.ext.passkeyRequest"), { value: (token) => waiting.has(token), configurable: false, writable: false, enumerable: false });
        } catch (e) {}
        root.addEventListener("pagehide", () => { for (const stop of [...waiting.values()]) stop(); });
        // Left out, it is the extension's own; anything else is read as text.
        const named = (rp) => (rp === undefined ? undefined : String(rp));
        const refused = (message = "The operation either timed out or was not allowed.") => new DOMException(message, "NotAllowedError");
        const ask = async (kind, options, signal) => {
          if (signal && signal.aborted) throw signal.reason;
          const challenge = encode(options.challenge, "publicKey.challenge");
          if (!challenge) throw new TypeError("publicKey.challenge must not be empty.");
          const listed = (kind === "create" ? options.excludeCredentials : options.allowCredentials) || [];
          const above = [...(location.ancestorOrigins || [])];
          const body = {
            challenge, credentials: listed.map((c) => encode(c.id, "A credential's id")),
            crossOrigin: above.some((origin) => origin !== location.origin),
          };
          if (kind === "create") {
            const wanted = [...(options.pubKeyCredParams || [])], algorithms = wanted.filter((p) => p.type === "public-key").map((p) => p.alg | 0);
            Object.assign(body, {
              rp: named(options.rp.id), user: encode(options.user.id, "publicKey.user.id"), algorithms,
              attachment: options.authenticatorSelection && options.authenticatorSelection.authenticatorAttachment,
              attestation: options.attestation,
            });
            // None named means the defaults; some, and none of them a
            // public key, doesn't.
            if (wanted.length && !algorithms.length) throw new DOMException("None of the credential types asked for is supported.", "NotSupportedError");
            // Never one made from inside a website.
            if (body.crossOrigin) throw refused();
          } else {
            body.rp = named(options.rpId);
            // For a security key, where Search holds none of these itself.
            body.keys = listed.map((c, i) => ({ id: body.credentials[i], transports: [...(c.transports || [])].map(String) }));
            body.verification = options.userVerification;
            // Used from there only on a click or a key in this very frame. An
            // invisible one, as NordPass keeps in websites for MFA, is always
            // refused: nobody can click there, so nobody could have asked.
            if (body.crossOrigin && !(navigator.userActivation && navigator.userActivation.isActive)) throw refused();
          }
          const token = body.token = encode(root.crypto.getRandomValues(new Uint8Array(16)));
          let stop, timer;
          const stopped = new Promise((_, reject) => {
            const give = (reason) => {
              if (!waiting.delete(token)) return;
              native("webauthn.cancel", [{ token }]).catch(() => {});
              reject(reason);
            };
            waiting.set(token, () => give(refused()));
            stop = () => give(signal.reason);
            if (signal) signal.addEventListener("abort", stop, { once: true });
            // The page's own limit; past what a timer takes, it would be none.
            const limit = Number(options.timeout);
            if (limit > 0) timer = setTimeout(() => give(refused()), Math.min(limit, 0x7fffffff));
          });
          try {
            const reply = await Promise.race([native("webauthn." + kind, [body]), stopped]);
            if (reply && reply.refused === "TypeError") throw new TypeError(reply.message);
            if (!reply || reply.refused) throw new DOMException(reply ? reply.message : "", reply ? reply.refused : "NotAllowedError");
            return credential(reply);
          } finally {
            waiting.delete(token);
            clearTimeout(timer);
            if (signal) signal.removeEventListener("abort", stop);
          }
        };
        for (const kind of ["create", "get"]) {
          const own = CredentialsContainer.prototype[kind];
          Object.defineProperty(CredentialsContainer.prototype, kind, { configurable: true, enumerable: true, writable: true, value: {
            [kind](options) {
              if (!options || !options.publicKey) return own.apply(this, arguments);
              // No list under a field to offer them in: nothing to answer.
              if (options.mediation === "conditional") return Promise.reject(new DOMException("Conditional mediation is not supported.", "NotSupportedError"));
              return ask(kind, options.publicKey, options.signal);
            },
          }[kind] });
        }
        const says = (name, value) => Object.defineProperty(PublicKeyCredential, name, { configurable: true, enumerable: true, writable: true, value });
        says("isUserVerifyingPlatformAuthenticatorAvailable", () => native("webauthn.available").then((yes) => yes === true, () => false));
        says("isConditionalMediationAvailable", () => Promise.resolve(false));
      }
      // Chrome's APIs take a callback last, or return a promise without one.
      const call = (api) => (...args) => {
        const callback = args.length && typeof args[args.length - 1] === "function" ? args.pop() : null;
        const promise = native(api, args);
        if (!callback) return promise;
        promise.then((value) => callback(value), (error) => withLastError(error, callback));
      };
      // Where a tab is, as Search can find it: its place in its window's row
      // and that window's frame. WebKit's window numbers mean nothing to
      // Search, and windows.getAll gives the frames they go with.
      const frames = async () => {
        const all = chrome.windows && typeof chrome.windows.getAll === "function"
          ? await Promise.resolve(chrome.windows.getAll()).catch(() => []) : [];
        return new Map((all || []).map((w) => [w.id, { left: w.left, top: w.top, width: w.width, height: w.height }]));
      };
      // The tab's address too: two windows can have one frame (a window
      // made over another, profiles in one window), and the tab at that
      // place tells them apart.
      const placeOf = (t, known) => ({ i: t.index, w: known.get(t.windowId), u: t.url || t.pendingUrl || "" });
      // The name a framed page's tabs.connect goes to the worker under,
      // before the tab and the port's own name (see `embedded`).
      const tabsConnectRelay = "search-tabs-connect:";
      const event = () => {
        const listeners = new Set();
        return {
          addListener: (f) => listeners.add(f), removeListener: (f) => listeners.delete(f),
          hasListener: (f) => listeners.has(f), hasListeners: () => listeners.size > 0,
          listeners,
        };
      };

      // Several onMessage listeners: WebKit takes the first one's return —
      // usually undefined — as the answer, where Chrome waits for whichever
      // calls sendResponse or returns true. So the extension's listeners are
      // gathered behind a single one of WebKit's that follows Chrome's rule.
      const worker = typeof ServiceWorkerGlobalScope !== "undefined" && root instanceof ServiceWorkerGlobalScope;
      // When this worker, page or content script began: a worker WebKit
      // started again begins afresh (see scripting.executeScript).
      const shimStarted = Date.now();
      // When its button, a line of its menu or one of its keys was last
      // pressed here (the click events, `quick` in mendArgs).
      let lastGesture = 0;
      // The extension's declarativeNetRequest rules that change request
      // headers, as it wrote them ("updateSessionRules:<id>",
      // "updateDynamicRules:<id>", and "static:<ruleset>:<id>" for its
      // manifest's rulesets). WebKit applies them to its own requests,
      // but not to the extension's fetches the browser sends
      // (ExtensionFetch), which then went without them: VOT's translation
      // request lost the headers its rule sets for its service, and was
      // refused. Those are handed over with each such fetch; the browser
      // applies what matches, only to an address the extension has.
      const headerRules = new Map();
      // Its manifest's own rulesets' header rules ("static:<ruleset>:<id>"),
      // being read: a fetch waits for them (see staticHeaderRules).
      let staticHeadersRead = Promise.resolve();
      // Chrome tells an extension of its own requests too: a webRequest
      // listener in its worker hears the worker's fetch, tab -1. WebKit
      // tells of the requests tabs make, and one the browser sends for the
      // extension (ExtensionFetch) no engine sees at all. Similarweb's
      // worker learns who you are from a fetch of its own and reads the
      // Cookie header of that very request in onSendHeaders, to keep
      // "mixpanelCookie", an empty object when there is no such cookie; its
      // panel reads `.distinct_id` of what was kept, and with nothing kept
      // threw, its spinner turning for good. So the listeners for what is
      // sent are kept here as they are added, and told of each fetch the
      // browser sends from this same page or worker, with the headers that
      // went out (the Cookie header only to one that asked for
      // "extraHeaders", as in Chrome).
      const ownRequests = { onBeforeSendHeaders: [], onSendHeaders: [] };
      // A match pattern against an address, as webRequest's filter reads one.
      const patternMatches = (pattern, url) => {
        if (pattern === "<all_urls>") return /^https?:$/.test(url.protocol);
        const parts = /^(\*|https?):\/\/(\*|(?:\*\.)?[^/*]+)(\/.*)$/.exec(String(pattern));
        if (!parts || !/^https?:$/.test(url.protocol)) return false;
        if (parts[1] !== "*" && parts[1] + ":" !== url.protocol) return false;
        // A pattern names no port and matches them all.
        const host = parts[2].toLowerCase(), name = url.hostname.toLowerCase();
        if (host !== "*" && (host.startsWith("*.") ? name !== host.slice(2) && !name.endsWith(host.slice(1)) : name !== host)) return false;
        const path = new RegExp("^" + parts[3].split("*").map((p) => p.replace(/[.+?^${}()|[\]\\]/g, "\\$&")).join(".*") + "$");
        return path.test(url.pathname + url.search);
      };
      const hearsOwn = (entry, address) => {
        const filter = entry.filter || {};
        if (filter.tabId !== undefined && filter.tabId !== -1) return false;
        if (filter.windowId !== undefined && filter.windowId !== -1) return false;
        if (Array.isArray(filter.types) && !filter.types.includes("xmlhttprequest")) return false;
        let url;
        try { url = new URL(address); } catch (e) { return false; }
        return Array.isArray(filter.urls) && filter.urls.some((p) => patternMatches(p, url));
      };
      // What the browser is asked to say of a fetch it sends: nothing with
      // no listener here, else that it went ("sent"), with its headers
      // ("headers"), the Cookie header among them ("extra").
      const ownTell = () => {
        let tell;
        for (const key of Object.keys(ownRequests)) for (const entry of ownRequests[key]) {
          if (!entry.spec.includes("requestHeaders")) { tell = tell || "sent"; continue; }
          if (entry.spec.includes("extraHeaders")) return "extra";
          tell = "headers";
        }
        return tell;
      };
      // Each listener in a turn of its own, in the order Chrome keeps: one
      // that throws stops neither the others nor the fetch.
      const tellOwn = (number, sent) => {
        for (const key of Object.keys(ownRequests)) for (const entry of ownRequests[key].slice()) {
          if (!hearsOwn(entry, sent.url)) continue;
          const details = { requestId: String(number), url: sent.url, method: sent.method, frameId: -1, parentFrameId: -1,
                            tabId: -1, type: "xmlhttprequest", timeStamp: Date.now(), initiator: root.location.origin };
          if (entry.spec.includes("requestHeaders")) {
            details.requestHeaders = (sent.headers || []).filter((h) => entry.spec.includes("extraHeaders") || String(h[0]).toLowerCase() !== "cookie")
              .map((h) => ({ name: h[0], value: h[1] }));
          }
          setTimeout(() => { if (ownRequests[key].includes(entry)) entry.listener(details); }, 0);
        }
      };
      // Chrome's worker has no background page to get: neither
      // extension.getBackgroundPage nor runtime.getBackgroundPage is there.
      // WebKit has both, and code that tells its background from its pages
      // by `getBackgroundPage() === window` then reads `window`, which a
      // worker doesn't have: Eagle's worker threw so as it loaded its logger,
      // tabs and fetch, never answered its pages, and saved nothing. WebKit
      // won't let the method be removed or covered on its own objects, nor
      // the worker's `chrome` be replaced (its events stop). So the name
      // `window` reads as undefined in the worker instead of throwing:
      // `typeof window` and `self.window` are as before, and a worker that
      // sets `self.window` itself gets what it set. Only for an extension
      // whose scripts ask for getBackgroundPage at all (ExtensionShims
      // .shim(for:)): the name is there to be found, so `'window' in self`
      // reads true, and Readwise Highlighter's worker, which sets
      // `self.window = globalThis` only when that reads false, as it does
      // in Chrome, then threw on `'crypto' in window` and never started
      // (no button, no right-click items, nothing saved).
      if (worker && "__SEARCH_NAMES_WINDOW__" !== "no" && !("window" in root)) {
        try {
          Object.defineProperty(root, "window", {
            configurable: true, enumerable: false,
            get: () => undefined,
            set(value) { Object.defineProperty(root, "window", { value, configurable: true, writable: true, enumerable: true }); },
          });
        } catch (e) {}
      }
      // The extension's background, whichever WebKit runs: the worker, or a
      // page — it picks the page when a manifest names scripts as well.
      const background = worker || (!inContent && typeof document !== "undefined" && isBackgroundPage());
      const manifest = (() => { try { return runtime.getManifest(); } catch (e) { return {}; } })();
      const backgroundPage = manifest.background || {};
      const hasWorker = !!(backgroundPage.service_worker || backgroundPage.scripts || backgroundPage.page);
      const offscreenCapable = [...(manifest.permissions || []), ...(manifest.optional_permissions || [])].includes("offscreen");
      // A script a worker imports that isn't there: Chrome throws at once.
      // WebKit goes looking for it first, and while it does, runs the
      // promises already waiting — code that notes "still starting" until
      // its first promise settles (Tampermonkey) then thinks startup is
      // over, and refuses its own listeners. The extension's files are
      // known, so a missing one is refused the way Chrome refuses it, and
      // an empty one — Tampermonkey's test.js — isn't fetched at all.
      // The static routing API of Chrome's service workers (install
      // event.addRoutes) — a speed-up, so nothing is lost without it.
      // WebKit's install event is a plain ExtendableEvent: there is no
      // InstallEvent to give it to, and Stylus's install handler threw.
      const Install = root.InstallEvent || root.ExtendableEvent;
      if (worker && typeof Install === "function" && !Install.prototype.addRoutes) {
        Install.prototype.addRoutes = () => Promise.resolve();
      }
      // clients.matchAll() in an extension's worker: Chrome lists the
      // extension's own pages that are open — its popup, its pages in tabs.
      // WebKit lists none, so an extension that checks whether its popup is
      // open before sending it news always hears no: 1Password's popup
      // stays on "connecting to the app" for ever, the answer from the app
      // never passed on. The browser knows which pages are open, so they
      // are added to the list; a message posted to one reaches it through
      // a channel the pages listen on, as a message from the worker.
      // The other way round, a page reaches the worker through
      // navigator.serviceWorker, and the worker answers the page a message
      // came from — ScriptCat's worker hands each GM_xmlhttpRequest to its
      // offscreen document so. Here no worker controls the extension's
      // pages, so a page is given one that posts to the worker over the same
      // channel, and a message either way says who sent it. A port handed
      // over with a message can't cross the channel: it stays with the
      // sender, and each side keeps its end under the same key, so what is
      // posted on either end comes out of the other — both ways, as in
      // Chrome (Zotero's offscreen page says it is ready on its port). Each
      // message says which side it is for: two pages at one address both
      // hold a port the worker hands "that page", and neither is the worker.
      const clientsChannel = typeof BroadcastChannel === "function" && !inContent && !embedded ? new BroadcastChannel("search-clients") : null;
      const heldPorts = new Map();
      const side = worker ? "worker" : "page", other = worker ? "page" : "worker";
      const handOver = (transfer) => (Array.isArray(transfer) ? transfer : (transfer && transfer.transfer) || [])
        .filter((p) => p instanceof MessagePort)
        .map((port) => {
          const key = Math.random().toString(36).slice(2);
          heldPorts.set(key, port);
          port.onmessage = (e) => { try { clientsChannel.postMessage({ port: key, to: other, data: e.data }); } catch (x) {} };
          return key;
        });
      const answered = (data) => {
        if (typeof data.port !== "string") return false;
        const port = data.to === side ? heldPorts.get(data.port) : null;
        if (port) port.postMessage(data.data);
        return true;
      };
      const messageFrom = (source, data, keys) => {
        const ports = (Array.isArray(keys) ? keys : []).map((key) => {
          const pair = new MessageChannel();
          heldPorts.set(key, pair.port1);
          pair.port1.onmessage = (e) => clientsChannel.postMessage({ port: key, to: other, data: e.data });
          return pair.port2;
        });
        const event = new MessageEvent("message", { data, ports, origin: location.origin });
        if (source) Object.defineProperty(event, "source", { value: source });
        return event;
      };
      if (worker && clientsChannel && root.clients && typeof root.clients.matchAll === "function") {
        const matchAll = root.clients.matchAll.bind(root.clients);
        const client = (p) => ({
          id: "search-" + p.id, url: p.url, type: "window", frameType: "top-level",
          visibilityState: p.visible ? "visible" : "hidden", focused: !!p.focused,
          postMessage: (data, transfer) => { try { clientsChannel.postMessage({ url: p.url, data, ports: handOver(transfer) }); } catch (e) {} },
          focus() { return Promise.resolve(this); },
          navigate: () => Promise.resolve(null),
        });
        const pages = async () => { try { return (await native("clients.pages", [])) || []; } catch (e) { return []; } };
        put(root.clients, "matchAll", async (options) => {
          const type = (options && options.type) || "window";
          const windows = type === "window" || type === "all";
          const [own, open] = await Promise.all([matchAll(options), windows ? pages() : []]);
          const found = [...own];
          if (!windows) return found;
          const listed = new Set(found.map((c) => c.url));
          return found.concat(open.filter((p) => p && typeof p.url === "string" && !listed.has(p.url)).map(client));
        });
        clientsChannel.onmessage = ({ data }) => {
          if (!data || answered(data) || typeof data.from !== "string") return;
          root.dispatchEvent(messageFrom(client({ id: data.from, url: data.from }), data.data, data.ports));
        };
      } else if (clientsChannel && !background && typeof navigator !== "undefined" && navigator.serviceWorker) {
        const container = navigator.serviceWorker;
        const script = (() => { try { return (runtime.getManifest().background || {}).service_worker; } catch (e) { return null; } })();
        const controller = script && !container.controller ? {
          scriptURL: new URL(script, location.origin + "/").href, state: "activated", onstatechange: null, onerror: null,
          postMessage: (data, transfer) => { try { clientsChannel.postMessage({ from: location.href, data, ports: handOver(transfer) }); } catch (e) {} },
          addEventListener: () => {}, removeEventListener: () => {}, dispatchEvent: () => true,
        } : null;
        clientsChannel.onmessage = ({ data }) => {
          if (!data || answered(data) || data.url !== location.href) return;
          try { container.dispatchEvent(messageFrom(controller, data.data, data.ports)); } catch (e) {}
        };
        // `ready` brings WebKit's own registration, with every method a real
        // one has (a made-up one would throw at showNotification…), but its
        // `active` is the stand-in: WebKit's never reaches the extension's
        // worker, and pages post to it as Chrome's docs show (Zotero does).
        if (controller) {
          kept.add(container);
          let own = controller;
          try { Object.defineProperty(container, "controller", { configurable: true, get: () => own }); } catch (e) {}
          const readyOf = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(container), "ready");
          if (readyOf && typeof readyOf.get === "function") {
            let ready = null;
            try {
              Object.defineProperty(container, "ready", { configurable: true, get: () => ready || (ready = readyOf.get.call(container).then((registration) => {
                if (registration) { try { Object.defineProperty(registration, "active", { configurable: true, get: () => controller }); } catch (e) {} }
                return registration;
              })) });
            } catch (e) {}
          }
          // A page that, told a worker controls it, loads a script of its
          // own the extension doesn't ship counts on that worker's fetch
          // handler to make it, as Chrome lets it: Stylus's popup writes in
          // <script src="data?…"> for its first data. WebKit's worker never
          // sees an extension page's requests, the script fails, and the
          // page, sure it has its data, stopped there: a blank popup. Such a
          // page is told no worker controls it, which sends it the way
          // Chrome's pages go without one, and `ready` brings it the same
          // stand-in to talk to the worker through. The failed script is
          // parser-inserted, so this happens before the page's next one.
          const shipped = new Set(__SEARCH_SCRIPTS__.map((p) => p.replace(/^-/, "")));
          const registration = {
            active: controller, installing: null, waiting: null, scope: location.origin + "/",
            update() { return Promise.resolve(this); }, unregister: () => Promise.resolve(false),
            addEventListener: () => {}, removeEventListener: () => {}, dispatchEvent: () => true,
          };
          if (typeof document !== "undefined") document.addEventListener("error", (e) => {
            const s = e.target;
            if (!own || !(s instanceof HTMLScriptElement) || !s.src) return;
            let url; try { url = new URL(s.src); } catch (x) { return; }
            if (url.origin !== location.origin || shipped.has(decodeURIComponent(url.pathname))) return;
            own = null;
            try { Object.defineProperty(container, "ready", { configurable: true, get: () => Promise.resolve(registration) }); } catch (x) {}
          }, true);
        }
      }
      // A frame on one of the extension's sandbox pages is pointed at
      // ExtensionSandbox, which serves it as Chrome does, before its first
      // load commits. Only in the views Search gives that handler: not
      // WebKit's background page, nor a page framed in a website. One the
      // page's own policy refuses there gets its address back, and loads as
      // it did before. A shadow root's frames are its own to tell of, and
      // Zotero Connector keeps its in a closed one (#2541).
      const listed = (manifest.sandbox || {}).pages;
      const sandboxPages = new Set((Array.isArray(listed) ? listed : []).map((p) => "/" + String(p).replace(/^\/+/, "")));
      if (sandboxPages.size && !background && !embedded && !inContent && typeof MutationObserver === "function"
          && location.protocol === "chrome-extension:") {
        const sandboxOrigin = "chrome-extension-sandbox://" + location.host;
        const pointed = new Map(), refused = new WeakSet();
        const point = (frame) => {
          const src = frame.getAttribute("src");
          let url, path;
          if (!src || refused.has(frame)) return;
          try { url = new URL(src, document.baseURI); path = decodeURIComponent(url.pathname); } catch (e) { return; }
          if (url.origin === location.origin && sandboxPages.has(path)) {
            const to = sandboxOrigin + url.pathname + url.search + url.hash;
            pointed.set(frame, src);
            frame.setAttribute("src", to);
          }
        };
        const look = (node) => node instanceof HTMLIFrameElement ? point(node) : node.querySelectorAll && node.querySelectorAll("iframe[src]").forEach(point);
        const watcher = new MutationObserver((records) => { for (const r of records) r.type === "attributes" ? look(r.target) : r.addedNodes.forEach(look); });
        const watch = (node) => watcher.observe(node, { childList: true, subtree: true, attributes: true, attributeFilter: ["src"] });
        watch(document);
        const attachShadow = Element.prototype.attachShadow;
        Element.prototype.attachShadow = function () {
          const shadow = attachShadow.apply(this, arguments);
          watch(shadow);
          return shadow;
        };
        document.addEventListener("securitypolicyviolation", (e) => {
          if (!/^(frame|child|default)-src/.test(e.effectiveDirective || e.violatedDirective || "") || !String(e.blockedURI).startsWith(sandboxOrigin)) return;
          for (const [frame, src] of pointed) {
            if (!String(frame.getAttribute("src")).startsWith(sandboxOrigin)) continue;
            refused.add(frame);
            pointed.delete(frame);
            frame.setAttribute("src", src);
          }
        }, true);
      }
      // The same thread, the same trap: a CryptoKey put into IndexedDB from
      // the worker is wrapped by asking the main thread for the key that
      // seals it, and the worker waits for an answer that can never come —
      // the worker and every page of the extension froze for good, its
      // popup an empty dark box (NordPass, idea 439). So a value holding a
      // CryptoKey is refused at once with the DataCloneError of a browser
      // that can't store one, which libraries already fall back from.
      if (worker && root.IDBObjectStore && typeof root.CryptoKey === "function") {
        const holdsKey = (value) => {
          const seen = new Set(), todo = [value];
          let n = 0;
          while (todo.length && n++ < 20000) {
            const v = todo.pop();
            if (!v || typeof v !== "object" || seen.has(v)) continue;
            if (v instanceof CryptoKey) return true;
            seen.add(v);
            if (ArrayBuffer.isView(v) || v instanceof ArrayBuffer || (Blob && v instanceof Blob)) continue;
            if (v instanceof Map) { for (const [k, x] of v) todo.push(k, x); continue; }
            if (v instanceof Set) { for (const x of v) todo.push(x); continue; }
            for (const k of Object.keys(v)) todo.push(v[k]);
          }
          return false;
        };
        const refuse = () => new DOMException("A CryptoKey can't be stored from an extension's service worker in this browser.", "DataCloneError");
        const guard = (proto, name) => {
          const original = proto && proto[name];
          if (typeof original !== "function") return;
          Object.defineProperty(proto, name, { configurable: true, writable: true, value: function (value, ...rest) {
            if (holdsKey(value)) throw refuse();
            return original.call(this, value, ...rest);
          } });
        };
        guard(root.IDBObjectStore.prototype, "put");
        guard(root.IDBObjectStore.prototype, "add");
        if (root.IDBCursor) guard(root.IDBCursor.prototype, "update");
      }
      // WebKit runs an extension's worker on its web process's main thread,
      // and a worker's WebSocket waits there for the main thread to set up
      // its channel — for itself, for ever: the worker and every page of the
      // extension freeze. 1Password opens one as a sign-in succeeds. So a
      // worker's socket is made by the browser (ExtensionSocket.swift) and
      // its frames come and go over a native port.
      if (worker && typeof root.WebSocket === "function" && runtime && typeof runtime.connectNative === "function") {
        const connectNative = runtime.connectNative.bind(runtime);
        const encode = (bytes) => { let s = ""; for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000)); return btoa(s); };
        const decode = (text) => { const s = atob(text), bytes = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) bytes[i] = s.charCodeAt(i); return bytes.buffer; };
        const states = { CONNECTING: 0, OPEN: 1, CLOSING: 2, CLOSED: 3 };
        class WebSocket extends EventTarget {
          #port; #state = 0; #queue = Promise.resolve(); #origin; #hello; #closing;
          constructor(url, protocols) {
            super();
            let parsed;
            try { parsed = new URL(url, location.href); } catch (e) { throw new DOMException("The URL '" + url + "' is invalid.", "SyntaxError"); }
            if (parsed.protocol === "http:") parsed.protocol = "ws:";
            if (parsed.protocol === "https:") parsed.protocol = "wss:";
            if (!/^wss?:$/.test(parsed.protocol) || parsed.hash) throw new DOMException("The URL '" + url + "' is invalid.", "SyntaxError");
            const list = protocols === undefined ? [] : (Array.isArray(protocols) ? protocols : [protocols]).map(String);
            Object.defineProperty(this, "url", { value: parsed.href, enumerable: true });
            this.#origin = parsed.origin;
            this.protocol = ""; this.extensions = ""; this.binaryType = "blob"; this.bufferedAmount = 0;
            this.onopen = null; this.onmessage = null; this.onerror = null; this.onclose = null;
            this.#hello = { open: this.url, protocols: list, userAgent: navigator.userAgent };
            this.#connect();
          }
          // WebKit drops what a worker posts on a port it has only just
          // opened, without a word either way. So the opening is said again,
          // on the same port, until the browser answers anything at all.
          #connect() {
            const port = connectNative("search.socket");
            let ready = false, tries = 0;
            this.#port = port;
            const again = () => {
              if (ready || this.#state === 3) return;
              if (tries++ >= 20) { this.#fire("error"); this.#closed(1006, "", false); return; }
              try { port.postMessage(this.#hello); } catch (e) {}
              setTimeout(again, 100 * Math.min(tries, 5));
            };
            port.onMessage.addListener((m) => {
              if (!ready) ready = true;
              if (m && m.ready === true) return;
              this.#take(m);
            });
            port.onDisconnect.addListener(() => {
              if (this.#state === 3) return;
              this.#fire("error");
              this.#closed(1006, "", false);
            });
            again();
          }
          get readyState() { return this.#state; }
          #fire(type, init) {
            let event;
            if (type === "message") event = new MessageEvent("message", init);
            else if (type === "close" && typeof CloseEvent === "function") event = new CloseEvent("close", init);
            else { event = new Event(type); if (init) for (const k in init) Object.defineProperty(event, k, { value: init[k] }); }
            const handler = this["on" + type];
            if (typeof handler === "function") { try { handler.call(this, event); } catch (e) { setTimeout(() => { throw e; }); } }
            this.dispatchEvent(event);
          }
          #closed(code, reason, wasClean) {
            this.#state = 3;
            try { this.#port.disconnect(); } catch (e) {}
            this.#fire("close", { code, reason, wasClean });
          }
          #take(m) {
            if (!m || this.#state === 3) return;
            // Closed while connecting: the browser may have opened it anyway,
            // if the close was lost or came before the opening. Say it again.
            if ("opened" in m && this.#state === 2) { try { this.#port.postMessage(this.#closing); } catch (e) {} }
            else if ("opened" in m) { this.protocol = m.opened; this.#state = 1; this.#fire("open"); }
            else if ("text" in m) this.#fire("message", { data: m.text, origin: this.#origin });
            else if ("binary" in m) {
              const buffer = decode(m.binary);
              this.#fire("message", { data: this.binaryType === "arraybuffer" ? buffer : new Blob([buffer]), origin: this.#origin });
            }
            else if ("failed" in m) this.#fire("error");
            else if ("closed" in m) this.#closed(m.closed, m.reason || "", !!m.clean);
          }
          send(data) {
            if (this.#state === 0) throw new DOMException("WebSocket is still in CONNECTING state.", "InvalidStateError");
            if (this.#state !== 1) return;
            const post = (message) => { try { this.#port.postMessage(message); } catch (e) {} };
            if (typeof data === "string") { this.#queue = this.#queue.then(() => post({ send: data })); return; }
            const bytes = data instanceof ArrayBuffer ? Promise.resolve(new Uint8Array(data))
              : ArrayBuffer.isView(data) ? Promise.resolve(new Uint8Array(data.buffer, data.byteOffset, data.byteLength))
              : data instanceof Blob ? data.arrayBuffer().then((b) => new Uint8Array(b))
              : Promise.resolve(null);
            this.#queue = this.#queue.then(() => bytes).then((b) => b ? post({ sendBinary: encode(b) }) : post({ send: String(data) }));
          }
          close(code, reason) {
            if (code !== undefined && code !== 1000 && !(code >= 3000 && code <= 4999)) {
              throw new DOMException("The close code must be either 1000, or between 3000 and 4999. " + code + " is neither.", "InvalidAccessError");
            }
            if (this.#state >= 2) return;
            this.#state = 2;
            const message = this.#closing = { close: code === undefined ? 1000 : code, reason: reason === undefined ? "" : String(reason) };
            this.#queue = this.#queue.then(() => { try { this.#port.postMessage(message); } catch (e) {} });
          }
        }
        for (const [k, v] of Object.entries(states)) { Object.defineProperty(WebSocket, k, { value: v }); Object.defineProperty(WebSocket.prototype, k, { value: v }); }
        Object.defineProperty(root, "WebSocket", { value: WebSocket, configurable: true, writable: true });
      }
      // A fetch with credentials from the extension's own page or worker to
      // another site goes through the browser (ExtensionFetch.swift), which
      // sends it as Chrome does for a host the extension has been granted:
      // with the site's SameSite=Lax cookies, which WebKit withholds from an
      // extension's requests. For anything else the browser says "pass", and
      // WebKit's fetch runs.
      if (runtime && typeof runtime.connectNative === "function" && typeof root.fetch === "function"
          && typeof runtime.getURL === "function" && root.location && root.location.origin + "/" === runtime.getURL("/")) {
        const original = root.fetch;
        const connect = runtime.connectNative.bind(runtime);
        const encode = (bytes) => { let s = ""; for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000)); return btoa(s); };
        const decode = (text) => { const s = atob(text), bytes = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) bytes[i] = s.charCodeAt(i); return bytes; };
        let sequence = 0;
        // Whether this is the extension's popup page: its fetch then goes
        // with the cookies of the window the popup was opened from.
        let popupPage = false;
        try {
          const manifest = runtime.getManifest(), action = manifest.action || manifest.browser_action || {};
          popupPage = !worker && typeof action.default_popup === "string" && !!action.default_popup
            && root.location.pathname === new URL(action.default_popup, root.location.origin + "/").pathname;
        } catch (e) {}
        // What may wait unread in a response's stream before it fails.
        const unreadLimit = 64 * 1024 * 1024;
        const throughBrowser = (input, init, fallback, forXHR = false) => {
          // Read cheaply first: only credentials "include" is the browser's,
          // and "same-origin", the default, too: Chrome counts a granted
          // host as the extension's own origin, so its cookies go with a
          // plain fetch there. Save to Notion's popup asks Notion's API so
          // and, given no session, said "Log in" while its tabs were signed
          // in. From the worker as from a page: Brandsearch's asks its site
          // for the account with its token and no word about credentials,
          // the site lets a request in on its session cookie alone, and
          // without it answered with its sign-in page, which the panel read
          // as the account: it stayed grey.
          // Any other fetch goes on untouched, its body unread.
          let credentials;
          try {
            credentials = init && init.credentials !== undefined ? String(init.credentials)
              : (input instanceof Request ? input.credentials : "same-origin");
          } catch (e) { return fallback(); }
          // From the worker, also any fetch to an app on this Mac (localhost,
          // 127.0.0.1, [::1]): WebKit holds a worker's fetch to CORS even for
          // a host the extension declares, and an app's local server
          // (Eagle's, on localhost:41595) sends no CORS headers, as Chrome
          // never asks for them. The request got there and its answer was
          // thrown away: "Load failed", and nothing saved to Eagle. The
          // browser still sends it only if the extension has been granted
          // the address.
          const loopback = () => {
            try {
              const u = new URL(input instanceof Request ? input.url : String(input), root.location.href);
              return /^https?:$/.test(u.protocol) && ["localhost", "127.0.0.1", "[::1]"].includes(u.hostname);
            } catch (e) { return false; }
          };
          if (!forXHR && credentials !== "include" && credentials !== "same-origin" && !(worker && loopback())) {
            return fallback();
          }
          // A copy to read, so the page's own Request keeps its body for
          // WebKit's fetch if the browser passes.
          let request, url;
          try { request = new Request(input instanceof Request ? input.clone() : input, init); url = new URL(request.url); }
          catch (e) { return fallback(); }
          if (!/^https?:$/.test(url.protocol) || url.origin === root.location.origin) return fallback();
          return (async () => {
            let body = null;
            if (request.method !== "GET" && request.method !== "HEAD") {
              try { body = encode(new Uint8Array(await request.arrayBuffer())); } catch (e) { return fallback(); }
            }
            await staticHeadersRead;
            const number = ++sequence, id = number + "-" + Math.random().toString(36).slice(2);
            const hello = { fetch: id, url: request.url, method: request.method, headers: [...request.headers], body,
                            redirect: request.redirect, userAgent: navigator.userAgent, credentials, popup: popupPage, xhr: forXHR,
                            headerRules: headerRules.size ? [...headerRules.values()] : undefined, tell: ownTell() };
            return await new Promise((resolve, reject) => {
              let port;
              try { port = connect("search.fetch"); } catch (e) { resolve(fallback()); return; }
              let accepted = false, tries = 0, bounced = 0, controller = null, done = false;
              const close = () => { try { port.disconnect(); } catch (e) {} };
              // The browser never took it: WebKit's fetch, as without it. Not
              // for a request that changes something, which may already have
              // gone out unanswered: sent twice, a POST would be done twice.
              const safe = ["GET", "HEAD", "OPTIONS"].includes(request.method);
              const notTaken = () => {
                if (done) return;
                if (!safe) return fail(false);
                done = true; close(); resolve(fallback());
              };
              const fail = (abort) => {
                if (done) return; done = true; close();
                const error = abort ? new DOMException("The operation was aborted.", "AbortError") : new TypeError("Load failed");
                if (controller) { try { controller.error(error); } catch (e) {} } else reject(error);
              };
              const signal = request.signal;
              if (signal) { if (signal.aborted) return fail(true); signal.addEventListener("abort", () => fail(true)); }
              const again = () => {
                if (accepted || done) return;
                if (tries++ >= 20) return notTaken();
                try { port.postMessage(hello); } catch (e) {}
                setTimeout(again, 100 * Math.min(tries, 5));
              };
              port.onMessage.addListener((m) => {
                if (!m || done) return;
                // A worker's first words on a port can come back to it
                // instead of reaching the browser (see below). Said again
                // at once rather than at `again`'s next turn, 100 ms on: a
                // worker's plain fetches are many.
                if (m.fetch === id) { if (!accepted && bounced++ < 5) { try { port.postMessage(hello); } catch (e) {} } return; }
                if (m.accepted === id) { accepted = true; return; }
                // Gone out, and again at each redirect followed: for this
                // page's or worker's own webRequest listeners (ownRequests).
                if (m.sent) { accepted = true; tellOwn(number, m.sent); return; }
                if (m.pass) { done = true; close(); resolve(fallback()); return; }
                if (m.head && m.head.opaqueRedirect) {
                  // redirect: "manual", as Chrome answers it: a response of
                  // type opaqueredirect, status 0, nothing readable.
                  done = true; close();
                  const response = Response.error();
                  try { Object.defineProperty(response, "type", { value: "opaqueredirect" }); Object.defineProperty(response, "url", { value: m.head.url }); } catch (e) {}
                  resolve(response);
                  return;
                }
                if (m.head) {
                  accepted = true;
                  const stream = new ReadableStream({ start(c) { controller = c; }, cancel() { done = true; close(); } },
                                                    { highWaterMark: 0, size: (chunk) => chunk.byteLength });
                  const empty = [101, 204, 205, 304].includes(m.head.status) || request.method === "HEAD";
                  let response;
                  try { response = new Response(empty ? null : stream, { status: m.head.status, statusText: m.head.statusText || "", headers: m.head.headers }); }
                  catch (e) { return fail(false); }
                  try { Object.defineProperty(response, "url", { value: m.head.url }); Object.defineProperty(response, "redirected", { value: !!m.head.redirected }); } catch (e) {}
                  resolve(response);
                  return;
                }
                if (m.chunk) {
                  if (!controller) return;
                  controller.enqueue(decode(m.chunk));
                  if (controller.desiredSize !== null && -controller.desiredSize > unreadLimit) fail(false);
                }
                else if (m.end) { done = true; if (controller) { try { controller.close(); } catch (e) {} } close(); }
                else if (m.failed) fail(false);
              });
              port.onDisconnect.addListener(() => { if (done) return; if (accepted) fail(false); else notTaken(); });
              again();
            });
          })();
        };
        Object.defineProperty(root, "fetch", { configurable: true, writable: true, value: function fetch(input, init) {
          return throughBrowser(input, init, () => original.apply(this, arguments));
        } });
        // A website's WebKit process applies the website's CORS restriction
        // even to an extension-origin frame. An API request with an
        // Authorization header can fail there while the same request from
        // the extension's top-level page succeeds. Use the same
        // host-permission checked transport as fetch, without browser
        // credentials. A credentialed XHR needs the calling frame's store,
        // which the native port cannot identify. Leave it with WebKit.
        if (embedded && typeof root.XMLHttpRequest === "function") {
          const NativeXHR = root.XMLHttpRequest;
          const supported = new Set(["", "text", "json", "arraybuffer", "blob"]);
          class XMLHttpRequest extends NativeXHR {
            #request = null;
            #exchange = null;
            #usesUpload = false;
            open(method, address, async = true, ...auth) {
              if (this.#exchange) {
                this.#discard(this.#exchange);
                super.abort();
              }
              this.#request = null;
              super.open(method, address, async, ...auth);
              if (!async || auth.length || typeof address !== "string" || typeof method !== "string") return;
              const url = new URL(address, location.href);
              if (/^https?:$/.test(url.protocol) && url.origin !== location.origin) {
                this.#request = { method, url: url.href, headers: new Headers() };
              }
            }
            setRequestHeader(name, value) {
              if (this.#exchange) throw new DOMException("The request has already been sent.", "InvalidStateError");
              super.setRequestHeader(name, value);
              this.#request?.headers.append(name, value);
            }
            overrideMimeType(type) {
              super.overrideMimeType(type);
              if (this.#request) this.#request.mime = String(type);
            }
            send(body = null) {
              const request = this.#request, type = this.responseType;
              if (this.#exchange) throw new DOMException("The request has already been sent.", "InvalidStateError");
              // Keep upload events and document serialization with WebKit.
              if (!request || !request.headers.get("authorization") || !supported.has(type)
                  || this.withCredentials || this.#usesUpload || body instanceof Document) {
                this.#request = null;
                return super.send(body);
              }
              if (super.readyState !== 1) throw new DOMException("The request is not open.", "InvalidStateError");
              const signal = new AbortController();
              const exchange = this.#exchange = { signal, state: 1, type, response: null, text: "", value: null, loaded: 0, timer: null };
              if (this.timeout) exchange.timer = setTimeout(() => this.#finish(exchange, "timeout"), this.timeout);
              const { url, method, headers } = request;
              const init = { method, headers, signal: signal.signal, credentials: "omit" };
              if (!["GET", "HEAD"].includes(method.toUpperCase())) init.body = body;
              Promise.resolve(throughBrowser(url, init, () => null, true)).then(async (response) => {
                if (!this.#current(exchange)) return;
                if (!response) {
                  this.#discard(exchange);
                  this.#request = null;
                  try { super.send(body); }
                  catch (e) { this.#exchange = exchange; this.#finish(exchange, "error"); }
                  return;
                }
                this.dispatchEvent(new ProgressEvent("loadstart"));
                if (!this.#current(exchange)) return;
                exchange.response = response;
                this.#advance(exchange, 2);
                if (!this.#current(exchange)) return;
                const data = await response.arrayBuffer();
                if (!this.#current(exchange)) return;
                const mime = request.mime || response.headers.get("content-type") || "";
                exchange.loaded = data.byteLength;
                if (type === "arraybuffer") exchange.value = data;
                else if (type === "blob") exchange.value = new Blob([data], { type: mime });
                else {
                  const charset = /;\s*charset\s*=\s*["']?([^"';\s]+)/i.exec(mime)?.[1];
                  let decoder;
                  try { decoder = new TextDecoder(type === "json" ? "utf-8" : charset); }
                  catch (e) { decoder = new TextDecoder(); }
                  exchange.text = decoder.decode(data);
                  if (type === "json") { try { exchange.value = JSON.parse(exchange.text); } catch (e) {} }
                  else exchange.value = exchange.text;
                }
                this.#advance(exchange, 3);
                if (!this.#current(exchange)) return;
                this.dispatchEvent(new ProgressEvent("progress", { loaded: exchange.loaded }));
                this.#finish(exchange, "load");
              }).catch(() => this.#finish(exchange, "error"));
            }
            abort() {
              const exchange = this.#exchange;
              if (!exchange) return super.abort();
              if (exchange.state !== 4) this.#finish(exchange, "abort");
              if (this.#exchange === exchange) {
                exchange.state = 0;
                exchange.response = null;
                exchange.value = null;
                exchange.text = "";
              }
            }
            #current(exchange) { return this.#exchange === exchange && exchange.state > 0 && exchange.state < 4; }
            #discard(exchange) {
              clearTimeout(exchange.timer);
              this.#exchange = null;
              exchange.signal?.abort();
            }
            #advance(exchange, state) {
              exchange.state = state;
              this.dispatchEvent(new Event("readystatechange"));
            }
            #finish(exchange, event) {
              if (!this.#current(exchange)) return;
              clearTimeout(exchange.timer);
              if (event !== "load") {
                exchange.signal?.abort();
                exchange.response = null;
                exchange.text = "";
                exchange.value = null;
                exchange.loaded = 0;
              }
              exchange.signal = null;
              this.#advance(exchange, 4);
              if (this.#exchange !== exchange) return;
              this.dispatchEvent(new ProgressEvent(event, { loaded: exchange.loaded }));
              if (this.#exchange === exchange) this.dispatchEvent(new ProgressEvent("loadend", { loaded: exchange.loaded }));
            }
            get upload() { this.#usesUpload = true; return super.upload; }
            get readyState() { return this.#exchange?.state ?? super.readyState; }
            get status() { return this.#exchange ? this.#exchange.response?.status ?? 0 : super.status; }
            get statusText() { return this.#exchange ? this.#exchange.response?.statusText ?? "" : super.statusText; }
            get responseURL() { return this.#exchange ? this.#exchange.response?.url ?? "" : super.responseURL; }
            get response() { return this.#exchange ? this.#exchange.value : super.response; }
            get responseXML() { return this.#exchange ? null : super.responseXML; }
            get responseText() {
              if (!this.#exchange) return super.responseText;
              if (!["", "text"].includes(this.#exchange.type)) throw new DOMException("The response is not text.", "InvalidStateError");
              return this.#exchange.text;
            }
            getResponseHeader(name) {
              return this.#exchange ? this.#exchange.response?.headers.get(name) ?? null : super.getResponseHeader(name);
            }
            getAllResponseHeaders() {
              if (!this.#exchange) return super.getAllResponseHeaders();
              if (!this.#exchange.response) return "";
              return [...this.#exchange.response.headers].map(([k, v]) => k + ": " + v + "\r\n").join("");
            }
          }
          Object.defineProperty(root, "XMLHttpRequest", { value: XMLHttpRequest, configurable: true, writable: true });
        }
      }
      // The same loss meets a worker's port to an app on the Mac: what it
      // posts in its first moments never reaches the app, and comes back to
      // the worker's own listeners instead. iCloud Passwords says hello to
      // its helper that way, and without the helper's answer asks for the
      // code again and again. So on such a port, what the extension posts
      // is held from its first message until the browser says the port has
      // arrived — asked on the same port, as the socket asks — and then sent
      // in order. WebKit won't let connectNative be replaced in a worker, so
      // this is done on what every port shares, found through a port to the
      // browser itself; the question and the answer are kept from the
      // extension's listeners, and never reach the app.
      if (worker && runtime && typeof runtime.connectNative === "function") {
        let found = null;
        try { found = runtime.connectNative("search"); found.disconnect(); } catch (e) {}
        const portProto = found && Object.getPrototypeOf(found);
        const eventProto = found && found.onMessage && Object.getPrototypeOf(found.onMessage);
        if (portProto && eventProto && typeof portProto.postMessage === "function" && typeof eventProto.addListener === "function") {
          // Ports that go to the extension's own pages or tabs, not an app.
          const toPages = new WeakSet();
          for (const [space, name] of [[runtime, "connect"], [chrome.tabs, "connect"]]) {
            const connect = space && space[name];
            if (typeof connect !== "function") continue;
            put(space, name, (...args) => { const port = connect.apply(space, args); try { toPages.add(port); } catch (e) {} return port; });
          }
          const post = portProto.postMessage, add = eventProto.addListener, remove = eventProto.removeListener, has = eventProto.hasListener;
          const ours = (m) => !!m && typeof m === "object" && "__searchNative" in m;
          // Ports seen, each with what waits to be sent (null once it may go).
          const ports = new WeakMap();
          const start = (port) => {
            const state = { held: [] };
            let tries = 0;
            const flush = () => { const list = state.held; state.held = null; for (const m of list || []) post.call(port, m); };
            const again = () => {
              if (!state.held) return;
              // Unanswered, they go anyway: no worse than before.
              if (tries++ >= 20) { flush(); return; }
              try { post.call(port, { __searchNative: "here?" }); } catch (e) {}
              setTimeout(again, 100 * Math.min(tries, 5));
            };
            add.call(port.onMessage, (m) => {
              if (m && m.__searchNative === "here" && state.held) flush();
              // WebKit keeps a worker only while it has posted on an open
              // port in the last two minutes; what arrives on one doesn't
              // count. The browser's word now and then is answered on the
              // port, so a worker holding a port to an app stays, as in
              // Chrome — iCloud Passwords otherwise forgets it was paired.
              if (m && m.__searchNative === "alive") { try { post.call(port, { __searchNative: "beat" }); } catch (e) {} }
            });
            add.call(port.onDisconnect, () => { state.held = null; });
            again();
            return state;
          };
          put(portProto, "postMessage", function (message) {
            let state = ports.get(this);
            if (!state) {
              const native = !toPages.has(this) && this.sender == null && typeof this.name === "string" && !/^search(\.|$)/.test(this.name);
              state = native ? start(this) : { held: null };
              ports.set(this, state);
            }
            if (state.held) { state.held.push(message); return; }
            return post.call(this, message);
          });
          // A port's listeners, and only a port's (the namespaces' own
          // events are kept as they are), each behind one that lets the
          // question and the answer pass by.
          const wrapped = new WeakMap();
          const wrapper = (event, f, make) => {
            let byEvent = wrapped.get(event);
            if (!byEvent) { byEvent = new Map(); if (make) wrapped.set(event, byEvent); }
            let w = byEvent.get(f);
            if (!w && make) { w = function (m, ...rest) { if (ours(m)) return; return f.call(this, m, ...rest); }; byEvent.set(f, w); }
            return w;
          };
          put(eventProto, "addListener", function (f) {
            if (kept.has(this) || typeof f !== "function") return add.call(this, f);
            return add.call(this, wrapper(this, f, true));
          });
          put(eventProto, "removeListener", function (f) {
            const w = !kept.has(this) && typeof f === "function" && wrapper(this, f, false);
            if (!w) return remove.call(this, f);
            wrapped.get(this).delete(f);
            return remove.call(this, w);
          });
          put(eventProto, "hasListener", function (f) {
            const w = !kept.has(this) && typeof f === "function" && wrapper(this, f, false);
            return has.call(this, w || f);
          });
        }
      }
      // WebKit gives a worker the user agent of the last web page that set
      // one — Safari's, as Search's tabs send — not the Chrome one the
      // extension's pages have. Code that picks its path by it then takes
      // the Safari one: Bitwarden's asks a Safari app for a reply thousands
      // of times a second and floods the browser.
      // Its pages too: an extension reads navigator.userAgent to pick a code
      // path, a download, a welcome page, and finds nothing it knows in
      // Safari's. (Not WebKit's setting: see Extensions.init.)
      if (!inContent && typeof navigator !== "undefined" && !/ Chrome\//.test(navigator.userAgent)) {
        const chromeUA = navigator.userAgent.replace(/ Version\/[\d.]+.*$/, "").replace(/ Safari\/[\d.]+$/, "") + " Chrome/__SEARCH_CHROME__ Safari/537.36";
        const proto = typeof WorkerNavigator !== "undefined" && worker ? WorkerNavigator.prototype : typeof Navigator !== "undefined" ? Navigator.prototype : null;
        try {
          if (proto) {
            Object.defineProperty(proto, "userAgent", { get: () => chromeUA, configurable: true });
            Object.defineProperty(proto, "appVersion", { get: () => chromeUA.replace(/^Mozilla\//, ""), configurable: true });
            // A page's only: Chrome's worker has no navigator.vendor (the
            // spec gives it to windows alone), and a worker that sets its
            // own found ours read-only. ClickUp's, a module and so strict,
            // threw on `navigator.vendor = …` and never started (idea 1348).
            if (!worker) Object.defineProperty(proto, "vendor", { get: () => "Google Inc.", configurable: true });
            if (!("userAgentData" in navigator)) {
              const major = "__SEARCH_CHROME__".split(".")[0];
              const brands = [{ brand: "Chromium", version: major }, { brand: "Google Chrome", version: major }, { brand: "Not.A/Brand", version: "99" }];
              const low = { brands, mobile: false, platform: "macOS" };
              const mac = (chromeUA.match(/Mac OS X (\d+)[_.](\d+)(?:[_.](\d+))?/) || []).slice(1).map((n) => n || "0").join(".") || "10.15.7";
              const high = {
                architecture: "arm", bitness: "64", model: "", platformVersion: mac, wow64: false,
                fullVersionList: brands.map((b) => ({ brand: b.brand, version: b.version === major ? "__SEARCH_CHROME__" : b.version + ".0.0.0" })),
                uaFullVersion: "__SEARCH_CHROME__",
              };
              const pick = (hints) => Object.assign({}, low, ...(Array.isArray(hints) ? hints : []).filter((h) => h in high).map((h) => ({ [h]: high[h] })));
              const data = Object.assign({}, low, { getHighEntropyValues: (hints) => Promise.resolve(pick(hints)), toJSON: () => low });
              Object.defineProperty(proto, "userAgentData", { get: () => data, configurable: true });
            }
          }
        } catch (e) {}
      }
      // While a worker's importScripts runs, WebKit turns the run loop to
      // fetch the file: timers fire, and events are handed over, before the
      // listeners in that file are in (see `hold`).
      let importing = 0;
      if (worker && typeof root.importScripts === "function") {
        const shipped = new Set(), empty = new Set();
        for (const p of __SEARCH_SCRIPTS__) p.startsWith("-") ? empty.add(p.slice(1)) : shipped.add(p);
        const load = root.importScripts.bind(root);
        root.importScripts = (...urls) => {
          const wanted = [];
          for (const u of urls) {
            let url; try { url = new URL(u, location.href); } catch (e) { wanted.push(u); continue; }
            const path = decodeURIComponent(url.pathname);
            if (url.origin === location.origin && empty.has(path)) continue;
            if (url.origin === location.origin && !shipped.has(path)) {
              throw new DOMException("Failed to execute 'importScripts' on 'WorkerGlobalScope': The script at '" + url.href + "' failed to load.", "NetworkError");
            }
            wanted.push(u);
          }
          if (!wanted.length) return;
          importing++;
          try { return load(...wanted); } finally { importing--; }
        };
      }
      // The tab an extension's framed page is in, asked once (see __searchToFrame).
      let ownTab = null;
      // The extension's own pages framed in websites' tabs, as its worker
      // has heard from them: tab → frame → when. The worker hands a tab's
      // message to those frames too (see alsoFramed), and finds them with
      // webNavigation; an extension that didn't ask for it — Affinity
      // Pathfinder — has them found this way instead. A framed page says it
      // is there as it starts, and that it is going as it goes.
      const framedPages = new Map();
      // Which frame holds which document, from whoever this page or worker
      // has heard: what names a frame by both is checked against it. A
      // document never moves to another frame.
      const documents = new Map();
      const noteDocument = (sender) => {
        if (!sender || typeof sender.documentId !== "string" || typeof sender.frameId !== "number") return;
        documents.delete(sender.documentId);
        documents.set(sender.documentId, sender.frameId);
        if (documents.size > 1000) documents.delete(documents.keys().next().value);
      };
      let ownFrame = null, sharedWrites = Promise.resolve();
      if (embedded && runtime && typeof Object.getPrototypeOf(runtime).sendMessage === "function") {
        const say = (here) => Promise.resolve(Object.getPrototypeOf(runtime).sendMessage.call(runtime, { __searchFramed: here }));
        ownFrame = say(true).then((r) => r && typeof r.tabId === "number" && typeof r.frameId === "number" ? r : null, () => null);
        try { root.addEventListener("pagehide", () => { say(false).catch(() => {}); }); } catch (e) {}
      }
      // Whether a framed page's tab is private, asked of the browser (WebKit
      // takes privacy from a window, which here holds both kinds: see
      // `privacy` below). Not known counts as private.
      const inPrivateTab = async (tab) => {
        if (!tab || typeof tab.id !== "number") return true;
        // Asked by place every time: "this extension sees no private tab"
        // would also be the answer for a private tab it isn't let into.
        try {
          const answers = await native("tabs.private", [[placeOf(tab, await frames())]]);
          return !Array.isArray(answers) || answers[0] !== false;
        } catch (e) { return true; }
      };
      // Who has something to say about a message, told between the
      // extension's worker and its own pages on a channel they share (one
      // origin): each says, as soon as its listeners have run, whether it
      // answers or lets the message pass, and the sender says so of what
      // it sends. A page with nothing to say can then stay silent only
      // as long as someone else may still answer (see the end of `dispatch`).
      // A page in a website's frame is on the website's side of the
      // channel and takes no part; it waits, as before.
      const channel = !inContent && !embedded && typeof BroadcastChannel === "function" ? new BroadcastChannel("search-messages") : null;
      const me = Math.random().toString(36).slice(2);
      const peers = new Set();
      const verdicts = new Map();
      const waiting = new Set();
      const present = new Set();
      // Pages that are there but didn't hear the last message sent to all —
      // WebKit doesn't bring every message to every page. Not waited for
      // until they say something about one they heard.
      const deaf = new Set();
      // WebKit's JSON transport may reorder object members; a structured
      // clone over BroadcastChannel keeps their insertion order. Both must
      // name the same message, including inside arrays and nested objects.
      const messageJSON = (message) => JSON.stringify(message, (_, value) =>
        value && typeof value === "object" && !Array.isArray(value)
          ? Object.fromEntries(Object.keys(value).sort().map((key) => [key, value[key]])) : value);
      const keyOf = (message) => { try { const k = messageJSON(message); return k && k.length < 4000 ? k : null; } catch (e) { return null; } };
      const tell = (message, verdict, heard) => {
        const key = channel && keyOf(message);
        if (key) channel.postMessage({ key, from: background ? "worker" : me, verdict, heard, at: Date.now() });
      };
      // WebKit hands none of the extension's pages a message its worker or another of its pages sent, and Bitwarden's
      // sync and passkey window wait on those. so each one also goes over the channel, and a page that didn't hear it
      // from WebKit takes it from there.
      // Each message's copies are paired by count, keyed on all of it, and
      // only with what the extension's own pages and worker sent: one WebKit
      // delivered cancels one relayed copy still to come, and one relayed
      // cancels a late one from WebKit. A content script's message, however
      // alike, is never taken for one, and an unpaired copy is forgotten
      // after a few seconds (Security).
      const relayKey = (message) => {
        try { const text = messageJSON(message); return text === undefined ? null : text; } catch (e) { return null; }
      };
      const ownPlace = (() => { try { return runtime.getURL(""); } catch (e) { return ""; } })();
      const fromOwnPages = (sender) => !!sender && sender.id === runtime.id && typeof sender.url === "string" && !!ownPlace
        && (sender.url + "/").startsWith(ownPlace.replace(/\/$/, "") + "/");
      const heardNatively = new Map(), heardRelayed = new Map();
      const count = (map, key, by) => {
        const now = Date.now();
        for (const [k, v] of map) if (now - v.at > 5000) map.delete(k);
        const n = ((map.get(key) || {}).n || 0) + by;
        if (n > 0) { if (map.size > 200) map.clear(); map.set(key, { n, at: now }); } else map.delete(key);
      };
      const pending = (map, key) => { const v = map.get(key); return !!v && Date.now() - v.at <= 5000 && v.n > 0; };
      // The messages the worker answers, heard lately, for the extension's
      // pages framed in websites, which can't hear its word on the channel
      // (see `answeredByWorker`). Not one too big to keep a copy of.
      const answering = new Map();
      const answers = (message) => {
        const key = relayKey(message);
        if (!key || key.length > 20000) return;
        const now = Date.now();
        for (const [k, at] of answering) { if (now - at > 60000) answering.delete(k); else break; }
        if (answering.size > 200) answering.delete(answering.keys().next().value);
        answering.delete(key);
        answering.set(key, now);
      };
      // Asked from a framed page: a moment first, for the worker to hear the
      // message too, then a few times more while it hasn't said it answers.
      const answeredByWorker = (message, then) => {
        const key = relayKey(message);
        if (!key || key.length > 20000 || !runtime) return;
        let tries = 0;
        const ask = () => Promise.resolve(Object.getPrototypeOf(runtime).sendMessage.call(runtime, { __searchAnswers: key }))
          .catch(() => null)
          .then((said) => {
            if (said === true) return then();
            if (++tries < 4) setTimeout(ask, 500 * tries);
          });
        setTimeout(ask, 100);
      };
      let deliverRelayed = null, relaying = false;
      const relayReplies = new Map();
      let relaySequence = 0;
      const relay = (message) => {
        if (!channel || inContent) return null;
        const id = me + ":" + (++relaySequence);
        const key = relayKey(message);
        let finish, timer = null, held = false, settled = false, expected = null;
        const emptyFrom = new Set();
        const answer = new Promise((resolve) => { finish = resolve; });
        // An empty reply is not an answer: another page may still be holding
        // the real one. Once every page this copy was sent to has replied
        // empty, there is nothing left to wait for. The countdown is only
        // for a page that never replies at all.
        const settle = (value) => {
          if (settled) return;
          settled = true;
          clearTimeout(timer);
          timer = null;
          relayReplies.delete(id);
          finish(value);
        };
        const countDown = () => { if (!settled && !timer) timer = setTimeout(() => settle(undefined), 10000); };
        const everyEmpty = () => expected && [...expected].every((peer) => emptyFrom.has(peer));
        relayReplies.set(id, {
          key,
          held: () => { held = true; clearTimeout(timer); timer = null; },
          reply: (value, from) => {
            if (value !== undefined) settle(value);
            else {
              if (from) emptyFrom.add(from);
              if (everyEmpty()) settle(undefined);
              else countDown();
            }
          },
          alone: () => { if (!held) settle(undefined); },
        });
        countDown();
        Promise.resolve().then(() => {
          expected = new Set(peers);
          if (expected.size === 0 || everyEmpty()) settle(undefined);
        });
        try {
          const value = JSON.parse(JSON.stringify(message));
          channel.postMessage({ relay: value, from: me, url: location.href, replyTo: id });
        } catch (e) { settle(undefined); }
        return { answer, cancel: () => settle(undefined), alone: () => { if (!held) settle(undefined); } };
      };
      const firstReply = (original, relayed) => {
        if (!relayed) return original;
        return new Promise((resolve, reject) => {
          let left = 2, failure, done = false;
          const win = (value) => { if (!done) { done = true; resolve(value); } };
          const none = () => { if (--left === 0) failure ? reject(failure) : win(undefined); };
          original.then((value) => {
            if (value !== undefined) win(value);
            // No other page joined, and the worker had nothing to say.
            // Main returns at once; the relay has nobody left to ask.
            else if (peers.size === 0) { relayed.alone(); win(undefined); }
            else none();
          }, (error) => { failure = error; none(); });
          relayed.answer.then((value) => value !== undefined ? win(value) : none());
        }).finally(relayed.cancel);
      };
      if (channel) {
        channel.onmessage = ({ data }) => {
          if (!data || data.from === me) return;
          if (data.replyTo && data.to === me) {
            const pending = relayReplies.get(data.replyTo);
            if (pending) data.held ? pending.held() : pending.reply(data.value, data.from);
            return;
          }
          if (data.relay !== undefined) {
            const key = relayKey(data.relay);
            if (!background && deliverRelayed) setTimeout(() => {
              if (key && pending(heardNatively, key)) { count(heardNatively, key, -1); return; }
              if (key) count(heardRelayed, key, 1);
              let replied = false;
              const respond = (value) => {
                replied = true;
                if (!data.replyTo) return;
                // runtime messaging carries JSON, even though this channel
                // can clone more. Preserve the native API's value types.
                try { value = value === undefined ? undefined : JSON.parse(JSON.stringify(value)); }
                catch (e) { value = undefined; }
                channel.postMessage({ replyTo: data.replyTo, to: data.from, from: me, value });
              };
              relaying = true;
              try {
                const kept = deliverRelayed(data.relay, { id: runtime.id, url: data.url, origin: location.origin }, respond);
                if (!replied && kept === true && data.replyTo) channel.postMessage({ replyTo: data.replyTo, to: data.from, from: me, held: true });
                else if (!replied && kept !== true) respond(undefined);
              } finally { relaying = false; }
            }, 50);
            return;
          }
          // The pages that listen, as they come and go.
          if (!background && data.hello) {
            const known = peers.has(data.from);
            peers.add(data.from);
            if (!known && listening) channel.postMessage({ hello: true, from: me, where: location.pathname });
            return;
          }
          if (data.bye) { peers.delete(data.from); waiting.forEach((check) => check()); return; }
          // A popup that closes is thrown away without a word; so a page
          // left waiting asks who is still there.
          if (data.roll) { if (listening && !background) channel.postMessage({ here: true, from: me, to: data.from }); return; }
          if (data.here) { if (data.to === me) present.forEach((hear) => hear(data.from)); return; }
          if (typeof data.key !== "string") return;
          const now = Date.now();
          for (const [k, v] of verdicts) { if (now - v.at > 30000) verdicts.delete(k); else break; }
          const entry = verdicts.get(data.key) || { at: now, worker: null, pages: new Map() };
          verdicts.delete(data.key);
          verdicts.set(data.key, entry);
          entry.at = now;
          if (data.from === "worker") entry.worker = data;
          else { peers.add(data.from); if (data.heard) deaf.delete(data.from); entry.pages.set(data.from, data); }
          waiting.forEach((check) => check());
        };
        if (!background) try { root.addEventListener("pagehide", () => leave()); } catch (e) {}
      }
      // Only a page that listens for messages is waited for: one that
      // doesn't never hears them, so never says anything about them.
      let listening = false;
      const join = () => { if (channel && !background && !listening) { listening = true; channel.postMessage({ hello: true, from: me, where: location.pathname }); } };
      const leave = () => { if (channel && !background && listening) { listening = false; channel.postMessage({ bye: true, from: me }); } };
      // Who sent a message from the extension's popup, as Chrome says it:
      // no tab. WebKit only carries a page's messages when it can name the
      // tab the page is in, so the popup is one (see PopupPage) — a tab at
      // no place in the window's row (its index comes as NaN), its own
      // page at the top. Passbolt's worker takes a port that comes with a
      // tab for one of its frames in a website, and turned its popup's
      // away: the popup stayed empty.
      const untabbed = (sender) => {
        const tab = sender && sender.tab;
        if (!tab || tab.index >= 0 || sender.frameId || tab.url !== sender.url
          || !runtime || !String(sender.url).startsWith(runtime.getURL(""))) return sender;
        const plain = { ...sender };
        delete plain.tab;
        return plain;
      };
      // An extension's blob: URLs cannot be fetched from its content world
      // in WebKit. Keep the Blob where it was made; only this extension's
      // authenticated runtime messages may read it. Nothing is published to
      // a website, another extension, or the native network stack.
      const blobURLs = new Map(), blobReads = new Map();
      const blobReaderPrefix = (root.crypto?.randomUUID?.() || me) + ":";
      let blobReaderSequence = 0;
      const releaseBlob = (key) => {
        const entry = blobReads.get(key);
        if (entry) clearTimeout(entry.timer);
        blobReads.delete(key);
      };
      const touchBlob = (key, entry) => {
        clearTimeout(entry.timer);
        entry.timer = setTimeout(() => releaseBlob(key), 120000);
      };
      const blobBase = "blob:" + runtime.getURL("");
      // Attached only after this page creates a blob, and not joined to the
      // message channel: a listener on every extension page is someone the
      // worker waits on for every message.
      let noteBlob = () => {};
      const blobChunkSize = 192 * 1024;
      const blobEncode = (bytes) => {
        let text = "";
        for (let i = 0; i < bytes.length; i += 8192) text += String.fromCharCode(...bytes.subarray(i, i + 8192));
        return btoa(text);
      };
      if (!inContent && typeof URL?.createObjectURL === "function") {
        const create = URL.createObjectURL, revoke = URL.revokeObjectURL;
        put(URL, "createObjectURL", function (value) {
          const url = create.apply(this, arguments);
          if (value instanceof Blob && url.startsWith(blobBase)) { blobURLs.set(url, value); noteBlob(); }
          return url;
        });
        put(URL, "revokeObjectURL", function (url) {
          blobURLs.delete(String(url));
          return revoke.apply(this, arguments);
        });
      }
      const readBlob = async (request) => {
        if (request.open) {
          const blob = blobURLs.get(request.open);
          if (!blob) return null;
          if (blobReads.size >= 64) return { error: "Too many open blob readers" };
          const key = blobReaderPrefix + (++blobReaderSequence);
          const entry = { blob, timer: null };
          blobReads.set(key, entry);
          touchBlob(key, entry);
          return { key, size: blob.size, type: blob.type };
        }
        const entry = blobReads.get(request.key);
        if (!entry) return typeof request.key === "string" && request.key.startsWith(blobReaderPrefix)
          ? request.close ? { closed: true } : { error: "Blob reader expired" } : null;
        if (request.close) { releaseBlob(request.key); return { closed: true }; }
        const offset = request.offset;
        if (!Number.isSafeInteger(offset) || offset < 0 || offset > entry.blob.size) return { error: "Invalid blob offset" };
        touchBlob(request.key, entry);
        const bytes = new Uint8Array(await entry.blob.slice(offset, offset + blobChunkSize).arrayBuffer());
        const end = offset + bytes.length === entry.blob.size;
        if (end) releaseBlob(request.key);
        return { chunk: blobEncode(bytes), end };
      };
      if (typeof root.fetch === "function" && typeof root.ReadableStream === "function") {
        const original = root.fetch;
        const send = Object.getPrototypeOf(runtime).sendMessage;
        const ask = (request, signal) => new Promise((resolve, reject) => {
          let timer, settled = false;
          const finish = (error, value) => {
            if (settled) return;
            settled = true;
            clearTimeout(timer);
            signal?.removeEventListener("abort", abort);
            error ? reject(error) : resolve(value);
          };
          const abort = () => finish(new DOMException("The operation was aborted.", "AbortError"));
          if (signal?.aborted) return abort();
          signal?.addEventListener("abort", abort, { once: true });
          timer = setTimeout(() => finish(new TypeError("Blob owner did not respond")), 10000);
          Promise.resolve(send.call(runtime, { __searchBlob: request })).then(
            (reply) => {
              if (settled && request.open && reply?.key) ask({ key: reply.key, close: true }).catch(() => {});
              if (reply && !reply.error) finish(null, reply);
              else finish(new TypeError(reply?.error || "Blob URL is unavailable"));
            },
            (error) => finish(error));
        });
        put(root, "fetch", function (input, init) {
          let url;
          try { url = typeof input === "string" ? input : input instanceof URL ? input.href : input.url; } catch (e) {}
          if (typeof url !== "string" || !url.startsWith(blobBase)) return original.apply(this, arguments);
          const objectURL = url.split("#", 1)[0];
          if (blobURLs.has(objectURL)) return original.apply(this, arguments);
          let request;
          try { request = new Request(input, init); } catch (e) { return Promise.reject(e); }
          if (request.method !== "GET" || request.mode !== "cors" || request.integrity || request.headers.has("Range")) return original.apply(this, arguments);
          return (async () => {
            const signal = request.signal;
            const opened = await ask({ open: objectURL }, signal);
            let done = false, offset = 0, controller;
            const close = () => {
              if (done) return;
              done = true;
              signal.removeEventListener("abort", abort);
              ask({ key: opened.key, close: true }).catch(() => {});
            };
            const abort = () => { close(); controller?.error(new DOMException("The operation was aborted.", "AbortError")); };
            const stream = new ReadableStream({
              start(value) { controller = value; },
              async pull(value) {
                if (done) return;
                try {
                  const reply = await ask({ key: opened.key, offset }, signal);
                  if (done) return;
                  const text = atob(reply.chunk), bytes = new Uint8Array(text.length);
                  for (let i = 0; i < text.length; ++i) bytes[i] = text.charCodeAt(i);
                  offset += bytes.length;
                  if (bytes.length) value.enqueue(bytes);
                  if (reply.end) { close(); value.close(); }
                } catch (error) { if (!done) { close(); value.error(error); } }
              },
              cancel() { close(); },
            }, { highWaterMark: 0 });
            signal.addEventListener("abort", abort, { once: true });
            if (signal.aborted) abort();
            const response = new Response(stream, { statusText: "OK", headers: { "Content-Type": opened.type, "Content-Length": String(opened.size) } });
            Object.defineProperty(response, "url", { value: objectURL });
            return response;
          })();
        });
      }
      const gather = (event, told) => {
        if (!event || typeof event.addListener !== "function") return;
        const add = event.addListener.bind(event);
        const remove = event.removeListener.bind(event);
        const internalMessages = event === runtime.onMessage;
        const relayHost = internalMessages && offscreenCapable && !hasWorker;
        const listeners = new Set();
        let attached = false;
        const dispatch = function (message, sender, respond, local = false) {
          if (internalMessages && !local) noteDocument(sender);
          // The worker notes each of the extension's pages framed in a
          // website's tab that it hears from (see framedPages), and the
          // page's word that it is there, or going.
          if (internalMessages && !local && background && fromOwnPages(sender) && sender.tab
            && typeof sender.tab.id === "number" && typeof sender.frameId === "number" && sender.frameId > 0) {
            const tab = sender.tab.id, frames = framedPages.get(tab) || new Map();
            if (message && message.__searchFramed === false) frames.delete(sender.frameId);
            else frames.set(sender.frameId, Date.now());
            if (frames.size) framedPages.set(tab, frames); else framedPages.delete(tab);
          }
          // A framed page's localStorage (see sharedKey): the copy its other
          // pages share, as it opens, and its batches of changes after,
          // which the worker writes one at a time, and only when they change
          // something. A page in a private tab takes no part: it keeps its
          // own, as before.
          if (internalMessages && !local && message && message.__searchFramedStorage && sender && sender.id === runtime.id) {
            if (!background) { setTimeout(() => respond(undefined), 10000); return true; }
            const { by, ops, read } = message.__searchFramedStorage;
            if (!fromOwnPages(sender) || (!read && !Array.isArray(ops))) { respond(false); return; }
            inPrivateTab(sender.tab).then((shy) => {
              if (shy) return read ? { private: true } : false;
              if (read) return readShared().then((kept) => ({ values: (kept && kept.values) || {} }));
              const write = sharedWrites.then(async () => {
                const kept = await readShared();
                const values = Object.assign(Object.create(null), (kept && kept.values) || {});
                let changed = false;
                for (const op of ops) {
                  if (op && op.clear) { for (const key of Object.keys(values)) { delete values[key]; changed = true; } }
                  else if (op && typeof op.key === "string") {
                    if (typeof op.value === "string") { if (values[op.key] !== op.value) { values[op.key] = op.value; changed = true; } }
                    else if (op.key in values) { delete values[op.key]; changed = true; }
                  }
                }
                if (changed) await sharedArea.set({ [sharedKey]: { by: String(by), values } });
                return true;
              });
              sharedWrites = write.catch(() => {});
              return write;
            }).then(respond, () => respond(false));
            return true;
          }
          if (internalMessages && !local && message && typeof message.__searchFramed === "boolean" && sender && sender.id === runtime.id) {
            if (!background) { setTimeout(() => respond(undefined), 10000); return true; }
            respond(sender.tab && typeof sender.frameId === "number" ? { tabId: sender.tab.id, frameId: sender.frameId } : null);
            return;
          }
          if (!local && !background && !relaying && fromOwnPages(sender)) {
            const k = relayKey(message);
            if (k && pending(heardRelayed, k)) { count(heardRelayed, k, -1); return; }
            if (k) count(heardNatively, k, 1);
          }
          let settled = false, keep = false;
          const sendResponse = (value) => { if (!settled) { settled = true; respond(value); } };
          // WebKit excludes the sender's whole page from runtime delivery,
          // so an offscreen iframe cannot reach its parent directly. Another
          // context of the same extension carries that delivery to the browser.
          if (!local && message && message.__searchOffscreenRelay === true && sender.id === runtime.id) {
            native("offscreen.sendMessage", [message.token, message.message, sender])
              .then(sendResponse, (error) => sendResponse({ relayError: String(error) }));
            return true;
          }
          if (message && message.__searchBlob) {
            if (!internalMessages || inContent || sender?.id !== runtime.id) return;
            readBlob(message.__searchBlob).then((reply) => { if (reply) sendResponse(reply); },
              () => sendResponse({ error: "Could not read blob" }));
            // Non-owners stay silent; an empty answer would beat the owner.
            return true;
          }
          // Only the worker answers; any other page stays out of it.
          if (message && message.__searchPing === true) {
            if (background) { sendResponse("pong"); return; }
            return true;
          }
          // One of the extension's pages framed in a website asking whether
          // the worker answers a message they both heard (see
          // `answeredByWorker`). Only the worker says.
          if (message && typeof message.__searchAnswers === "string") {
            if (!fromOwnPages(sender)) return;
            if (!background) return true;
            sendResponse(answering.has(message.__searchAnswers));
            return;
          }
          // Search's own envelopes come from this extension only: another
          // extension (onMessageExternal) could otherwise speak as one of its
          // user scripts, or as a frame of its own.
          const fromHere = !!(sender && sender.id === runtime.id);
          if (message && (message.__searchUserScript === true || message.__searchToFrame) && !fromHere) return;
          if (message && message.__searchUserScript === true) {
            const route = root.__searchUserScriptMessage;
            return route && route(message.message, sender, sendResponse) && !settled ? true : undefined;
          }
          // A tab's message, handed on by the worker (see alsoFramed): taken
          // by the frame it names, in the tab it names; every other page lets
          // it pass without answering, as it would a message not for it.
          if (message && message.__searchToFrame) {
            const to = message.__searchToFrame;
            const byAddress = embedded && (to.urls || []).includes(location.href);
            const byFrame = embedded && !byAddress && Array.isArray(to.frames) && !!ownFrame;
            if (!byAddress && !byFrame) {
              if (!background) setTimeout(() => sendResponse(undefined), 10000);
              return background ? undefined : true;
            }
            if (!ownTab) ownTab = Promise.resolve(runtime.sendMessage({ __searchCall: { space: "tabs", method: "getCurrent", args: [] } }))
              .then((reply) => reply && reply.value ? reply.value.id : null, () => null);
            const mine = byFrame
              ? ownFrame.then((own) => own && to.frames.includes(own.frameId) ? own.tabId : null)
              : ownTab;
            mine.then((id) => {
              if (id !== to.tabId) return setTimeout(() => sendResponse(undefined), 10000);
              let kept = false;
              for (const listener of [...listeners]) {
                let result;
                try { result = listener(to.message, sender, sendResponse); } catch (e) { setTimeout(() => { throw e; }); continue; }
                if (result === true) kept = true;
                else if (result && typeof result.then === "function") { kept = true; result.then(sendResponse, () => sendResponse(undefined)); }
              }
              if (!kept) sendResponse(undefined);
            });
            return true;
          }
          // A call one of the extension's pages in a website's frame can't
          // make itself (see `embedded`), made here for it — and only for
          // one of its pages: a content script gets no more than Chrome
          // gives it.
          if (message && message.__searchCall) {
            if (!background) return true;
            const { space, method, args } = message.__searchCall;
            const own = (() => { try { return new URL(sender.url).origin === location.origin; } catch (e) { return false; } })();
            if (!own) { sendResponse({ error: "chrome." + space + " isn't available to content scripts" }); return; }
            if (space === "tabs" && method === "getCurrent") { sendResponse({ value: sender.tab }); return; }
            let ns; try { ns = chrome[space]; } catch (e) {}
            if (!ns || typeof ns[method] !== "function") { sendResponse({ error: "chrome." + space + "." + method + " isn't available" }); return; }
            Promise.resolve().then(async () => {
              if (space === "scripting" && method === "executeScript" && typeof args?.[0]?.__searchFunction === "string") {
                const { __searchFunction, args: functionArgs, ...details } = args[0];
                if (details.files) throw new Error("Cannot specify both 'func' and 'files'");
                const file = await native("scripting.file", [__searchFunction, functionArgs || []]);
                return ns[method]({ ...details, files: [file] });
              }
              return ns[method](...(args || []));
            })
              .then((value) => sendResponse({ value }), (e) => sendResponse({ error: String(e && e.message || e) }));
            return true;
          }
          // A page that only serves its own blobs must not answer, or hold,
          // any other message. That would put it in the set the worker waits on.
          if (servingBlobs && listeners.size === 0 && !background && !relayHost) return;
          sender = untabbed(sender);
          for (const listener of [...listeners]) {
            let result;
            try { result = listener(message, sender, sendResponse); } catch (e) { setTimeout(() => { throw e; }); continue; }
            if (result === true) keep = true;
            else if (result && typeof result.then === "function") { keep = true; result.then(sendResponse, () => sendResponse(undefined)); }
          }
          if (!local && !inContent) tell(message, keep || settled ? "answers" : "passes", true);
          if (!local && background && keep && !settled) answers(message);
          if (keep || settled) return keep && !settled ? true : undefined;
          // A direct offscreen delivery has no other local receiver to wait for.
          if (local) return undefined;
          // Nothing here answers it. In Chrome that leaves the question to
          // the extension's other pages and its worker; WebKit takes the
          // first reply from any of them, and an empty one from a page that
          // only listens for something else — an offscreen document, an
          // options page — would arrive before the worker's real answer. So
          // a page that has nothing to say steps aside, and says nothing
          // only once everyone else has had ample time — or as soon as the
          // worker and every other open page have said they let it pass too,
          // or the worker sent it itself. Bitwarden's offscreen document
          // keeps its storage and answers a save with nothing: ten seconds
          // on each one got in the way of signing in.
          if (!background && !inContent) {
            const received = Date.now();
            const key = channel && keyOf(message);
            let check = () => {}, roll = null;
            const done = () => { waiting.delete(check); clearTimeout(late); clearTimeout(roll); };
            const late = setTimeout(() => { done(); sendResponse(undefined); }, 10000);
            // A page framed in a website hears nothing on the channel, and
            // its nothing after ten seconds took the place of an answer the
            // worker gives later: 1Password's worker answers a site's passkey
            // request once you pick one in its prompt, and its menu or
            // prompt, framed in another tab, answered first — the passkey
            // never reached the site, which stayed on its sign-in page (idea
            // 702). So it asks the worker itself, and keeps quiet for good
            // if the worker answers.
            if (!key && embedded && hasWorker) answeredByWorker(message, () => { if (!settled) done(); });
            if (key) {
              // Only what was said about this message, not an identical one
              // a while ago.
              const fresh = (said) => said && said.at >= received - 2000;
              check = () => {
                const entry = verdicts.get(key);
                if (settled || !entry) return;
                const worker = entry.worker;
                if (fresh(worker) && worker.verdict === "answers") { done(); return; }
                const said = [...peers].filter((id) => !deaf.has(id) || entry.pages.has(id)).map((id) => entry.pages.get(id));
                if (said.some((p) => fresh(p) && p.verdict === "answers")) { done(); return; }
                if (!fresh(worker) || said.some((p) => !fresh(p))) return;
                done();
                sendResponse(undefined);
              };
              waiting.add(check);
              check();
              // Still waiting on someone after a moment: those who don't say
              // they are here within a second are gone, and those who do but
              // still have said nothing about this message didn't hear it.
              roll = setTimeout(() => {
                if (settled) return;
                const heard = new Set();
                const hear = (id) => heard.add(id);
                present.add(hear);
                channel.postMessage({ roll: true, from: me });
                setTimeout(() => {
                  present.delete(hear);
                  for (const id of [...peers]) if (!heard.has(id)) peers.delete(id);
                  const entry = verdicts.get(key);
                  for (const id of peers) { const p = entry && entry.pages.get(id); if (!p || p.at < received - 2000) deaf.add(id); }
                  check();
                }, 1000);
              }, 200);
            }
            return true;
          }
          return undefined;
        };
        if (internalMessages) {
          put(root, "__searchOffscreenDispatch", (message, sender) => new Promise((resolve) => {
            const timer = setTimeout(() => resolve({ handled: false }), 30000);
            const done = (result) => { clearTimeout(timer); resolve(result); };
            const waiting = dispatch(message, sender, (value) => done({ handled: true, value }), true);
            if (waiting !== true) done({ handled: false });
          }));
        }
        put(event, "addListener", (listener) => {
          listeners.add(listener);
          if (told) { join(); deliverRelayed = (m, s, respond) => dispatch(m, s, respond || (() => {})); }
          if (!attached) { attached = true; add(dispatch); }
        });
        put(event, "removeListener", (listener) => {
          listeners.delete(listener);
          if (told && listeners.size === 0 && !relayHost) leave();
          if (attached && listeners.size === 0 && !(internalMessages && (background || relayHost || servingBlobs))) {
            attached = false; remove(dispatch);
          }
        });
        put(event, "hasListener", (listener) => listeners.has(listener));
        put(event, "hasListeners", () => listeners.size > 0);
        // A worker may only add listeners while it starts; one that adds its
        // first later would be refused. So in a worker the one listener is
        // WebKit's from the start.
        let servingBlobs = false;
        if (internalMessages) noteBlob = () => {
          if (inContent || background || relayHost) return;
          servingBlobs = true;
          if (attached) return;
          attached = true;
          add(dispatch);
        };
        if (background || relayHost) { attached = true; add(dispatch); if (told) join(); }
      };
      if (runtime) {
        const names = new Set();
        for (let o = runtime; o && o !== Object.prototype; o = Object.getPrototypeOf(o)) Object.getOwnPropertyNames(o).forEach((k) => names.add(k));
        for (const name of names) {
          if (name === "constructor" || /^on[A-Z]/.test(name)) continue;
          let f; try { f = runtime[name]; } catch (e) { continue; }
          if (typeof f === "function") put(runtime, name, f.bind(runtime));
        }
        // All but one: WebKit hands out runtime.getPlatformInfo afresh at each
        // read, past anything put in its place, and a copy called with any
        // other `this` never calls back. Vimium C's worker asks for it as
        // getPlatformInfo.apply(0, [callback]) and waits for the answer before
        // it takes a single connection: its options page stayed blank and its
        // keys did nothing. A copy applied to no object (0, null, undefined)
        // is applied to runtime. Only through apply, which is how such code
        // calls it. Never in a content script: there it made every apply on
        // the page's side of the extension several times slower, for a call
        // only the extension's own pages and worker make.
        if (!inContent) {
          const apply = Function.prototype.apply;
          try {
            Object.defineProperty(Function.prototype, "apply", {
              value: ({ apply(that, args) {
                if ((that === null || (typeof that !== "object" && typeof that !== "function"))
                    && typeof this === "function" && this.name === "getPlatformInfo") that = runtime;
                return Reflect.apply(apply, this, [that, args]);
              } }).apply, configurable: true, writable: true, enumerable: false,
            });
          } catch (e) {}
        }
      }
      // Where framed pages share their localStorage (see below, at
      // `embedded && sharedArea`): the extension's session storage, which
      // WebKit keeps to its own pages and worker, away from its content
      // scripts in a website's process (unless the extension itself opens
      // it to them with setAccessLevel, which WebKit won't let the shim
      // cover); gone when Search quits, until a page writes again. Hidden
      // from the extension too, so this comes before content scripts return.
      const sharedKey = "__searchFramedLocalStorage";
      const sharedArea = chrome.storage && chrome.storage.session;
      // The copy itself, for the worker only (see `__searchFramedStorage`).
      let readShared = async () => undefined;
      if (sharedArea && typeof sharedArea.get === "function") {
        const get = sharedArea.get.bind(sharedArea);
        readShared = () => Promise.resolve(get(sharedKey)).then((all) => all ? all[sharedKey] : undefined);
        const answer = (p, callback) => {
          if (typeof callback !== "function") return p;
          p.then(callback, (error) => withLastError(error, callback));
        };
        put(sharedArea, "get", (keys, callback) => {
          if (typeof keys === "function") { callback = keys; keys = null; }
          return answer(Promise.resolve(get(keys === undefined ? null : keys)).then((all) => {
            if (all && typeof all === "object" && sharedKey in all) { all = { ...all }; delete all[sharedKey]; }
            return all;
          }), callback);
        });
        if (typeof sharedArea.getKeys === "function") {
          const getKeys = sharedArea.getKeys.bind(sharedArea);
          put(sharedArea, "getKeys", (callback) => answer(Promise.resolve(getKeys())
            .then((keys) => Array.isArray(keys) ? keys.filter((key) => key !== sharedKey) : keys), callback));
        }
        if (typeof sharedArea.getBytesInUse === "function") {
          const bytes = sharedArea.getBytesInUse.bind(sharedArea);
          put(sharedArea, "getBytesInUse", (keys, callback) => {
            if (typeof keys === "function") { callback = keys; keys = null; }
            if (keys === null || keys === undefined) {
              return answer(Promise.all([bytes(null), bytes(sharedKey)]).then(([all, hidden]) => Math.max(0, (all || 0) - (hidden || 0))), callback);
            }
            const asked = (Array.isArray(keys) ? keys : [keys]).filter((key) => key !== sharedKey);
            return answer(asked.length ? Promise.resolve(bytes(asked)) : Promise.resolve(0), callback);
          });
        }
        const hide = (ev, withArea) => {
          if (!ev || typeof ev.addListener !== "function") return;
          const add = ev.addListener.bind(ev), remove = ev.removeListener.bind(ev), has = ev.hasListener.bind(ev);
          const wrapped = new WeakMap();
          put(ev, "addListener", (listener) => {
            if (typeof listener !== "function") return add(listener);
            let w = wrapped.get(listener);
            if (!w) {
              w = (changes, area) => {
                if (changes && sharedKey in changes && (!withArea || area === "session")) {
                  changes = { ...changes }; delete changes[sharedKey];
                  if (!Object.keys(changes).length) return;
                }
                return listener(changes, area);
              };
              wrapped.set(listener, w);
            }
            return add(w);
          });
          put(ev, "removeListener", (listener) => remove(wrapped.get(listener) || listener));
          put(ev, "hasListener", (listener) => has(wrapped.get(listener) || listener));
        };
        hide(chrome.storage.onChanged, true);
        hide(sharedArea.onChanged, false);
      }
      // Installed before the content-script return. Each passive subscription
      // is bound natively to the background that this port connected to. A
      // fresh connection that wakes a replacement must not lose its own port.
      let checkWorker = () => {}, heard = 0;
      let workerGeneration = Number("__SEARCH_WORKER_GENERATION__") || 0, workerSequence = 0;
      const workerObserver = Math.random().toString(36).slice(2);
      const workerPorts = new Set(), workerDisconnect = new WeakMap(), workerRelease = new WeakMap();
      const cancelWorkerWatch = (watch) => {
        if (!watch || !watch.waiting) return;
        watch.waiting = false;
        try {
          if (inContent) root.webkit?.messageHandlers?.searchWorkerRecovery?.postMessage({ token: watch.token, cancel: true }).catch(() => {});
          else native("background.unobserve", [watch.token]).catch(() => {});
        } catch (e) {}
      };
      const collectedWorkerPort = typeof FinalizationRegistry === "function" ? new FinalizationRegistry((watch) => {
        workerPorts.delete(watch);
        cancelWorkerWatch(watch);
      }) : null;
      const watchWorker = () => {
        if (!hasWorker) return null;
        const token = workerObserver + ":" + (++workerSequence), expected = workerGeneration;
        let answer;
        try {
          if (inContent) {
            const bridge = root.webkit?.messageHandlers?.searchWorkerRecovery;
            if (!bridge) return null; // Unknown WebKit world layout: keep native behavior.
            answer = bridge.postMessage({ generation: expected, token });
          } else answer = native("background.observe", [expected, token]);
        } catch (e) { return null; }
        const watch = { token, generation: expected, waiting: true, ref: null };
        Promise.resolve(answer).then((generation) => {
          if (!watch.waiting) return;
          watch.waiting = false;
          // nil means cancellation. The same context generation is valid:
          // WebKit can replace only the background, as during an idle wake.
          if (!Number.isSafeInteger(generation) || generation < watch.generation) return;
          workerGeneration = Math.max(workerGeneration, generation);
          const port = watch.ref && watch.ref.deref();
          if (port) workerDisconnect.get(port)?.(true);
        }, () => { watch.waiting = false; });
        return watch;
      };
      if (typeof document !== "undefined" && root.addEventListener) {
        root.addEventListener("pagehide", (event) => {
          if (!event.persisted) for (const watch of workerPorts) cancelWorkerWatch(watch);
        });
      }
      // A content script's port to its own extension goes keyed. WebKit
      // numbers a port in the web process that opens it, so pages in two
      // processes can open ports under the same number, and then each
      // message goes to every worker port under it and every answer back
      // to every page: MetaMask's worker took one page's request once per
      // page open, answered each, and the
      // page got -32002 "already pending" for its own connect. And a page
      // that goes away leaves its worker port open while another holds
      // the number. So each end keeps to messages under its own key, and
      // the content script says goodbye in words when it goes.
      //
      // So do the extension's own pages, on top of the numbers their
      // messages carry (see `number`): WebKit never tells the worker that a
      // popup, or any page of the extension's, has gone or has disconnected.
      // Proton Pass's worker asks its server every 30 seconds while a popup's
      // port is open and every 30 minutes otherwise, and saves its whole
      // cache each time: one press of its button, and it wrote 25 GB a day
      // (#2858).
      const keyMark = "\u2060search-port:";
      // WebKit's port keeps its own name, onMessage and onDisconnect over
      // anything set on it, so the extension is handed a stand-in, and the
      // events themselves are what change (as in `number`). A keyed port is
      // never disconnected in WebKit's own terms: that closes every port
      // under its number, other pages' too. Its goodbye goes in words, and
      // WebKit lets the port go with its page or its worker.
      //
      // `opener`: the end that called connect. Only its page going ends the
      // port: another end may be one of several that took it.
      const keyed = (port, key, name, opener = false) => {
        const set = (target, k, value) => { try { Object.defineProperty(target, k, { value, configurable: true, writable: true }); } catch (e) {} };
        const heard = port && port.onMessage, ended = port && port.onDisconnect;
        const post = port && port.postMessage, disconnect = port && port.disconnect;
        if (!heard || typeof heard.addListener !== "function" || !ended || typeof ended.addListener !== "function"
            || typeof post !== "function" || typeof disconnect !== "function") return port;
        const listen = heard.addListener, end = ended.addListener;
        const messages = new Set(), gone = new Set();
        let open = true, shown = port;
        // Its worker watch (see `track`) goes with it: WebKit's own
        // disconnect, which would have let it go, is never called.
        const release = () => { try { workerRelease.get(port)?.(); } catch (e) {} };
        const unwatch = () => {
          if (!opener || !root.removeEventListener) return;
          root.removeEventListener("pagehide", going);
          root.removeEventListener("unload", bye);
        };
        const close = () => {
          if (!open) return;
          open = false;
          release();
          unwatch();
          for (const f of [...gone]) { try { f(shown); } catch (e) { setTimeout(() => { throw e; }); } }
        };
        const bye = () => {
          if (!open) return;
          open = false;
          release();
          unwatch();
          try { post.call(port, { __searchKey: key, __searchBye: true }); } catch (x) {}
        };
        // A page kept for Back keeps its port. One of the extension's own may
        // still say something on it as it goes, a popup saving what was typed
        // in it: its goodbye waits for unload, the last event a page gets,
        // and is added only now, behind the page's own listeners.
        const going = (e) => {
          if (!open || (e && e.persisted)) return;
          if (inContent) bye(); else root.addEventListener("unload", bye);
        };
        listen.call(heard, (message) => {
          if (!open || !message || typeof message !== "object" || message.__searchKey !== key) return;
          if (message.__searchBye === true) { close(); return; }
          for (const f of [...messages]) { try { f(message.message, shown); } catch (e) { setTimeout(() => { throw e; }); } }
        });
        end.call(ended, () => close());
        for (const [ev, list] of [[heard, messages], [ended, gone]]) {
          set(ev, "addListener", (f) => { if (typeof f === "function") list.add(f); });
          set(ev, "removeListener", (f) => { list.delete(f); });
          set(ev, "hasListener", (f) => list.has(f));
          set(ev, "hasListeners", () => list.size > 0);
        }
        const send = (message) => {
          if (!open) throw new Error("Attempting to use a disconnected port object");
          return post.call(port, { __searchKey: key, message });
        };
        const leave = () => bye();
        shown = new Proxy(port, { get: (target, k) => {
          if (k === "name") return name;
          if (k === "onMessage") return heard;
          if (k === "onDisconnect") return ended;
          if (k === "postMessage") return send;
          if (k === "disconnect") return leave;
          const value = target[k];
          return typeof value === "function" ? value.bind(target) : value;
        } });
        if (opener && root.addEventListener) root.addEventListener("pagehide", going);
        return shown;
      };
      // What connect was given, with a fresh key after the port's name; the
      // other end takes it off.
      // connect(undefined or null, {name}) is Chrome's own extension too:
      // webext-redux's Store opens its port with a null id. The info is
      // still the second argument then, and never goes in the id's
      // place: WebKit throws on that, and Keeper's script stopped
      // there, on every page.
      const withKey = (args) => {
        const at = args[0] && typeof args[0] === "object" ? 0 : args.length > 1 || typeof args[0] === "string" ? 1 : 0;
        const info = args[at] && typeof args[at] === "object" ? args[at] : {};
        const name = typeof info.name === "string" ? info.name : "";
        // From crypto: no page, and no other frame, can learn or guess it.
        const key = Array.from(crypto.getRandomValues(new Uint8Array(16)), (b) => b.toString(16).padStart(2, "0")).join("");
        const given = args.slice();
        given[at] = { ...info, name: name + keyMark + key };
        return { given, key, name };
      };
      if (typeof document !== "undefined" && runtime && typeof runtime.connect === "function") {
        const track = (port, watch) => {
          if (workerDisconnect.has(port)) return port;
          watch = watch === undefined ? watchWorker() : watch;
          if (watch) {
            watch.ref = new WeakRef(port);
            workerPorts.add(watch);
            collectedWorkerPort?.register(port, watch, watch);
          }
          try { port.onMessage.addListener(() => { heard = Date.now(); }); } catch (e) {}
          const disconnected = event(), post = port.postMessage, disconnect = port.disconnect;
          let closed = false;
          const release = () => {
            if (!watch) return;
            workerPorts.delete(watch);
            collectedWorkerPort?.unregister(watch);
            cancelWorkerWatch(watch);
          };
          const finish = (synthetic = false) => {
            if (closed) return;
            closed = true;
            release();
            if (synthetic) try { disconnect.call(port); } catch (e) {}
            for (const f of [...disconnected.listeners]) {
              try { f(port); } catch (e) { setTimeout(() => { throw e; }); }
            }
          };
          port.onDisconnect.addListener(() => finish());
          const set = (key, value) => Object.defineProperty(port, key, { value, configurable: true, writable: true });
          set("onDisconnect", disconnected);
          set("postMessage", (message) => {
            if (closed) throw new Error("Attempting to use a disconnected port object");
            checkWorker();
            return post.call(port, message);
          });
          set("disconnect", () => {
            if (closed) return;
            closed = true;
            release();
            disconnect.call(port);
          });
          workerDisconnect.set(port, finish);
          workerRelease.set(port, release);
          return port;
        };
        const connect = runtime.connect.bind(runtime);
        // An extension that opens its port again the moment it closes, as
        // React Developer Tools does, goes round as fast as the Mac can
        // while its worker can't start: thousands of connections a second,
        // each worked through and noted by the browser itself (#2825). So
        // once the other end has closed a few at once and without a word,
        // each asked for right after the last, or hundreds in ten seconds,
        // the next is opened a little later, each wait twice the one
        // before, up to `longest`. The extension has its port at once: what
        // it posts goes when the port opens. One that hears anything, or
        // holds a second, ends the waiting; ports the extension closes
        // itself never count.
        const hurry = { quick: 0, last: 0, until: 0, wait: 0, since: 0, closed: 0, waiting: 0 };
        const spared = 5, most = 300, longest = 15000;
        const closedByOther = (opened, said) => {
          const now = Date.now();
          const quick = !said && now - opened < 1000;
          if (now - hurry.since > 10000 || now < hurry.since) { hurry.since = now; hurry.closed = 0; }
          hurry.closed++;
          if (!quick) hurry.quick = 0;
          else hurry.quick = opened - Math.max(hurry.last, hurry.until) < 1000 ? hurry.quick + 1 : 1;
          hurry.last = now;
          if (hurry.quick < spared && hurry.closed < most) { hurry.wait = 0; return; }
          // One that was answered is slowed, never held up for long: a port
          // for each request, closed by the worker once it has replied, is
          // how some do their work.
          hurry.wait = said ? 250 : Math.min(longest, hurry.wait ? hurry.wait * 2 : 250);
          hurry.until = now + hurry.wait;
        };
        // `key`: a port of the extension's own pages, keyed only further
        // out, which hears the other end's goodbye here as a message.
        const watched = (port, key = null) => {
          const opened = Date.now();
          let said = false, over = false;
          const ended = () => { if (!over) { over = true; closedByOther(opened, said); } };
          try {
            const hear = (message) => {
              if (key !== null) {
                const m = message && message.__searchPort ? message.message : message;
                if (!m || m.__searchKey !== key) return;
                if (m.__searchBye === true) ended(); else said = true;
              } else said = true;
              if (said || over) port.onMessage.removeListener(hear);
            };
            port.onMessage.addListener(hear);
            port.onDisconnect.addListener(ended);
          } catch (e) {}
          return port;
        };
        const tell = (listeners, ...given) => {
          for (const f of [...listeners]) { try { f(...given); } catch (e) { setTimeout(() => { throw e; }); } }
        };
        const later = (args, wait) => {
          const info = args.find((a) => a && typeof a === "object");
          const onMessage = event(), onDisconnect = event(), posts = [];
          // One that asks without end, whatever it is told, gets ports
          // that never open past this many.
          const refused = hurry.waiting >= 50;
          let open = true, inner = null, lost = false, left = false;
          if (!refused) hurry.waiting++;
          const port = {
            name: info && typeof info.name === "string" ? info.name : "", sender: undefined, onMessage, onDisconnect,
            postMessage: (message) => {
              if (!open) throw new Error("Attempting to use a disconnected port object");
              if (inner) inner.postMessage(message);
              else if (refused || lost) return;
              else if (posts.length < 1000) {
                // As it is now: what the extension changes in it after
                // posting isn't part of it, and what can't be sent throws.
                const text = JSON.stringify(message);
                posts.push(text === undefined ? message : JSON.parse(text));
              } else {
                // Never a port with a hole in what it carried: it closes,
                // and the extension knows none of it arrived.
                lost = true;
                posts.length = 0;
              }
            },
            disconnect: () => {
              if (!open) return;
              open = false;
              if (inner) inner.disconnect();
            },
          };
          const end = () => { if (open) { open = false; tell(onDisconnect.listeners, port); } };
          setTimeout(() => {
            if (!refused) hurry.waiting--;
            if (refused || lost) { end(); return; }
            // Given up while it waited: what was posted before still goes,
            // as in Chrome; with nothing to say it never opens.
            if (!open && !posts.length) return;
            try {
              inner = opening(args);
              inner.onMessage.addListener((message) => { if (open) tell(onMessage.listeners, message, port); });
              inner.onDisconnect.addListener(end);
              for (const message of posts.splice(0)) inner.postMessage(message);
              if (!open) inner.disconnect();
              else if (left) workerRelease.get(inner)?.();
            } catch (e) { end(); }
          }, wait);
          // Let go by a goodbye in words (see `keyed`), as its own pages'
          // are: with nothing said before, it never opens at all.
          workerRelease.set(port, () => {
            if (inner) workerRelease.get(inner)?.();
            else if (posts.length) left = true;
            else open = false;
          });
          return port;
        };
        put(runtime, "connect", (...args) => {
          if (typeof args[0] === "string" && args[0] && args[0] !== runtime.id) return connect(...args);
          const wait = Math.min(longest, hurry.until - Date.now());
          return wait > 0 ? later(args, wait) : opening(args);
        });
        const opening = (args) => {
          checkWorker();
          // WebKit selects the connection's background before the following
          // observation reads its identity. An absent/loading background is
          // bound to the next creation, never to a retired worker.
          // One of the extension's own pages: keyed further down, once
          // its messages are numbered (see `number`).
          if (!inContent) {
            const info = args.find((a) => a && typeof a === "object"), name = String(info && info.name || "");
            const mark = name.lastIndexOf(keyMark);
            return watched(track(connect(...args)), mark < 0 ? null : name.slice(mark + keyMark.length));
          }
          const { given, key, name } = withKey(args);
          return watched(keyed(track(connect(...given)), key, name, true));
        };
        const incoming = runtime.onConnect;
        if (incoming && typeof incoming.addListener === "function") {
          const add = incoming.addListener.bind(incoming), remove = incoming.removeListener.bind(incoming);
          const has = incoming.hasListener.bind(incoming), wrapped = new WeakMap();
          put(incoming, "addListener", (listener) => {
            if (typeof listener !== "function") return add(listener);
            let wrapper = wrapped.get(listener);
            if (!wrapper) { wrapper = (port) => listener(track(port)); wrapped.set(listener, wrapper); }
            return add(wrapper);
          });
          put(incoming, "removeListener", (listener) => remove(wrapped.get(listener) || listener));
          put(incoming, "hasListener", (listener) => has(wrapped.get(listener) || listener));
        }
      }

      if (inContent) {
        // A content script reads an extension page's frame as
        // webkit-masked-url://hidden/, src and attribute alike, even a frame
        // of its own extension that it put there itself. Chrome gives the
        // address back, and code that posts to the frame with that address as
        // the target origin throws instead (Affinity Pathfinder hands its
        // panel the finished sign-in so). So an address of this extension
        // that its scripts set is what src gives them back, and only that.
        if (root.HTMLIFrameElement && runtime && typeof runtime.getURL === "function") {
          const ownBase = runtime.getURL("");
          const given = new WeakMap();
          // One of the extension's pages in a frame that itself stands in
          // an empty frame, as Similarweb's panel does: a frame with no
          // address, out of reach of the site's styles, and the panel's
          // page in a frame inside it. WebKit checks
          // web_accessible_resources against the address of the frame just
          // above (WebExtensionURLSchemeHandler), there about:blank, which
          // no pattern matches: the page is refused without a word, the
          // frame stays blank, and Similarweb, waiting for it to load,
          // never slid its panel in — its button did nothing. Chrome
          // checks against the site the empty frame has its origin from.
          //
          // A document opened by a script of another takes that one's
          // address (document.open), in WebKit's own record of the frame
          // too. So the empty frame is opened and closed from here, its
          // content lifted out before and put back after: the same nodes,
          // with all that was set on them. Put back, the frame inside
          // loads again and is let through, checked against the site as
          // Chrome checks it. Closing fires `load` on the empty frame once
          // more, a moment later; the extension, which built its panel
          // when it first loaded, would build a second: that one event
          // stops here. Not from a script that is in an empty frame
          // itself: its own address is no better.
          const empty = (d) => !!d && /^about:(blank|srcdoc)/.test(d.URL);
          const house = (frame) => {
            if (!frame.isConnected) return false;
            const d = frame.ownerDocument;
            const above = d !== document && empty(d) && !empty(document) && d.defaultView && d.defaultView.frameElement;
            if (!above) return true;
            const content = d.documentElement;
            const hush = (event) => { event.stopImmediatePropagation(); heard(); };
            const heard = () => above.removeEventListener("load", hush, true);
            above.addEventListener("load", hush, true);
            setTimeout(heard, 2000);
            try {
              if (content) d.removeChild(content);
              d.open();
              d.close();
            } catch (e) { heard(); }
            try {
              if (content && !content.parentNode) {
                if (d.documentElement) d.replaceChild(content, d.documentElement); else d.appendChild(content);
              }
            } catch (e) {}
            return true;
          };
          // Given its address before it is put in a document, more often
          // than after: looked at once the script that did both is done,
          // and a few times more for one put in later.
          const settle = (frame, waits) => {
            if (house(frame) || !waits.length) return;
            setTimeout(() => settle(frame, waits.slice(1)), waits[0]);
          };
          const remember = (frame, value) => {
            const address = String(value);
            if (address.startsWith(ownBase)) given.set(frame, address); else given.delete(frame);
            if (given.has(frame)) Promise.resolve().then(() => settle(frame, [0, 50, 250, 1000]));
          };
          const proto = HTMLIFrameElement.prototype;
          const d = Object.getOwnPropertyDescriptor(proto, "src");
          if (d && d.get && d.set && d.configurable) {
            Object.defineProperty(proto, "src", Object.assign({}, d, {
              get() {
                const shown = d.get.call(this);
                return given.has(this) && shown.startsWith("webkit-masked-url:") ? given.get(this) : shown;
              },
              set(value) { remember(this, value); d.set.call(this, value); },
            }));
            const setAttribute = Element.prototype.setAttribute;
            Element.prototype.setAttribute = function (name, value) {
              if (this instanceof HTMLIFrameElement && String(name).toLowerCase() === "src") remember(this, value);
              return setAttribute.apply(this, arguments);
            };
          }
        }
        // This extension's page, framed in this one, wants the keys and WebKit
        // won't give them to it (see `wanted` below): Vimium's find bar (/)
        // only focuses its box from inside. Here, where the frame was put,
        // the frame can be given them. Only for this extension's own frames
        // (the origin is WebKit's word, and a message the website made up
        // isn't trusted), and never out of a box: what is typed into a
        // password goes on into it when a password manager's list opens
        // under it. A closed shadow tree or another frame may have such a
        // box, so not out of those either, and a page that is itself in a
        // frame, which can't see the boxes around it, needs the keys itself.
        if (typeof window !== "undefined" && runtime && typeof runtime.getURL === "function") {
          const frameOf = (source, within) => {
            for (const element of within.querySelectorAll("iframe")) if (element.contentWindow === source) return element;
            for (const element of within.querySelectorAll("*")) {
              const found = element.shadowRoot && frameOf(source, element.shadowRoot);
              if (found) return found;
            }
            return null;
          };
          const typing = (frame) => {
            let at = document.activeElement;
            while (at && at.shadowRoot && at.shadowRoot.activeElement) at = at.shadowRoot.activeElement;
            if (!at || at === frame || at === document.body || at === document.documentElement) return false;
            // The last: focused, yet nothing that takes the focus itself, so
            // it stands for something in a closed shadow tree of its own.
            return at.isContentEditable || at.tagName.includes("-") || /^(INPUT|TEXTAREA|SELECT|IFRAME|FRAME|OBJECT|EMBED)$/i.test(at.tagName)
              || (at.tabIndex < 0 && !at.hasAttribute("tabindex"));
          };
          window.addEventListener("message", (event) => {
            if (!event.isTrusted || !event.data || event.data.__searchTakesKeys !== true || event.origin + "/" !== runtime.getURL("")) return;
            event.stopImmediatePropagation();
            const frame = frameOf(event.source, document);
            if (frame && (window === top || document.hasFocus()) && !typing(frame)) frame.focus();
          }, true);
        }
        // A frame inside this extension's own page — its offscreen
        // document reading a site, say — is part of that page's tab, and
        // WebKit brings none of its messages to the page around it. So a
        // copy goes by way of another of the extension's contexts, which
        // hands it to the page (see offscreen.sendMessage). Only there: in a
        // frame of a website, the page above is the website's, and a second
        // send would only cost every message a round trip (#192).
        const insideOwnPage = (() => {
          try {
            const above = location.ancestorOrigins;
            return window !== window.top && !!above && above.length > 0 && above[above.length - 1] + "/" === runtime.getURL("");
          } catch (e) { return false; }
        })();
        if (offscreenCapable && insideOwnPage && runtime && typeof runtime.sendMessage === "function") {
          const send = runtime.sendMessage.bind(runtime);
          let sequence = 0;
          const prefix = Array.from(crypto.getRandomValues(new Uint32Array(4)), (n) => n.toString(16)).join("-");
          put(runtime, "sendMessage", (...args) => {
            const callback = typeof args[args.length - 1] === "function" ? args.pop() : null;
            const options = args[1];
            const isOptions = options == null || (typeof options === "object" && !Array.isArray(options)
              && Object.keys(options).every((key) => key === "includeTlsChannelId"));
            const explicit = args.length >= 3 || (args.length === 2 && typeof args[0] === "string" && !isOptions);
            const own = !explicit || !args[0] || args[0] === runtime.id;
            const original = send(...args);
            let answer = original;
            if (own && args.length) {
              const relay = send({ __searchOffscreenRelay: true, token: prefix + ":" + (++sequence),
                message: args[explicit ? 1 : 0] }).then((reply) => {
                  if (reply && reply.relayError) throw new Error(reply.relayError);
                  return reply && reply.handled ? reply.value : undefined;
                });
              // An empty native reply must not beat the parent document's
              // reply. Preserve the first actual response from either route.
              answer = new Promise((resolve, reject) => {
                let left = 2, failure;
                const done = (value) => {
                  if (value !== undefined) resolve(value);
                  if (--left === 0) failure ? reject(failure) : resolve(undefined);
                };
                for (const response of [original, relay]) response.then(done, (error) => { failure = error; done(); });
              });
            }
            if (!callback) return answer;
            answer.then(callback, (error) => withLastError(error, callback));
          });
        }
        return;
      }
      /* Search: a content script's shim ends here */

      // An extension's page framed in a website, as Vimium's Vomnibar is:
      // its content script focuses the frame on a key press, and the page
      // focuses its box. WebKit turns that second focus() down in a frame
      // from another site until the frame has had a key or a click of its
      // own, where Chrome lets it through, so the box sat unfocused and
      // typing went nowhere until clicked (Vimium, password managers'
      // inline menus). The element last refused is remembered; the first
      // key the frame itself gets puts it there before the key lands, so
      // its letters go into the box, and the box's own key handlers hear
      // it too (Escape, Enter, arrows). From then on WebKit lets focus()
      // through for the life of the frame.
      // Vimium's find bar (/) is focused by its own page alone, so the keys
      // stayed with the website and the frame never got that first one.
      // Refused for a box one types in, the frame asks the extension's own
      // script in the page around it to give it the keys.
      if (embedded && typeof HTMLElement === "function" && typeof document !== "undefined") {
        const focus = HTMLElement.prototype.focus;
        let wanted = null;
        put(HTMLElement.prototype, "focus", function () {
          const result = focus.apply(this, arguments);
          wanted = document.activeElement === this ? null : this;
          if (wanted && wanted.isConnected && !document.hasFocus() && (wanted.isContentEditable || /^(INPUT|TEXTAREA)$/.test(wanted.tagName))) parent.postMessage({ __searchTakesKeys: true }, "*");
          return result;
        });
        window.addEventListener("keydown", (event) => {
          const target = wanted;
          if (!event.isTrusted || !target) return;
          wanted = null;
          if (!target.isConnected || document.activeElement === target) return;
          focus.call(target);
          if (document.activeElement !== target || event.target === target) return;
          // Heard by the box's own listeners as if typed there; the key's
          // letters follow the focus by themselves.
          const copy = new KeyboardEvent("keydown", {
            key: event.key, code: event.code, location: event.location, repeat: event.repeat,
            ctrlKey: event.ctrlKey, shiftKey: event.shiftKey, altKey: event.altKey, metaKey: event.metaKey,
            bubbles: true, cancelable: true, composed: true,
          });
          event.stopImmediatePropagation();
          if (!target.dispatchEvent(copy)) event.preventDefault();
        }, true);
      }

      // In a website's frame, everything WebKit keeps to the extension's own
      // process goes through the worker instead. What stays direct is what
      // WebKit lets a content script call too. Namespaces the shim adds
      // itself further down answer through the browser, which is allowed.
      if (embedded) {
        const direct = new Set(["runtime", "storage", "i18n", "extension", "permissions", "dom", "test"]);
        const ask = (space, method, args) => {
          while (args.length && args[args.length - 1] === undefined) args.pop();
          // A function cannot cross the message channel. Keep its source
          // separately so the worker can inject it from an extension file.
          if (space === "scripting" && method === "executeScript" && typeof (args[0] && args[0].func) === "function") {
            args = [{ ...args[0], func: undefined, __searchFunction: args[0].func.toString() }, ...args.slice(1)];
          }
          let payload;
          try { payload = JSON.parse(JSON.stringify(args)); } catch (e) { return Promise.reject(e); }
          return Promise.resolve(chrome.runtime.sendMessage({ __searchCall: { space, method, args: payload } })).then((reply) => {
            if (!reply) throw new Error("chrome." + space + "." + method + " had no answer from the extension's background");
            if (reply.error) throw new Error(reply.error);
            return reply.value;
          });
        };
        // Some members WebKit answers from the object itself, ahead of
        // anything set on it: windows.create, update and remove, and
        // chrome.windows on chrome. Put there, ours reads back as WebKit's,
        // and the call still ends the process (Affinity Pathfinder's sign-in
        // button). A namespace like that is given through a stand-in
        // `chrome` instead, which has ours for those members and WebKit's
        // own objects for the rest, so listeners still go on WebKit's
        // events. `browser` is left as WebKit's.
        const stand = new Map();
        for (const space of spaces) {
          if (direct.has(space)) continue;
          let ns; try { ns = chrome[space]; } catch (e) { continue; }
          if (!ns || typeof ns !== "object") continue;
          const names = new Set();
          for (let o = ns; o && o !== Object.prototype; o = Object.getPrototypeOf(o)) Object.getOwnPropertyNames(o).forEach((k) => names.add(k));
          const ours = new Map();
          const own = (name, value) => { put(ns, name, value); ours.set(name, value); };
          for (const name of names) {
            if (name === "constructor" || /^on[A-Z]/.test(name)) continue;
            let f; try { f = ns[name]; } catch (e) { continue; }
            if (typeof f !== "function") continue;
            // A port to a tab goes through the worker, which opens the real
            // one and carries what passes both ways (see `tabsConnectRelay`).
            // ADI Element Selector's panel, framed in the site, connects to
            // its own tab's content script so, and showed only its fallback
            // note while the port closed at once.
            if (space === "tabs" && name === "connect" && hasWorker && typeof runtime.connect === "function") {
              own(name, (tabId, info) => {
                const given = info && typeof info === "object" ? info : {};
                const to = { tabId, name: typeof given.name === "string" ? given.name : "" };
                if (typeof given.frameId === "number") to.frameId = given.frameId;
                if (typeof given.documentId === "string") to.documentId = given.documentId;
                const relay = runtime.connect({ name: tabsConnectRelay + JSON.stringify(to) });
                const port = { name: to.name, sender: undefined, onMessage: event(), onDisconnect: event() };
                let open = true, gone = null;
                const close = () => {
                  if (!open) return;
                  open = false;
                  if (gone) put(runtime, "lastError", { message: gone });
                  try { for (const f of [...port.onDisconnect.listeners]) { try { f(port); } catch (e) { setTimeout(() => { throw e; }); } } }
                  finally { if (gone) { try { delete runtime.lastError; } catch (e) {} } }
                };
                port.postMessage = (message) => {
                  if (!open) throw new Error("Attempting to use a disconnected port object");
                  relay.postMessage({ __searchRelayed: message });
                };
                // Its own disconnect tells only the other end, as in Chrome.
                // Said in words first: WebKit never tells the worker that a
                // port from a page framed in a website was disconnected, so
                // the content script would never have heard it. The same
                // when the frame goes away.
                const bye = () => {
                  if (!open) return;
                  open = false;
                  root.removeEventListener("pagehide", bye);
                  try { relay.postMessage({ __searchBye: true }); } catch (e) {}
                  try { relay.disconnect(); } catch (e) {}
                };
                port.disconnect = bye;
                root.addEventListener("pagehide", bye);
                relay.onMessage.addListener((message) => {
                  if (!open || !message || typeof message !== "object") return;
                  if (typeof message.__searchGone === "string") { gone = message.__searchGone; return; }
                  if (!("__searchRelayed" in message)) return;
                  for (const f of [...port.onMessage.listeners]) { try { f(message.__searchRelayed, port); } catch (e) { setTimeout(() => { throw e; }); } }
                });
                relay.onDisconnect.addListener(() => { root.removeEventListener("pagehide", bye); close(); });
                return port;
              });
              continue;
            }
            // Any other port can't be carried over: one that closes at once,
            // as Chrome's does when nothing answers, rather than a dead
            // process.
            if (name === "connect") {
              own(name, (...args) => {
                const port = { name: (args.find((a) => a && typeof a === "object") || {}).name || "", sender: undefined,
                  postMessage: () => {}, disconnect: () => {}, onMessage: event(), onDisconnect: event() };
                setTimeout(() => {
                  put(runtime, "lastError", { message: "Could not establish connection. Receiving end does not exist." });
                  try { for (const f of [...port.onDisconnect.listeners]) f(port); } finally { try { delete runtime.lastError; } catch (e) {} }
                });
                return port;
              });
              continue;
            }
            own(name, (...args) => {
              const callback = args.length && typeof args[args.length - 1] === "function" ? args.pop() : null;
              const answer = ask(space, name, args);
              if (!callback) return answer;
              answer.then((value) => callback(value), (error) => withLastError(error, callback));
            });
          }
          const lost = new Map([...ours].filter(([name, value]) => ns[name] !== value));
          if (!lost.size) continue;
          // What is set on the stand-in later (the blob: mending further
          // down) replaces ours there, as it would have on WebKit's object.
          stand.set(space, new Proxy(ns, {
            get: (target, key) => lost.has(key) ? lost.get(key) : Reflect.get(target, key),
            defineProperty: (target, key, d) => lost.has(key) && "value" in d ? (lost.set(key, d.value), true) : Reflect.defineProperty(target, key, d),
          }));
        }
        // Set through the fixed accessor above, which takes a replacement
        // that still carries the APIs.
        if (stand.size) {
          try { root.chrome = new Proxy(chrome, { get: (target, key) => stand.has(key) ? stand.get(key) : Reflect.get(target, key) }); } catch (e) {}
        }
      }

      // WebKit unloads an extension's worker after half a minute idle, and
      // starts it again for an event only if it remembers a listener for
      // it — which it does for messages, the worker's listener being in
      // place from its first line (see gather).
      //
      // A reply that never came is answered Chrome's way: in callback
      // form, with lastError set — WebKit calls back with nothing and no
      // error, and code that pings a tab to see if its script is there
      // waits for ever.
      const replied = (promise, callback, gone) => {
        if (typeof callback !== "function") return promise;
        promise.then((r) => r === undefined ? withLastError(new Error(gone), callback) : callback(r),
          (e) => withLastError(e, callback));
      };
      if (runtime && typeof runtime.sendMessage === "function") {
        const page = typeof document !== "undefined";
        // WebKit's own, looked up at each call — not held from the page's
        // first moment, when the page isn't yet the tab or popup it will be.
        const original = Object.getPrototypeOf(runtime).sendMessage;
        const send = (...args) => original.apply(chrome.runtime, args);
        // WebKit can also lose a worker without knowing — its process
        // stopped along with a tab's — and then answers every message with
        // nothing, for good. So after waking it, a page asks the worker
        // itself (its shim answers) at most every few seconds; no answer,
        // and the browser takes the extension up afresh.
        // The message itself doesn't wait on the answer: a worker busy
        // starting up can take seconds. An empty reply means gone; silence
        // for a quarter of a minute does too.
        // One question at a time, shared by whoever needs the answer: the
        // check that every message starts, and an empty reply to a page
        // (below). It settles "alive", or "revived" once the browser has
        // been asked to take the extension up afresh.
        let probing = null;
        const probe = () => {
          if (probing) return probing;
          // Asked three times, a second apart, then once more after waking
          // it — only then taken for gone: a restart has consequences
          // (welcome pages, a popup loading again), and a question can go
          // unanswered for reasons that pass. Waking a worker that runs
          // starts it over, so that is kept for last.
          const ping = Object.getPrototypeOf(runtime).sendMessage;
          const ask = () => Promise.race([ping.call(runtime, { __searchPing: true }), new Promise((r) => setTimeout(() => r("late"), 15000))]).catch(() => undefined);
          const pause = (ms) => new Promise((w) => setTimeout(w, ms));
          const tries = [() => ask(), () => pause(1000).then(ask), () => pause(1000).then(ask),
            () => native("background.wake", []).catch(() => {}).then(() => pause(1000)).then(ask)];
          const attempt = (i, last) => i >= tries.length || last === "pong" ? Promise.resolve(last) : tries[i]().then((r) => attempt(i + 1, r));
          const started = Date.now();
          probing = attempt(0).then((r) => {
            // Any real answer from the worker meanwhile says it runs, too:
            // the question alone can go unheard from a page that listens.
            if (r === "pong" || heard >= started) { heard = Math.max(heard, Date.now()); return "alive"; }
            if (__SEARCH_VERBOSE__) native("debug.error", ["worker check: " + String(r) + " from " + location.pathname]).catch(() => {});
            return native("background.revive", []).catch(() => {}).then(() => "revived");
          }).finally(() => { probing = null; });
          return probing;
        };
        const check = () => {
          if (!hasWorker || probing || Date.now() - heard < 5000) return;
          probe();
        };
        // Never from the background itself: a background page (WebKit makes
        // one when a manifest names scripts beside its worker, as Language
        // Reactor's does) is what would answer, and its own message never
        // reaches it — every check came back empty, and the extension was
        // restarted over and over.
        checkWorker = page && !background ? check : () => {};
        // The check above brings a lost worker back, but the message that
        // found it gone has already been answered with nothing: a popup
        // that asks its worker for its state as it opens took that for a
        // dead extension and said so (Proton Pass: "Your browser is having
        // difficulties activating"). So an empty answer to one of the
        // extension's own pages waits on the same question, with the same
        // patience: a worker that answers it heard the message and chose to
        // say nothing, or is only busy, and nothing is what the page gets,
        // as before — never the message a second time. Only once the
        // extension has been taken up afresh, and its new worker answers,
        // is the message sent once more. A lost worker answers the question
        // with nothing at once, so that takes seconds; a busy one can keep
        // it waiting, so the page is answered within twenty seconds
        // whatever happens, and a message not sent again by then never is.
        let recovering = null;
        const recover = () => {
          if (recovering) return recovering;
          const ping = Object.getPrototypeOf(runtime).sendMessage;
          const ask = () => Promise.race([ping.call(runtime, { __searchPing: true }), new Promise((r) => setTimeout(() => r("late"), 4000))]).catch(() => undefined);
          const pause = (ms) => new Promise((w) => setTimeout(w, ms));
          let expired = false, timer = 0;
          const deadline = new Promise((r) => { timer = setTimeout(() => { expired = true; r("late"); }, 20000); });
          // A revive reloads the worker from scratch: wait for it to
          // answer, up to the deadline.
          const back = () => expired ? Promise.resolve(false)
            : pause(500).then(ask).then((r) => { if (r !== "pong") return back(); heard = Math.max(heard, Date.now()); return true; });
          const settled = probe().then((state) => state === "alive" ? "alive" : back().then((ok) => ok ? "back" : "gone"));
          recovering = Promise.race([settled, deadline]).finally(() => { clearTimeout(timer); recovering = null; });
          return recovering;
        };
        const answered = (args, first) => !(page && !background && hasWorker) ? first
          : first.then((r) => r !== undefined ? r : recover().then((state) => {
            if (__SEARCH_VERBOSE__ && state !== "alive") native("debug.error", ["empty reply, worker " + state + " from " + location.pathname]).catch(() => {});
            return state === "back" ? send(...args).then((again) => { if (again !== undefined) heard = Date.now(); return again; }) : undefined;
          }));
        put(runtime, "sendMessage", (...args) => {
          const callback = typeof args[args.length - 1] === "function" ? args.pop() : null;
          // Never heard back by the one that sends it, so said for it.
          // sendMessage(null, message) is the extension's own id left empty,
          // as connect(null, {name}) is: the message is the second argument.
          const named = typeof args[0] === "string" ? args.length > 1 && typeof args[1] !== "function" : args[0] == null && args[1] !== undefined;
          const message = named ? args[1] : args[0];
          if (!inContent) tell(message, "passes");
          checkWorker();
          const own = !(args[0] && typeof args[0] === "object" && Object.keys(args[0]).some((k) => k.startsWith("__search")));
          const first = send(...args).then((r) => { if (r !== undefined) heard = Date.now(); return r; });
          // Only a message for this extension's own worker: another
          // extension's silence says nothing about this one's.
          const original = own && (typeof args[0] !== "string" || args[0] === runtime.id) ? answered(args, first) : first;
          const relayed = typeof args[0] !== "string" && own ? relay(message) : null;
          return replied(firstReply(original, relayed), callback, "The message port closed before a response was received.");
        });
      }
      // A message for a tab reaches only its content scripts in WebKit. In
      // Chrome it reaches the extension's own pages framed in that tab too —
      // 1Password's sign-in banner is one, told this way to offer a passkey
      // instead of a password, and without it the site's request failed. So
      // the worker hands it to those frames as well, and the first answer
      // from either wins.
      const alsoFramed = (answer, tabId, message, options) => {
        const nav = chrome.webNavigation;
        if (typeof tabId !== "number") return answer;
        const own = runtime.getURL("");
        const wanted = options && typeof options.frameId === "number" ? options.frameId : null;
        // By its document too, or alone: that frame's only, never another's.
        const named = options && typeof options.documentId === "string" ? options.documentId : null;
        const holds = (frameId, documentId) => named === null || documentId === named || documents.get(named) === frameId;
        const hand = (envelope) => Object.getPrototypeOf(runtime).sendMessage.call(runtime, { __searchToFrame: { tabId, ...envelope, message } });
        let framed;
        if (nav && typeof nav.getAllFrames === "function") {
          framed = Promise.resolve(nav.getAllFrames({ tabId })).then((frames) => {
            const urls = (frames || []).filter((f) => f.url && f.url.startsWith(own) && f.frameId !== 0 && (wanted === null || f.frameId === wanted) && holds(f.frameId, f.documentId)).map((f) => f.url);
            if (!urls.length) return undefined;
            return hand({ urls });
          }, () => undefined);
        } else {
          const ids = [...(framedPages.get(tabId) || new Map()).keys()].filter((id) => (wanted === null || id === wanted) && holds(id));
          if (!ids.length) return answer;
          framed = Promise.resolve(hand({ frames: ids }));
        }
        return new Promise((resolve, reject) => {
          let left = 2, failure = null;
          const none = () => { if (--left === 0) failure ? reject(failure) : resolve(undefined); };
          answer.then((v) => v !== undefined ? resolve(v) : none(), (e) => { failure = e; none(); });
          framed.then((v) => v !== undefined ? resolve(v) : none(), () => none());
        });
      };
      if (chrome.tabs && typeof chrome.tabs.sendMessage === "function") {
        const send = chrome.tabs.sendMessage.bind(chrome.tabs);
        // Chrome takes a frame's number and its document's id together;
        // WebKit refuses the two ("cannot specify both"). pCloud Pass sends
        // the login you pick that way, and nothing was filled (#2664). The
        // document's id alone names the one frame, and only while it still
        // holds that document, which is what the two ask for. Two that are
        // known not to go together reach nobody, as in Chrome.
        const nobody = "Could not establish connection. Receiving end does not exist.";
        const both = (options) => !!options && typeof options === "object" && typeof options.documentId === "string" && typeof options.frameId === "number";
        const apart = (options) => both(options) && documents.has(options.documentId) && documents.get(options.documentId) !== options.frameId;
        const exact = (options) => {
          if (!both(options)) return options;
          const { frameId, ...rest } = options;
          return rest;
        };
        if (typeof chrome.tabs.connect === "function") {
          const connect = chrome.tabs.connect.bind(chrome.tabs);
          put(chrome.tabs, "connect", (tabId, info) => {
            if (!apart(info)) return info === undefined ? connect(tabId) : connect(tabId, exact(info));
            let open = true;
            const port = { name: typeof info.name === "string" ? info.name : "", sender: undefined, onMessage: event(), onDisconnect: event(),
              postMessage: () => { if (!open) throw new Error("Attempting to use a disconnected port object"); }, disconnect: () => { open = false; } };
            setTimeout(() => {
              if (!open) return;
              open = false;
              put(runtime, "lastError", { message: nobody });
              try { for (const f of [...port.onDisconnect.listeners]) { try { f(port); } catch (e) { setTimeout(() => { throw e; }); } } }
              finally { try { delete runtime.lastError; } catch (e) {} }
            });
            return port;
          });
        }
        put(chrome.tabs, "sendMessage", (tabId, message, options, callback) => {
          if (typeof options === "function") { callback = options; options = undefined; }
          if (apart(options)) return replied(Promise.reject(new Error(nobody)), callback, nobody);
          const p = options === undefined ? send(tabId, message) : send(tabId, message, exact(options));
          return replied(background ? alsoFramed(p, tabId, message, options) : p, callback, nobody);
        });
      }

      gather(runtime && runtime.onMessage, true);
      gather(runtime && runtime.onMessageExternal);

      // Whole namespaces WebKit lacks, answered by the browser.
      const define = (name, methods, events = [], extra = {}) => {
        if (chrome[name]) return;
        const api = Object.assign({}, extra);
        for (const m of methods) api[m] = call(name + "." + m);
        for (const e of events) api[e] = event();
        put(chrome, name, api);
        if (root.browser && root.browser !== chrome && !root.browser[name]) put(root.browser, name, api);
      };
      define("bookmarks",
        ["get", "getChildren", "getRecent", "getSubTree", "getTree", "search", "create", "move", "update", "remove", "removeTree"],
        ["onCreated", "onRemoved", "onChanged", "onMoved", "onChildrenReordered", "onImportBegan", "onImportEnded"]);
      define("history",
        ["search", "getVisits", "addUrl", "deleteUrl", "deleteRange", "deleteAll"],
        ["onVisited", "onVisitRemoved"]);
      define("downloads",
        ["download", "search", "pause", "resume", "cancel", "open", "show", "showDefaultFolder", "erase", "removeFile", "getFileIcon"],
        ["onCreated", "onChanged", "onErased", "onDeterminingFilename"]);
      // A blob URL made in an extension worker belongs to that worker. The
      // page WebKit uses to perform downloads cannot read it. Hand WebKit a
      // data URL instead, then tell the extension when Search has saved it.
      // SingleFile waits for downloads.onChanged before ending its save task.
      if (chrome.downloads?.onChanged?.listeners) {
        const downloads = chrome.downloads;
        const start = downloads.download;
        const search = downloads.search;
        put(downloads, "download", (options, ...rest) => {
          const callback = typeof rest[rest.length - 1] === "function" ? rest.pop() : null;
          const pending = (async () => {
            let request = options;
            if (typeof options?.url === "string" && options.url.startsWith("blob:")) {
              const blob = await (await fetch(options.url)).blob();
              // Held whole in the worker as it is turned into a data: address:
              // past half a gigabyte it is refused, not tried (Security).
              if (blob.size > 512 * 1024 * 1024) throw new Error("This file is too large to save from an extension's worker (over 512 MB).");
              const bytes = new Uint8Array(await blob.arrayBuffer());
              let binary = "";
              for (let i = 0; i < bytes.length; i += 8192) binary += String.fromCharCode(...bytes.subarray(i, i + 8192));
              request = { ...options, url: "data:" + (blob.type || "application/octet-stream") + ";base64," + btoa(binary) };
            }
            const id = await start.call(downloads, request, ...rest);
            const deadline = Date.now() + 120000;
            const completed = async () => {
              try {
                const items = await search.call(downloads, { id });
                if (items?.some((item) => item.id === id && item.state === "complete" && item.exists)) {
                  for (const listener of [...downloads.onChanged.listeners]) listener({ id, state: { current: "complete", previous: "in_progress" } });
                  return;
                }
              } catch (e) {}
              if (Date.now() >= deadline) {
                for (const listener of [...downloads.onChanged.listeners]) listener({ id, state: { current: "interrupted", previous: "in_progress" }, error: { current: "NETWORK_FAILED" } });
                return;
              }
              setTimeout(completed, 250);
            };
            setTimeout(completed, 0);
            return id;
          })();
          if (!callback) return pending;
          pending.then((id) => callback(id), (error) => withLastError(error, callback));
        });
      }
      const ownPanel = !chrome.sidePanel;
      define("sidePanel", ["open", "close", "setOptions", "getOptions", "setPanelBehavior", "getPanelBehavior"]);
      // A tab's own panel options, and which of Search's tabs that is: the
      // button asks the tab in front, which has no number on Search's side.
      // Told after the options themselves, so a sidePanel.open right after
      // setOptions still finds them.
      if (ownPanel && chrome.sidePanel && chrome.tabs && typeof chrome.tabs.get === "function") {
        const setOptions = chrome.sidePanel.setOptions, open = chrome.sidePanel.open;
        // Which tab a number is, still being told: open waits for it, so a
        // panel opened for a tab behind goes with that tab (idea 643).
        const placing = new Map();
        put(chrome.sidePanel, "setOptions", (options, ...rest) => {
          const answer = setOptions(options, ...rest);
          const tabId = options && options.tabId;
          if (typeof tabId === "number") {
            const told = Promise.all([chrome.tabs.get(tabId), frames()])
              .then(([tab, known]) => tab && native("sidePanel.placed", [tabId, placeOf(tab, known)]))
              .catch(() => {});
            placing.set(tabId, told);
            told.then(() => { if (placing.get(tabId) === told) placing.delete(tabId); });
          }
          return answer;
        });
        put(chrome.sidePanel, "open", (options, ...rest) => {
          const told = options && placing.get(options.tabId);
          return told ? told.then(() => open(options, ...rest)) : open(options, ...rest);
        });
      }
      const offscreen = ["createDocument", "closeDocument", "hasDocument"];
      const Reason = new Proxy({}, { get: (_, key) => String(key) });
      define("offscreen", offscreen, [], { Reason });
      // WebKit has an offscreen of its own since macOS 27.3, but its document
      // can't load the sandbox pages Search serves, nor keeps the worker
      // awake (ExtensionOffscreen does both), and it has no Reason. WebKit's
      // object can't be replaced, only what is on it.
      for (const space of [chrome.offscreen, root.browser && root.browser.offscreen]) {
        if (!space) continue;
        for (const m of offscreen) put(space, m, call("offscreen." + m));
        put(space, "Reason", Reason);
      }
      define("tabGroups", ["get", "query", "update", "move"],
        ["onCreated", "onRemoved", "onUpdated", "onMoved"], { TAB_GROUP_ID_NONE: -1,
          // Read as the worker starts: Claude's lists its colours in a class.
          Color: { GREY: "grey", BLUE: "blue", RED: "red", YELLOW: "yellow", GREEN: "green",
            PINK: "pink", PURPLE: "purple", CYAN: "cyan", ORANGE: "orange" } });
      \#(ExtensionDevtools.shim)
      // A port to the browser for as long as something here listens for an
      // event WebKit lacks: the browser speaks on it when there is news
      // (ExtensionWatch.swift), where this used to ask every few seconds.
      // WebKit drops what a worker posts on a port only just opened, so the
      // hello is said again until the browser answers it, and once more
      // when the browser says the port has arrived ("ready"). `heard` is
      // given what comes after: the answer to the hello, once — news may
      // have come before it did — and then the news.
      const watching = (name, hello, heard) => {
        let port = null;
        const start = () => {
          if (port || !runtime || typeof runtime.connectNative !== "function") return;
          let mine;
          try { mine = runtime.connectNative(name); } catch (e) { return; }
          port = mine;
          let answered = false, tries = 0;
          const greet = () => { try { mine.postMessage(hello()); } catch (e) {} };
          const again = () => {
            if (answered || port !== mine || tries++ >= 20) return;
            greet();
            setTimeout(again, 100 * Math.min(tries, 5));
          };
          mine.onMessage.addListener((m) => {
            // Its own hello, sent back: what a worker posts in a port's first
            // moments can come to its own listeners instead of the browser
            // (see the note on ports to an app), and is no answer.
            if (port !== mine || !m || typeof m !== "object" || m.listen) return;
            if (m.ready) { if (!answered) greet(); return; }
            if (m.listening && answered) return;
            answered = true;
            heard(m);
          });
          mine.onDisconnect.addListener(() => { if (port === mine) port = null; });
          again();
        };
        const stop = () => {
          const old = port;
          port = null;
          if (old) try { old.disconnect(); } catch (e) {}
        };
        // Said again to a port already open (the interval changed).
        const update = () => { if (port) try { port.postMessage(hello()); } catch (e) {} };
        return { start, stop, update, isOpen: () => !!port };
      };
      // Groups change in Search's hands, where no event reaches the
      // extension: while it listens, the browser says when they have changed
      // and what changed is told as Chrome tells it — and at once after the
      // extension changes one itself.
      let groupsChanged = () => {};
      if (chrome.tabGroups && chrome.tabGroups.onCreated && chrome.tabGroups.onCreated.listeners) {
        const groups = chrome.tabGroups, told = ["onCreated", "onRemoved", "onUpdated"];
        let known = null;
        // What an update changes; the order of the keys is the browser's.
        const shape = (g) => JSON.stringify([g.title, g.collapsed, g.color]);
        const tell = (name, group) => {
          for (const f of groups[name].listeners) try { f(group); } catch (e) { setTimeout(() => { throw e; }); }
        };
        groupsChanged = () => {
          if (!told.some((name) => groups[name].listeners.size)) return;
          native("tabGroups.query", [{}]).then((now) => {
            const next = new Map((now || []).map((g) => [g.id, g]));
            if (known) {
              for (const [id, g] of next) {
                if (!known.has(id)) tell("onCreated", g);
                else if (shape(known.get(id)) !== shape(g)) tell("onUpdated", g);
              }
              for (const [id, g] of known) if (!next.has(id)) tell("onRemoved", g);
            }
            known = next;
          }, () => {});
        };
        // Whatever the browser says, its answer to the hello included, is
        // a reason to look: the groups are asked for and compared as before.
        const line = watching("search.groups", () => ({ listen: true, worker }), () => groupsChanged());
        for (const name of told) {
          const { addListener: add, removeListener: remove } = groups[name];
          groups[name].addListener = (f) => {
            add(f);
            if (line.isOpen()) return;
            groupsChanged();
            line.start();
          };
          // Nobody left to tell: the port goes, and what was known with it.
          groups[name].removeListener = (f) => {
            remove(f);
            if (told.some((n) => groups[n].listeners.size)) return;
            line.stop();
            known = null;
          };
        }
        put(groups, "update", (id, props, callback) => {
          if (typeof props === "function") { callback = props; props = {}; }
          const p = native("tabGroups.update", [id, props || {}]).then((g) => { groupsChanged(); return g; });
          if (typeof callback !== "function") return p;
          p.then((g) => callback(g), (e) => withLastError(e, callback));
        });
      }
      define("fontSettings",
        ["getFontList", "getFont", "setFont", "clearFont", "getDefaultFontSize", "setDefaultFontSize",
         "clearDefaultFontSize", "getDefaultFixedFontSize", "setDefaultFixedFontSize", "clearDefaultFixedFontSize",
         "getMinimumFontSize", "setMinimumFontSize", "clearMinimumFontSize"],
        ["onFontChanged", "onDefaultFontSizeChanged", "onDefaultFixedFontSizeChanged", "onMinimumFontSizeChanged"]);
      define("management", ["getSelf", "getAll", "get", "setEnabled", "uninstallSelf"],
        ["onInstalled", "onUninstalled", "onEnabled", "onDisabled"]);
      define("notifications", ["create", "update", "clear", "getAll", "getPermissionLevel"],
        ["onClicked", "onClosed", "onButtonClicked", "onPermissionLevelChanged", "onShowSettings"]);
      define("tts", ["speak", "stop", "pause", "resume", "isSpeaking", "getVoices"], ["onVoicesChanged"]);
      // Only for one that asks for it, as in Chrome — and as in Safari,
      // which has no chrome.identity at all. Code shared between a Chrome
      // and a Safari build picks its sign-in by whether chrome.identity is
      // there: a Safari app's extension that found it took the Chrome way,
      // sent its server a chromiumapp.org address made for no store id the
      // server knows, and was told "Invalid redirect uri" (idea 1520).
      if ([...(manifest.permissions || []), ...(manifest.optional_permissions || [])].includes("identity"))
      define("identity",
        ["launchWebAuthFlow", "getAuthToken", "getProfileUserInfo", "removeCachedAuthToken", "clearAllCachedAuthTokens"],
        ["onSignInChanged"],
        { getRedirectURL: (path = "") => "https://" + runtime.id + ".chromiumapp.org/" + String(path).replace(/^\//, ""),
          // Chrome's enum for getProfileUserInfo({ accountStatus }). Fathom
          // reads AccountStatus.ANY for every request it makes; without it
          // each one threw before it was sent (idea 1101).
          AccountStatus: Object.freeze({ SYNC: "SYNC", ANY: "ANY" }) });

      // Chrome's settings objects: get, set and clear, and an event.
      const setting = (name) => ({
        get: call("setting.get:" + name), set: call("setting.set:" + name),
        clear: call("setting.clear:" + name), onChange: event(),
      });
      const settings = (prefix, names) =>
        Object.fromEntries(names.map((n) => [n, setting(prefix + "." + n)]));
      const put2 = (name, api) => {
        if (chrome[name]) return;
        put(chrome, name, api);
        if (root.browser && root.browser !== chrome && !root.browser[name]) put(root.browser, name, api);
      };
      // Something only Chrome can do, answered the way Chrome answers when
      // it can't: a rejection, or lastError for a callback.
      const refuse = (what) => (...args) => {
        const callback = args.length && typeof args[args.length - 1] === "function" ? args.pop() : null;
        const error = new Error(what + " isn't available in Search");
        if (!callback) return Promise.reject(error);
        withLastError(error, callback);
      };

      define("search", ["query"]);
      define("idle", ["queryState", "getAutoLockDelay"], [],
        { IdleState: { ACTIVE: "active", IDLE: "idle", LOCKED: "locked" } });
      if (chrome.idle && !chrome.idle.onStateChanged) {
        // Told by the browser while anyone listens, the way Chrome notices
        // on its own: when the Mac has been quiet for the detection
        // interval, locks, or is used again (ExtensionWatch.swift).
        const changed = event(), { addListener: add, removeListener: remove } = changed;
        let every = 60, state = "active";
        const line = watching("search.idle", () => ({ listen: true, worker, every }), (m) => {
          if (typeof m.state !== "string" || m.state === state) return;
          state = m.state;
          for (const g of changed.listeners) try { g(m.state); } catch (e) { setTimeout(() => { throw e; }); }
        });
        changed.addListener = (f) => { add(f); line.start(); };
        // The last one gone, the port goes with it, and the browser stops
        // looking. A listener back starts from active, as the first did.
        changed.removeListener = (f) => {
          remove(f);
          if (changed.listeners.size) return;
          line.stop();
          state = "active";
        };
        put(chrome.idle, "onStateChanged", changed);
        put(chrome.idle, "setDetectionInterval", (seconds) => {
          every = Math.max(15, Number(seconds) || 60);
          line.update();
        });
      }
      define("power", ["requestKeepAwake", "releaseKeepAwake", "reportActivity"]);
      define("browsingData",
        ["remove", "removeAppcache", "removeCache", "removeCacheStorage", "removeCookies", "removeDownloads",
         "removeFileSystems", "removeFormData", "removeHistory", "removeIndexedDB", "removeLocalStorage",
         "removePasswords", "removeServiceWorkers", "removeWebSQL", "settings"]);
      define("sessions", ["getRecentlyClosed", "getDevices", "restore"], ["onChanged"], { MAX_SESSION_RESULTS: 25 });
      define("topSites", ["get"]);
      define("readingList", ["query", "addEntry", "removeEntry", "updateEntry"],
        ["onEntryAdded", "onEntryRemoved", "onEntryUpdated"]);
      put2("system", {
        cpu: { getInfo: call("system.cpu.getInfo") },
        memory: { getInfo: call("system.memory.getInfo") },
        storage: { getInfo: call("system.storage.getInfo"), ejectDevice: refuse("system.storage.ejectDevice"),
                   getAvailableCapacity: refuse("system.storage.getAvailableCapacity"), onAttached: event(), onDetached: event() },
        display: { getInfo: call("system.display.getInfo"), onDisplayChanged: event() },
      });
      put2("privacy", {
        services: settings("privacy.services", ["alternateErrorPagesEnabled", "autofillAddressEnabled",
          "autofillCreditCardEnabled", "autofillEnabled", "passwordSavingEnabled", "safeBrowsingEnabled",
          "safeBrowsingExtendedReportingEnabled", "searchSuggestEnabled", "spellingServiceEnabled", "translationServiceEnabled"]),
        network: settings("privacy.network", ["networkPredictionEnabled", "webRTCIPHandlingPolicy"]),
        websites: settings("privacy.websites", ["adMeasurementEnabled", "doNotTrackEnabled", "fledgeEnabled",
          "hyperlinkAuditingEnabled", "protectedContentEnabled", "referrersEnabled", "relatedWebsiteSetsEnabled",
          "thirdPartyCookiesAllowed", "topicsEnabled"]),
        IPHandlingPolicy: { DEFAULT: "default", DEFAULT_PUBLIC_AND_PRIVATE_INTERFACES: "default_public_and_private_interfaces",
          DEFAULT_PUBLIC_INTERFACE_ONLY: "default_public_interface_only", DISABLE_NON_PROXIED_UDP: "disable_non_proxied_udp" },
      });
      const contentSetting = () => ({
        get: (details, cb) => { const v = { setting: "allow" }; if (cb) cb(v); else return Promise.resolve(v); },
        set: (details, cb) => { if (cb) cb(); else return Promise.resolve(); },
        clear: (details, cb) => { if (cb) cb(); else return Promise.resolve(); },
        getResourceIdentifiers: (cb) => { if (cb) cb([]); else return Promise.resolve([]); },
      });
      put2("contentSettings", Object.fromEntries(["automaticDownloads", "autoVerify", "camera", "clipboard", "cookies",
        "images", "javascript", "location", "microphone", "notifications", "plugins", "popups", "sound"]
        .map((n) => [n, contentSetting()])));
      put2("proxy", { settings: setting("proxy.settings"), onProxyError: event() });
      put2("omnibox", { setDefaultSuggestion: () => {}, onInputStarted: event(), onInputChanged: event(),
        onInputEntered: event(), onInputCancelled: event(), onDeleteSuggestion: event() });
      // Screen recording (see ExtensionCapture.swift). Chrome's picker is
      // Search's question, then the Mac's own; the stream id it hands back is
      // an id Search gives once, which getUserMedia in the extension's page
      // turns into the stream. Defined only for an extension that asks for
      // it, as in Chrome: Awesome Screenshot records with getDisplayMedia
      // when there is no desktopCapture.
      const declares = (name) => [...(manifest.permissions || []), ...(manifest.optional_permissions || [])].includes(name);
      const recorder = !inContent && !worker && typeof navigator !== "undefined" && !!navigator.mediaDevices
        && typeof root.MediaDevices === "function";
      // Only an extension's own page, at the top: Search checks that too.
      const captureChannel = (() => {
        try { return recorder && !embedded && window.top === window ? root.webkit.messageHandlers.searchCapture : null; } catch (e) { return null; }
      })();
      const askCapture = (op, body) => captureChannel
        ? Promise.resolve(captureChannel.postMessage(Object.assign({ op }, body)))
        : Promise.resolve({ error: "NotAllowedError", message: "Recording isn't available here" });
      const refused = (reply) => new DOMException(String(reply && reply.message || "Permission denied"), String(reply && reply.error || "NotAllowedError"));
      // What WebKit's getDisplayMedia takes: no min, no exact.
      const displayVideo = (v) => {
        if (!v || typeof v !== "object") return true;
        const out = {};
        for (const k of ["width", "height", "frameRate"]) {
          const x = v[k] ?? (v.mandatory && v.mandatory["max" + k[0].toUpperCase() + k.slice(1)]);
          if (typeof x === "number") out[k] = { max: x };
          else if (x && typeof x === "object") {
            const y = {};
            if (x.max !== undefined) y.max = x.max;
            if (x.ideal !== undefined) y.ideal = x.ideal;
            if (Object.keys(y).length) out[k] = y;
          }
        }
        return Object.keys(out).length ? out : true;
      };
      if (recorder) {
        const P = root.MediaDevices.prototype;
        const realGUM = P.getUserMedia, realGDM = P.getDisplayMedia;
        const held = new Map();
        // Called by Search alone (ExtensionCapture.record). WebKit counts an
        // app's call as a click, and only until its first await, so the
        // page's own getDisplayMedia — kept before any of the extension's
        // code ran — is called at once.
        if (typeof realGDM === "function") {
          Object.defineProperty(root, Symbol.for("search.capture"), { value: (token, video) => {
            let started;
            try { started = realGDM.call(navigator.mediaDevices, { video: video == null ? true : video, audio: false }); }
            catch (e) { return Promise.resolve({ error: e.name, message: String(e.message) }); }
            return started.then((stream) => {
              held.set(token, stream);
              // An id never taken is stopped, not left recording.
              setTimeout(() => {
                if (held.get(token) !== stream) return;
                held.delete(token);
                stream.getTracks().forEach((t) => t.stop());
              }, 60000);
              return { ok: true };
            }, (e) => ({ error: e.name, message: String(e.message) }));
          } });
        }
        // Chrome's desktop and tab constraints, which WebKit would read as a
        // plain camera request.
        const desktopId = (c) => {
          if (!c || typeof c !== "object") return null;
          const m = c.mandatory || c;
          return /^(desktop|screen|window|tab)$/.test(String(m.chromeMediaSource || "")) ? String(m.chromeMediaSourceId || "") : null;
        };
        // Chrome's older constraints (mandatory, optional, goog…) in the
        // standard form.
        const standard = (t) => {
          if (!t || typeof t !== "object" || !(t.mandatory || t.optional)) return t;
          const out = {};
          for (const [k, v] of Object.entries(t)) if (k !== "mandatory" && k !== "optional") out[k] = v;
          const set = (name, part, v) => { const x = out[name] && typeof out[name] === "object" ? out[name] : {}; x[part] = v; out[name] = x; };
          const read = (k, v, strong) => {
            const m = /^(min|max)(Width|Height|FrameRate|AspectRatio)$/.exec(k);
            if (m) return set(m[2][0].toLowerCase() + m[2].slice(1), m[1], v);
            if (k === "sourceId" || k === "deviceId") return set("deviceId", strong ? "exact" : "ideal", v);
            const goog = { googEchoCancellation: "echoCancellation", googAutoGainControl: "autoGainControl", googNoiseSuppression: "noiseSuppression" }[k];
            if (goog) out[goog] = v;
          };
          for (const [k, v] of Object.entries(t.mandatory || {})) read(k, v, true);
          for (const o of t.optional || []) for (const [k, v] of Object.entries(o || {})) read(k, v, false);
          return Object.keys(out).length ? out : true;
        };
        const take = async (id, c) => {
          let stream = held.get(id);
          if (!stream && id) {
            const reply = await askCapture("consume", { token: id, video: displayVideo(c.video) });
            if (!reply || !reply.ok) throw refused(reply);
            stream = held.get(id);
          }
          held.delete(id);
          if (!stream) throw refused();
          // The sound of a screen or a tab alone: WebKit records none.
          if (desktopId(c.video) === null) {
            stream.getTracks().forEach((t) => t.stop());
            throw new DOMException("Search can't record the sound of a screen or a tab", "NotFoundError");
          }
          const [track] = stream.getVideoTracks();
          const want = displayVideo(c.video);
          if (track && want !== true) try { await track.applyConstraints(want); } catch (e) {}
          return stream;
        };
        put(P, "getUserMedia", function (c) {
          const asked = c || {};
          const id = desktopId(asked.video) ?? desktopId(asked.audio);
          if (id !== null) return take(id, asked);
          const self = this;
          // An offscreen document is lent to the pill first (see
          // ExtensionCapture, "lend"); one not made to record is refused.
          return askCapture("lend", {}).then((reply) => {
            if (captureChannel && (!reply || !reply.ok)) throw refused(reply);
            return realGUM.call(self, { audio: standard(asked.audio), video: standard(asked.video) });
          });
        });
        if (typeof realGDM === "function") {
          put(P, "getDisplayMedia", function (c) {
            const asked = c || {};
            const surface = asked.video && typeof asked.video === "object" ? String(asked.video.displaySurface || "") : "";
            return askCapture("display", { video: displayVideo(asked.video), surface }).then((reply) => {
              const stream = reply && reply.ok && held.get(reply.token);
              if (!stream) throw refused(reply);
              held.delete(reply.token);
              return stream;
            });
          });
        }
        // Chrome's older callback form, which Loom still records with.
        const legacy = function (c, ok, fail) {
          navigator.mediaDevices.getUserMedia(c).then(ok, (e) => { if (typeof fail === "function") fail(e); });
        };
        for (const name of ["getUserMedia", "webkitGetUserMedia"]) {
          if (typeof navigator[name] !== "function") put(root.Navigator.prototype, name, legacy);
        }
      }
      // Clipboard in an extension's own pages: WebKit refuses writeText and
      // readText in a hidden or framed extension page (such as Vimium's HUD
      // iframe or an offscreen document) when there is no synchronous click in
      // that frame (#2311). Let WebKit try first; when it refuses with
      // NotAllowedError, ask Search, which checks permissions, real user
      // interaction, and one-time consent before touching the Mac's clipboard.
      if (!inContent && !worker && typeof navigator !== "undefined" && navigator.clipboard) {
        const clip = navigator.clipboard;
        const target = (typeof root.Clipboard === "function" && root.Clipboard.prototype
          && Object.prototype.isPrototypeOf.call(root.Clipboard.prototype, clip))
          ? root.Clipboard.prototype : clip;
        const realWriteText = typeof clip.writeText === "function" ? clip.writeText.bind(clip) : null;
        const realWrite = typeof clip.write === "function" ? clip.write.bind(clip) : null;
        const realReadText = typeof clip.readText === "function" ? clip.readText.bind(clip) : null;
        const denied = (e) => !!e && (e.name === "NotAllowedError" || e.name === "SecurityError");
        const notAllowed = (e) => {
          const message = String((e && e.message) || e || "Clipboard request was not allowed");
          if (typeof root.DOMException === "function") return new root.DOMException(message, "NotAllowedError");
          const error = new Error(message);
          error.name = "NotAllowedError";
          return error;
        };
        // One-time token consumed by Search directly inside this frame so
        // Swift can verify the call came from this frame in the touched tab
        // (or a visible extension page), never a background/offscreen page.
        const pendingTokens = new Set();
        const tokenSymbol = Symbol.for("search.ext.clipboardToken");
        try {
          Object.defineProperty(root, tokenSymbol, {
            value: (t) => typeof t === "string" && pendingTokens.delete(t),
            configurable: false, writable: false, enumerable: false,
          });
        } catch (e) {}
        const askNative = (api, args) => {
          const token = (root.crypto && typeof root.crypto.randomUUID === "function")
            ? root.crypto.randomUUID()
            : Math.random().toString(36).slice(2) + "-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2);
          pendingTokens.add(token);
          return native(api, [...args, token]).finally(() => { pendingTokens.delete(token); });
        };
        if (realWriteText) {
          put(target, "writeText", function (text) {
            const value = text === undefined ? "" : String(text);
            return Promise.resolve().then(() => realWriteText(value)).catch((err) => {
              if (!denied(err)) throw err;
              return askNative("clipboard.writeText", [value]).then(() => undefined, (e) => { throw notAllowed(e); });
            });
          });
        }
        if (realWrite) {
          put(target, "write", function (items) {
            return Promise.resolve().then(() => realWrite(items)).catch(async (err) => {
              if (!denied(err) || !Array.isArray(items) || items.length !== 1) throw err;
              const item = items[0];
              const types = item && Array.isArray(item.types) ? item.types : [];
              if (types.length !== 1 || types[0] !== "text/plain" || typeof item.getType !== "function") throw err;
              const blob = await item.getType("text/plain");
              const value = await blob.text();
              try { await askNative("clipboard.writeText", [value]); } catch (e) { throw notAllowed(e); }
            });
          });
        }
        if (realReadText) {
          put(target, "readText", function () {
            return Promise.resolve().then(() => realReadText()).catch((err) => {
              if (!denied(err)) throw err;
              return askNative("clipboard.readText", []).then((value) => (typeof value === "string" ? value : ""), (e) => { throw notAllowed(e); });
            });
          });
        }
        // document.execCommand("copy") in an extension's own page, as Paper
        // Snapshot and other clipboard offscreen documents copy (idea 1130):
        // Chrome lets an extension with clipboardWrite copy that way with no
        // click, WebKit can refuse and return false, and the offscreen page
        // never has focus to get one. And where WebKit does copy, it cleans
        // the HTML a copy listener puts: comments and handlers dropped,
        // styles rewritten into every element. Chrome leaves it as written,
        // and Paper Snapshot's listener puts text/html alone. So what the
        // listener puts as text/plain and text/html is noted, and goes
        // through the same native write as writeText above: when WebKit
        // refuses (the selected text then, with no listener), and when it
        // copied such HTML. Only for an extension that declares
        // clipboardWrite, and Search checks the grant again. A copy that
        // carries any other type stays WebKit's own.
        const DocumentProto = typeof root.Document === "function" ? root.Document.prototype : null;
        const realExec = DocumentProto && typeof DocumentProto.execCommand === "function" ? DocumentProto.execCommand : null;
        if (realExec && declares("clipboardWrite")) {
          const selectedText = (doc) => {
            try {
              const field = doc.activeElement;
              if (field && typeof field.value === "string" && typeof field.selectionStart === "number"
                  && typeof field.selectionEnd === "number" && field.selectionEnd > field.selectionStart) {
                return field.value.slice(field.selectionStart, field.selectionEnd);
              }
              const selection = typeof doc.getSelection === "function" ? doc.getSelection() : null;
              return selection ? String(selection) : "";
            } catch (e) { return ""; }
          };
          // What the copy under way has had put into it, by type.
          let noted = null;
          const kind = (type) => {
            const t = String(type).trim().toLowerCase().split(";")[0];
            return t === "text" ? "text/plain" : t;
          };
          const Transfer = typeof root.DataTransfer === "function" ? root.DataTransfer.prototype : null;
          if (Transfer && typeof Transfer.setData === "function" && typeof Transfer.clearData === "function") {
            const { setData, clearData } = Transfer;
            put(Transfer, "setData", function (type, value) {
              const r = setData.apply(this, arguments);
              if (noted) noted.set(kind(type), String(value));
              return r;
            });
            put(Transfer, "clearData", function (type) {
              const r = clearData.apply(this, arguments);
              if (noted) { if (type === undefined) noted.clear(); else noted.delete(kind(type)); }
              return r;
            });
          }
          // The same through its items: a string or a file added, one taken
          // out, or all of them.
          const Items = typeof root.DataTransferItemList === "function" ? root.DataTransferItemList.prototype : null;
          const heed = (name, note) => {
            const real = Items && Items[name];
            if (typeof real !== "function") return;
            put(Items, name, function (...args) {
              const change = noted && note(args, this);
              const r = real.apply(this, args);
              if (change) change();
              return r;
            });
          };
          heed("add", ([value, type]) => () => noted.set(typeof value === "string" ? kind(type) : "file", String(value)));
          heed("remove", ([at], items) => { const item = items[at], type = item && item.kind === "string" ? kind(item.type) : "file"; return () => noted.delete(type); });
          heed("clear", () => () => noted.clear());
          const listened = (doc) => {
            try {
              if (typeof root.DataTransfer !== "function" || typeof root.ClipboardEvent !== "function") return null;
              const data = new root.DataTransfer();
              const event = new root.ClipboardEvent("copy", { clipboardData: data, bubbles: true, cancelable: true });
              const at = doc.activeElement || doc.body || doc;
              at.dispatchEvent(event);
              if (!event.defaultPrevented) return null;
              const got = (type) => {
                const value = noted.has(type) ? noted.get(type) : data.getData(type);
                return typeof value === "string" ? value : "";
              };
              return { text: got("text/plain"), html: got("text/html") };
            } catch (e) { return null; }
          };
          let bridging = false;
          const send = ({ text, html }) => {
            (html ? askNative("clipboard.writeHTML", [text, html]) : askNative("clipboard.writeText", [text])).catch(() => {});
          };
          put(DocumentProto, "execCommand", function (command, ...rest) {
            // A copy listener that copies again is answered by WebKit alone.
            if (bridging || typeof command !== "string" || command.toLowerCase() !== "copy") return realExec.call(this, command, ...rest);
            let event = null;
            const see = (e) => { event = e; };
            bridging = true;
            noted = new Map();
            try {
              root.addEventListener("copy", see, true);
              let done;
              try { done = realExec.call(this, command, ...rest); } finally { root.removeEventListener("copy", see, true); }
              if (done) {
                const html = noted.get("text/html");
                if (html && event && event.defaultPrevented && [...noted.keys()].every((t) => t === "text/html" || t === "text/plain")) {
                  send({ text: noted.get("text/plain") || "", html });
                }
                return done;
              }
              noted = new Map();
              const copied = listened(this) || { text: selectedText(this), html: "" };
              if (!copied.text && !copied.html) return done;
              send(copied);
              return true;
            } finally { bridging = false; noted = null; }
          });
        }
      }
      if (declares("desktopCapture")) {
        let asks = 0;
        const cancelled = new Set();
        put2("desktopCapture", {
          chooseDesktopMedia: (sources, tab, cb) => {
            const f = typeof tab === "function" ? tab : cb;
            const id = ++asks;
            const done = (token) => { if (!cancelled.has(id) && typeof f === "function") f(token || "", { canRequestAudioTrack: false }); };
            // From a page: asked and recorded there at once, so a cancelled
            // picker is an empty id, as in Chrome. From the worker, which has
            // nothing to record in: an id for one of its pages to use.
            const asked = worker || background || !captureChannel
              ? native("capture.grant", [sources || []])
              : askCapture("choose", { sources: sources || [] }).then((r) => (r && r.ok ? r.token : ""));
            Promise.resolve(asked).then(done, () => done(""));
            return id;
          },
          cancelChooseDesktopMedia: (id) => { cancelled.add(id); },
          DesktopCaptureSourceType: { SCREEN: "screen", WINDOW: "window", TAB: "tab", AUDIO: "audio" },
        });
      }
      // A tab alone can't be recorded in Search: an extension that falls back
      // to the screen, as Loom does, records the window instead.
      if (declares("tabCapture")) {
        put2("tabCapture", { capture: refuse("tabCapture.capture"), getMediaStreamId: refuse("tabCapture.getMediaStreamId"),
          getCapturedTabs: (cb) => { if (cb) cb([]); else return Promise.resolve([]); }, onStatusChanged: event() });
      }
      put2("pageCapture", { saveAsMHTML: refuse("pageCapture.saveAsMHTML") });
      put2("debugger", { attach: refuse("debugger.attach"), detach: refuse("debugger.detach"),
        sendCommand: refuse("debugger.sendCommand"), getTargets: (cb) => { if (cb) cb([]); else return Promise.resolve([]); },
        onEvent: event(), onDetach: event() });
      put2("gcm", { register: refuse("gcm.register"), unregister: refuse("gcm.unregister"), send: refuse("gcm.send"),
        onMessage: event(), onMessagesDeleted: event(), onSendError: event() });
      put2("instanceID", { getID: refuse("instanceID.getID"), getToken: refuse("instanceID.getToken"),
        deleteID: refuse("instanceID.deleteID"), deleteToken: refuse("instanceID.deleteToken"),
        getCreationTime: refuse("instanceID.getCreationTime"), onTokenRefresh: event() });
      // Rules that show a button on matching pages: every button is always
      // shown in Search, so there is nothing for them to do.
      const rules = () => ({ addRules: (r, cb) => { if (cb) cb(r || []); }, removeRules: (i, cb) => { if (cb) cb(); },
        getRules: (i, cb) => { const f = typeof i === "function" ? i : cb; if (f) f([]); } });
      put2("declarativeContent", { onPageChanged: rules(),
        PageStateMatcher: function (o) { Object.assign(this, o); }, ShowAction: function () {}, ShowPageAction: function () {},
        SetIcon: function (o) { Object.assign(this, o); }, RequestContentScript: function (o) { Object.assign(this, o); } });

      // WebKit serves an extension's .wasm files without the application/wasm
      // type, so compiling one as it streams in fails. Most code falls back
      // to fetching it whole, with a warning; some has no fallback and
      // stops. The whole file is what they get from the start.
      if (root.WebAssembly && typeof WebAssembly.instantiateStreaming === "function") {
        const own = (r) => r && typeof r.url === "string" && /^(chrome|webkit)-extension:/.test(r.url);
        const instantiate = WebAssembly.instantiateStreaming.bind(WebAssembly);
        WebAssembly.instantiateStreaming = async (source, imports) => {
          const response = await source;
          return own(response) ? WebAssembly.instantiate(await response.arrayBuffer(), imports) : instantiate(response, imports);
        };
        if (typeof WebAssembly.compileStreaming === "function") {
          const compile = WebAssembly.compileStreaming.bind(WebAssembly);
          WebAssembly.compileStreaming = async (source) => {
            const response = await source;
            return own(response) ? WebAssembly.compile(await response.arrayBuffer()) : compile(response);
          };
        }
      }

      // Members Chrome has on the namespaces WebKit has too, that WebKit
      // leaves out. Plenty are read at the top of a worker — an enum, an
      // event to listen to — where one missing member is a TypeError that
      // stops the whole worker before it has done anything.
      const fill = (name, members) => {
        const target = chrome[name];
        if (!target) return;
        for (const [key, value] of Object.entries(members)) {
          let there;
          try { there = target[key]; } catch (e) {}
          if (there === undefined) put(target, key, value);
        }
      };
      const resolve = (value) => (...args) => {
        const callback = args.length && typeof args[args.length - 1] === "function" ? args.pop() : null;
        const v = typeof value === "function" ? value(...args) : value;
        if (!callback) return Promise.resolve(v);
        setTimeout(() => callback(v));
      };
      const enumOf = (...values) => Object.fromEntries(values.map((v) => [v.toUpperCase().replace(/[-.]/g, "_").replace(/([a-z])([A-Z])/g, "$1_$2").toUpperCase(), v]));
      const resourceTypes = enumOf("main_frame", "sub_frame", "stylesheet", "script", "image", "font", "object",
        "xmlhttprequest", "ping", "csp_report", "media", "websocket", "webtransport", "webbundle", "other");
      fill("runtime", {
        onUpdateAvailable: event(), onRestartRequired: event(), onSuspend: event(), onSuspendCanceled: event(),
        onBrowserUpdateAvailable: event(), onConnectNative: event(), onUserScriptConnect: event(), onUserScriptMessage: event(),
        requestUpdateCheck: (callback) => {
          if (typeof callback === "function") { setTimeout(() => callback("no_update", {})); return; }
          return Promise.resolve({ status: "no_update" });
        },
        restart: () => {}, restartAfterDelay: resolve(undefined),
        getPackageDirectoryEntry: refuse("runtime.getPackageDirectoryEntry"),
        OnInstalledReason: enumOf("install", "update", "chrome_update", "shared_module_update"),
        OnRestartRequiredReason: enumOf("app_update", "os_update", "periodic"),
        PlatformArch: { ARM: "arm", ARM64: "arm64", X86_32: "x86-32", X86_64: "x86-64", MIPS: "mips", MIPS64: "mips64" },
        PlatformNaclArch: { ARM: "arm", X86_32: "x86-32", X86_64: "x86-64", MIPS: "mips", MIPS64: "mips64" },
        PlatformOs: { MAC: "mac", WIN: "win", ANDROID: "android", CROS: "cros", LINUX: "linux", OPENBSD: "openbsd", FUCHSIA: "fuchsia" },
        RequestUpdateCheckStatus: enumOf("throttled", "no_update", "update_available"),
        ContextType: { TAB: "TAB", POPUP: "POPUP", BACKGROUND: "BACKGROUND", OFFSCREEN_DOCUMENT: "OFFSCREEN_DOCUMENT",
          SIDE_PANEL: "SIDE_PANEL", DEVELOPER_TOOLS: "DEVELOPER_TOOLS" },
      });
      // The popup Search shows is a page of its own, known to WebKit as a
      // tab with no place in the row (no index). Chrome has no current
      // tab in a popup, and lists it among the popup views; extensions lay
      // themselves out by that (Bitwarden, Proton Pass: or else they fill
      // the window as if in a tab).
      if (typeof document !== "undefined") {
        // Known at once for the manifest's popup page — pages lay themselves
        // out before any answer can come back — and settled by what WebKit
        // says of the tab.
        let popup = (() => {
          try {
            const m = runtime.getManifest(), a = m.action || m.browser_action || {};
            return !!a.default_popup && new URL(a.default_popup, location.origin + "/").pathname === location.pathname;
          } catch (e) { return false; }
        })();
        // Not in a website's frame: never the popup, and asking costs the
        // worker a message for every frame the extension opens.
        if (!embedded && chrome.tabs && typeof chrome.tabs.getCurrent === "function") {
          const getCurrent = chrome.tabs.getCurrent.bind(chrome.tabs);
          // Undefined outside a tab, as Chrome answers: WebKit answers null
          // in the side panel, and Claude's panel, reading `.id` of what
          // isn't undefined, said "Claude isn't available on this page".
          const current = () => Promise.resolve(getCurrent()).then((t) => {
            if (t && !(t.index >= 0 && t.index < 1e6)) { popup = true; return undefined; }
            if (t) popup = false;
            return t || undefined;
          });
          current().catch(() => {});
          put(chrome.tabs, "getCurrent", (callback) => {
            const p = current();
            if (typeof callback !== "function") return p;
            p.then((t) => callback(t), (e) => withLastError(e, callback));
          });
        }
        if (chrome.extension && typeof chrome.extension.getViews === "function") {
          const extension = chrome.extension;
          const getViews = extension.getViews.bind(extension);
          const views = (properties = {}) => {
            let list = [...(getViews(properties) || [])];
            if (popup && properties.type === "tab") list = list.filter((v) => v !== root);
            if (popup && (!properties.type || properties.type === "popup") && !list.includes(root)) list.push(root);
            return list;
          };
          put(extension, "getViews", views);
          // WebKit's getViews is read-only, and so is chrome.extension: both
          // ignore any redefinition without a word. The popup page's code
          // is then handed a `chrome` of its own, built on WebKit's, whose
          // extension namespace answers getViews and passes everything else
          // on (Malwarebytes lays itself out as a tab otherwise).
          if (popup && extension.getViews !== views) {
            const bound = new Map();
            const ownExtension = Object.create(extension);
            for (const key of Object.getOwnPropertyNames(extension)) {
              if (key === "getViews") continue;
              Object.defineProperty(ownExtension, key, { configurable: true, enumerable: true, get: () => {
                const v = extension[key];
                if (typeof v !== "function") return v;
                if (!bound.has(key)) bound.set(key, v.bind(extension));
                return bound.get(key);
              } });
            }
            Object.defineProperty(ownExtension, "getViews", { value: views, configurable: true, writable: true, enumerable: true });
            const ownChrome = Object.create(chrome);
            Object.defineProperty(ownChrome, "extension", { value: ownExtension, configurable: true, writable: true, enumerable: true });
            for (const key of ["chrome", "browser"]) {
              try { if (root[key] === chrome) root[key] = ownChrome; } catch (e) {}
            }
          }
        }
      }
      fill("extension", {
        getURL: (path) => runtime.getURL(path), ViewType: { TAB: "tab", POPUP: "popup" },
        sendRequest: (...args) => runtime.sendMessage(...args), onRequest: event(), onRequestExternal: event(),
        getExtensionTabs: () => [], setUpdateUrlData: () => {},
      });
      fill("tabs", {
        TabStatus: enumOf("unloaded", "loading", "complete"), MutedInfoReason: enumOf("user", "capture", "extension"),
        WindowType: enumOf("normal", "popup", "panel", "app", "devtools"),
        ZoomSettingsMode: enumOf("automatic", "manual", "disabled"),
        ZoomSettingsScope: { PER_ORIGIN: "per-origin", PER_TAB: "per-tab" },
        MAX_CAPTURE_VISIBLE_TAB_CALLS_PER_SECOND: 2, TAB_INDEX_NONE: -1,
        getZoomSettings: resolve({ mode: "automatic", scope: "per-origin", defaultZoomFactor: 1 }),
        setZoomSettings: resolve(undefined), onZoomChange: event(),
        onSelectionChanged: event(), onActiveChanged: event(), onHighlightChanged: event(),
        getSelected: (windowId, callback) => {
          const f = typeof windowId === "function" ? windowId : callback;
          chrome.tabs.query({ active: true, currentWindow: true }).then((t) => f && f(t[0]));
        },
        getAllInWindow: (windowId, callback) => {
          const f = typeof windowId === "function" ? windowId : callback;
          chrome.tabs.query({ currentWindow: true }).then((t) => f && f(t));
        },
      });
      if (chrome.tabs) {
        // Moving, sleeping and bringing forward tabs, by where they are in
        // the row — the one thing both sides agree on.
        const settle = () => new Promise((r) => setTimeout(r, 60));
        const byIndex = (api) => async (ids, extra) => {
          const out = [];
          for (const id of Array.isArray(ids) ? ids : [ids]) {
            const tab = await chrome.tabs.get(id);
            await native(api, [placeOf(tab, await frames()), extra]);
            await settle();
            out.push(await chrome.tabs.get(id).catch(() => tab));
          }
          return Array.isArray(ids) ? out : out[0];
        };
        const withCallback = (f) => (...args) => {
          const callback = args.length && typeof args[args.length - 1] === "function" ? args.pop() : null;
          const p = f(...args);
          if (!callback) return p;
          p.then((v) => callback(v), (e) => withLastError(e, callback));
        };
        const indexes = async (ids) => {
          const known = await frames();
          return Promise.all((Array.isArray(ids) ? ids : [ids]).map((id) => chrome.tabs.get(id).then((t) => placeOf(t, known))));
        };
        fill("tabs", {
          // Into a group, a new one or one named by its number, or out of
          // one. A group left with no tab is gone, as in Chrome.
          group: withCallback(async (options = {}) => {
            const id = await native("tabs.group", [await indexes(options.tabIds), options.groupId ?? -1]);
            groupsChanged();
            return id;
          }),
          ungroup: withCallback(async (ids) => {
            await native("tabs.ungroup", [await indexes(ids)]);
            groupsChanged();
          }),
          move: withCallback(async (ids, props = {}) => {
            const list = Array.isArray(ids) ? ids : [ids];
            const out = [];
            let at = props.index ?? -1;
            for (const id of list) {
              out.push(await byIndex("tabs.move")(id, at));
              if (at !== -1) at++;
            }
            return Array.isArray(ids) ? out : out[0];
          }),
          discard: withCallback((id) => id === undefined
            ? chrome.tabs.query({ active: false, currentWindow: true }).then((t) => t[0] && byIndex("tabs.discard")(t[0].id))
            : byIndex("tabs.discard")(id)),
          highlight: withCallback(async (info = {}) => {
            const first = Array.isArray(info.tabs) ? info.tabs[0] : info.tabs;
            const window = info.windowId ?? (await chrome.windows.getCurrent()).id;
            await native("tabs.activate", [{ i: first, w: (await frames()).get(window) }]);
            await settle();
            return chrome.windows ? chrome.windows.getCurrent({ populate: true }) : undefined;
          }),
        });
      }
      fill("windows", {
        // Chrome's, and not WebKit's: an extension subscribing to it at
        // start — Session Buddy, inside a try — threw there and never
        // reached the rest, its button's listener included. Never fired:
        // a window's bounds are read when they are asked for.
        onBoundsChanged: event(),
        CreateType: enumOf("normal", "popup", "panel"), WindowType: enumOf("normal", "popup", "panel", "app", "devtools"),
        WindowState: { NORMAL: "normal", MINIMIZED: "minimized", MAXIMIZED: "maximized", FULLSCREEN: "fullscreen", LOCKED_FULLSCREEN: "locked-fullscreen" },
      });
      fill("storage", {
        managed: { get: resolve({}), getBytesInUse: resolve(0), onChanged: event() },
        AccessLevel: { TRUSTED_CONTEXTS: "TRUSTED_CONTEXTS", TRUSTED_AND_UNTRUSTED_CONTEXTS: "TRUSTED_AND_UNTRUSTED_CONTEXTS" },
      });
      // A page at the address of the extension's popup hears no events
      // from WebKit: WebKit takes it for its own popup, and Search's popup
      // is a view of Search's. The one that matters, storage.onChanged —
      // Bitwarden learns a self-hosted server's address from it — is passed
      // on by the background, which does hear it, to such pages: the popup,
      // and the same page opened in a tab ("pop out"). They keep their
      // address, which extensions check (Dark Reader only answers its popup
      // at its own).
      {
        const manifest = (() => { try { return runtime.getManifest() || {}; } catch (e) { return {}; } })();
        const action = manifest.action || manifest.browser_action || {};
        let popupPath = null;
        try { if (typeof action.default_popup === "string" && action.default_popup) popupPath = new URL(action.default_popup, location.origin + "/").pathname; } catch (e) {}
        const relay = popupPath && !embedded && typeof BroadcastChannel === "function" ? new BroadcastChannel("search-storage") : null;
        if (relay && background && chrome.storage && chrome.storage.onChanged) {
          kept.add(chrome.storage.onChanged);
          chrome.storage.onChanged.addListener((changes, area) => {
            try { relay.postMessage({ changes, area }); } catch (e) {}
          });
        } else if (relay && !background && typeof location !== "undefined" && location.pathname === popupPath && chrome.storage) {
          const all = new Set(), byArea = {};
          const mend = (ev, set) => {
            if (!ev || typeof ev !== "object") return;
            put(ev, "addListener", (f) => { if (typeof f === "function") set.add(f); });
            put(ev, "removeListener", (f) => { set.delete(f); });
            put(ev, "hasListener", (f) => set.has(f));
            put(ev, "hasListeners", () => set.size > 0);
          };
          mend(chrome.storage.onChanged, all);
          for (const area of ["local", "sync", "session", "managed"]) {
            const store = chrome.storage[area];
            if (store && store.onChanged) mend(store.onChanged, byArea[area] = new Set());
          }
          relay.onmessage = ({ data }) => {
            if (!data || !data.changes) return;
            for (const f of [...all]) { try { f(data.changes, data.area); } catch (e) { console.error(e); } }
            for (const f of [...(byArea[data.area] || [])]) { try { f(data.changes); } catch (e) { console.error(e); } }
          };
        }
      }
      // Items built with Object.create(null) — Chrome stores them, WebKit
      // throws that an object is expected.
      for (const area of ["local", "sync", "session"]) {
        const store = chrome.storage && chrome.storage[area];
        if (!store || typeof store.set !== "function") continue;
        const set = store.set.bind(store);
        put(store, "set", (items, ...rest) => set(items && typeof items === "object" && Object.getPrototypeOf(items) !== Object.prototype ? Object.assign({}, items) : items, ...rest));
      }
      // One localStorage for the extension's pages framed in websites, as
      // Chrome keeps: WebKit keeps a framed page's storage per website, so
      // Affinity Pathfinder, which keeps its sign-in there, was signed in on
      // one company's site and signed out on every other. What such a page
      // writes is kept in the extension's session storage too (sharedKey,
      // written by the worker, hidden from the extension), in batches: a
      // quarter of a second after the first change at most, and as the page
      // goes. A framed page takes that copy from the worker as it opens —
      // and opens again if it had already read something older — and hears
      // every change after, with the storage event Chrome would fire. A page
      // in a private tab, or one the worker doesn't answer, keeps its own.
      if (embedded && sharedArea && runtime && root.localStorage && root.Storage) {
        const ls = root.localStorage, proto = Storage.prototype;
        const real = { get: proto.getItem, set: proto.setItem, remove: proto.removeItem, clear: proto.clear };
        const send = (message) => Promise.resolve(Object.getPrototypeOf(runtime).sendMessage.call(runtime, message));
        const writer = Math.random().toString(36).slice(2);
        const readEarly = new Set(), mine = new Map();
        const own = (o, key) => Object.prototype.hasOwnProperty.call(o, key);
        let ready = false, off = false, queued = [], counted = [], timer = null;
        const flush = () => {
          clearTimeout(timer); timer = null;
          if (!ready || off || !queued.length) return;
          const ops = queued, keys = counted;
          queued = []; counted = [];
          const settle = () => { for (const key of keys) { const n = mine.get(key) - 1; if (n > 0) mine.set(key, n); else mine.delete(key); } };
          send({ __searchFramedStorage: { by: writer, ops } }).then(settle, settle);
        };
        const share = (op) => {
          if (off) return;
          if (op.clear) queued = [op];
          else {
            queued = queued.filter((o) => o.key !== op.key); queued.push(op);
            mine.set(op.key, (mine.get(op.key) || 0) + 1); counted.push(op.key);
          }
          if (ready && !timer) timer = setTimeout(flush, 250);
        };
        try { root.addEventListener("pagehide", flush); } catch (e) {}
        proto.getItem = function (key) { if (this === ls && !ready) readEarly.add(String(key)); return real.get.apply(this, arguments); };
        proto.setItem = function (key, value) {
          const result = real.set.apply(this, arguments);
          if (this === ls) share({ key: String(key), value: String(value) });
          return result;
        };
        proto.removeItem = function (key) {
          const result = real.remove.apply(this, arguments);
          if (this === ls) share({ key: String(key), value: null });
          return result;
        };
        proto.clear = function () {
          const result = real.clear.apply(this, arguments);
          if (this === ls) share({ clear: true });
          return result;
        };
        // Into this website's copy, as another page of the extension changed
        // it: a storage event for each key that differs.
        const take = (values, before) => {
          const changed = [];
          for (const key of Object.keys(before || {})) {
            if (!own(values, key) && !mine.has(key) && real.get.call(ls, key) !== null) {
              const old = real.get.call(ls, key); real.remove.call(ls, key); changed.push([key, old, null]);
            }
          }
          for (const [key, value] of Object.entries(values)) {
            if (mine.has(key) || typeof value !== "string") continue;
            const old = real.get.call(ls, key);
            if (old !== value) { real.set.call(ls, key, value); changed.push([key, old, value]); }
          }
          return changed;
        };
        const keepOwn = () => { off = true; queued = []; counted = []; mine.clear(); };
        send({ __searchFramedStorage: { read: true } }).then((answer) => {
          if (!answer || answer.private || !answer.values) { keepOwn(); return; }
          const changed = take(answer.values, null);
          ready = true;
          // The page already read one of them as it was here: it opens again,
          // with the extension's — once, should that keep happening.
          if (changed.some(([key]) => readEarly.has(key))) {
            let last = 0;
            try { last = Number(sessionStorage.getItem("__searchFramedReload")) || 0; } catch (e) {}
            if (Date.now() - last > 10000) {
              try { sessionStorage.setItem("__searchFramedReload", String(Date.now())); } catch (e) {}
              location.reload();
              return;
            }
          }
          flush();
        }, keepOwn);
        if (chrome.storage.onChanged) {
          Object.getPrototypeOf(chrome.storage.onChanged).addListener.call(chrome.storage.onChanged, (changes, area) => {
            const change = area === "session" && changes && changes[sharedKey];
            if (!change || !ready || off) return;
            // The copy gone (the extension cleared its session storage) is
            // not every key removed: this page keeps what it has.
            const now = change.newValue, before = change.oldValue || { values: {} };
            if (!now || now.by === writer) return;
            for (const [key, old, value] of take(now.values || {}, before.values || {})) {
              try { root.dispatchEvent(new StorageEvent("storage", { key, oldValue: old, newValue: value, url: location.href, storageArea: ls })); } catch (e) {}
            }
          });
        }
      }
      fill("scripting", {
        ExecutionWorld: { ISOLATED: "ISOLATED", MAIN: "MAIN", USER_SCRIPT: "USER_SCRIPT" },
        StyleOrigin: { AUTHOR: "AUTHOR", USER: "USER" },
      });
      // The popup an extension sets for its button, told to the browser too:
      // Search opens a popup itself (see Extensions.press), and has to know
      // which page it is now.
      for (const name of ["action", "browserAction"]) {
        const a = chrome[name];
        if (!a || typeof a.setPopup !== "function") continue;
        const setPopup = a.setPopup.bind(a);
        put(a, "setPopup", (details = {}, callback) => {
          const tell = (index) => native("action.popup", [details.popup || "", index]).catch(() => {});
          if (typeof details.tabId === "number" && chrome.tabs) chrome.tabs.get(details.tabId).then((t) => tell(t.index), () => {});
          else tell(-1);
          return setPopup(details, callback);
        });
        // Opened by Search, from the page the button has at the call. Left
        // to WebKit, the promise settles before the browser is asked to show
        // anything, and an extension that unsets its popup straight after —
        // Inoreader sets it, opens it, then sets it back to none — has left
        // nothing to open by then.
        if (typeof a.openPopup === "function") {
          put(a, "openPopup", (options, callback) => {
            if (typeof options === "function") callback = options;
            const promise = native("action.open", []);
            if (!callback) return promise;
            promise.then(() => callback(), (error) => withLastError(error, callback));
          });
        }
      }
      fill("action", {
        getUserSettings: resolve({ isOnToolbar: true }), onUserSettingsChanged: event(),
        setBadgeTextColor: resolve(undefined), getBadgeTextColor: resolve([255, 255, 255, 255]),
      });
      fill("webNavigation", {
        onCreatedNavigationTarget: event(), onHistoryStateUpdated: event(), onReferenceFragmentUpdated: event(), onTabReplaced: event(),
        TransitionType: enumOf("link", "typed", "auto_bookmark", "auto_subframe", "manual_subframe", "generated",
          "start_page", "form_submit", "reload", "keyword", "keyword_generated"),
        TransitionQualifier: enumOf("client_redirect", "server_redirect", "forward_back", "from_address_bar"),
      });
      fill("webRequest", {
        OnBeforeRequestOptions: { BLOCKING: "blocking", REQUEST_BODY: "requestBody", EXTRA_HEADERS: "extraHeaders" },
        OnBeforeSendHeadersOptions: { REQUEST_HEADERS: "requestHeaders", BLOCKING: "blocking", EXTRA_HEADERS: "extraHeaders" },
        OnSendHeadersOptions: { REQUEST_HEADERS: "requestHeaders", EXTRA_HEADERS: "extraHeaders" },
        OnHeadersReceivedOptions: { BLOCKING: "blocking", RESPONSE_HEADERS: "responseHeaders", EXTRA_HEADERS: "extraHeaders" },
        OnAuthRequiredOptions: { RESPONSE_HEADERS: "responseHeaders", BLOCKING: "blocking", ASYNC_BLOCKING: "asyncBlocking", EXTRA_HEADERS: "extraHeaders" },
        OnResponseStartedOptions: { RESPONSE_HEADERS: "responseHeaders", EXTRA_HEADERS: "extraHeaders" },
        OnBeforeRedirectOptions: { RESPONSE_HEADERS: "responseHeaders", EXTRA_HEADERS: "extraHeaders" },
        OnCompletedOptions: { RESPONSE_HEADERS: "responseHeaders", EXTRA_HEADERS: "extraHeaders" },
        OnErrorOccurredOptions: { EXTRA_HEADERS: "extraHeaders" },
        ResourceType: resourceTypes, MAX_HANDLER_BEHAVIOR_CHANGED_CALLS_PER_10_MINUTES: 20,
        handlerBehaviorChanged: resolve(undefined), onActionIgnored: event(),
      });
      fill("declarativeNetRequest", {
        GUARANTEED_MINIMUM_STATIC_RULES: 30000, MAX_NUMBER_OF_REGEX_RULES: 1000, MAX_NUMBER_OF_SESSION_RULES: 5000,
        MAX_NUMBER_OF_UNSAFE_DYNAMIC_RULES: 5000, MAX_NUMBER_OF_UNSAFE_SESSION_RULES: 5000,
        MAX_GETMATCHEDRULES_CALLS_PER_INTERVAL: 20, GETMATCHEDRULES_QUOTA_INTERVAL: 10,
        DYNAMIC_RULESET_ID: "_dynamic", SESSION_RULESET_ID: "_session",
        getAvailableStaticRuleCount: resolve(30000), getDisabledRuleIds: resolve([]), updateStaticRules: resolve(undefined),
        testMatchOutcome: refuse("declarativeNetRequest.testMatchOutcome"), onRuleMatchedDebug: event(),
        RuleActionType: { BLOCK: "block", REDIRECT: "redirect", ALLOW: "allow", UPGRADE_SCHEME: "upgradeScheme",
          MODIFY_HEADERS: "modifyHeaders", ALLOW_ALL_REQUESTS: "allowAllRequests" },
        ResourceType: resourceTypes, HeaderOperation: enumOf("append", "set", "remove"),
        DomainType: { FIRST_PARTY: "firstParty", THIRD_PARTY: "thirdParty" },
        RequestMethod: enumOf("connect", "delete", "get", "head", "options", "patch", "post", "put", "other"),
        UnsupportedRegexReason: { SYNTAX_ERROR: "syntaxError", MEMORY_LIMIT_EXCEEDED: "memoryLimitExceeded" },
      });
      const contextTypes = enumOf("all", "page", "frame", "selection", "link", "editable", "image", "video", "audio",
        "launcher", "browser_action", "page_action", "action");
      fill("contextMenus", { ContextType: contextTypes, ItemType: enumOf("normal", "checkbox", "radio", "separator") });
      fill("menus", { ContextType: contextTypes, ItemType: enumOf("normal", "checkbox", "radio", "separator") });

      // Rules WebKit can't carry out — a header it doesn't know how to set,
      // say — are refused one by one, where Chrome would take them all. The
      // rest still go in: one rule Search can't honour shouldn't cost an
      // extension every other rule, or its startup.
      const dnr = chrome.declarativeNetRequest;
      // Before WebKit sees them, rules are put the way it takes them: a
      // redirect to one of the extension's own files by path rather than by
      // address, and without the resource types it has no name for.
      const unknownTypes = new Set(["webtransport", "webbundle", "object"]);
      const base = (() => { try { return runtime.getURL(""); } catch (e) { return ""; } })();
      const misread = (r) => {
        const c = r && r.condition, type = r && r.action && r.action.type;
        if (c && (c.responseHeaders !== undefined || c.excludedResponseHeaders !== undefined)) return true;
        // A site's own audio as `media`: the song itself in WebKit (#1892,
        // takesOwnAudio in ExtensionShims.swift).
        if (c && (type === "redirect" || type === "block")
          && Array.isArray(c.resourceTypes) && c.resourceTypes.length === 1 && c.resourceTypes[0] === "media"
          && Array.isArray(c.initiatorDomains) && c.initiatorDomains.length > 0
          && c.initiatorDomains.every((d) => d === "open.spotify.com" || d === "spotify.com")
          && String(c.urlFilter || c.regexFilter || "").includes("/audio/")) return true;
        return !!(c && typeof c.regexFilter === "string" && c.requestDomains !== undefined
          && (type === "redirect" || type === "modifyHeaders"));
      };
      // WebKit's patterns lack some of what Chrome's (RE2's) have: `\d`,
      // `\w` and counts are refused, measured on 27.2 with isRegexSupported.
      // Each is written out the long way, as the same pattern: `\d` as
      // `[0-9]`, `\w` as `[A-Za-z0-9_]` (in a class, its members), `x{3,}`
      // as `xxx+`. Chrome takes all three, and WebKit refused each such rule
      // outright. A count on a
      // group is written out only where no substitution reads the groups by
      // number, which copies of the group would renumber; a count over 16
      // is left as it was.
      const widen = (re, numbered) => {
        let out = "", i = 0, inClass = false, last = null, lastGroup = false, hyphen = false;
        const opens = [];
        while (i < re.length) {
          const ch = re[i];
          if (ch === "\\" && i + 1 < re.length) {
            const n = re[i + 1];
            const sub = n === "d" ? (inClass ? "0-9" : "[0-9]") : n === "w" ? (inClass ? "A-Za-z0-9_" : "[A-Za-z0-9_]") : "\\" + n;
            if (!inClass) { last = out.length; lastGroup = false; }
            out += sub; i += 2;
            // `[\w-%]`: the hyphen after a class escape is a hyphen, but
            // after its members written out it would make a range. It goes
            // last in the class, where it is a hyphen again.
            if (inClass && sub !== "\\" + n && re[i] === "-" && re[i + 1] !== "]") { hyphen = true; i++; }
            continue;
          }
          if (inClass) {
            if (ch === "]") { if (hyphen) out += "-"; hyphen = false; inClass = false; }
            out += ch; i++; continue;
          }
          if (ch === "[") {
            last = out.length; lastGroup = false; inClass = true; out += ch; i++;
            if (re[i] === "^") { out += "^"; i++; }
            if (re[i] === "]") { out += "]"; i++; }
            continue;
          }
          if (ch === "(") { opens.push(out.length); out += ch; i++; last = null; continue; }
          if (ch === ")") { const start = opens.pop(); out += ch; i++; last = start === undefined ? null : start; lastGroup = true; continue; }
          if (ch === "{") {
            const m = /^\{(\d+)(,(\d*))?\}/.exec(re.slice(i));
            const least = m ? Number(m[1]) : 0;
            const most = !m ? 0 : m[2] === undefined ? least : m[3] === "" ? Infinity : Number(m[3]);
            if (m && last !== null && !(lastGroup && numbered) && least <= 16 && most >= least && (most === Infinity || most - least <= 16)) {
              const atom = out.slice(last);
              out = out.slice(0, last) + (most === Infinity
                ? (least ? atom.repeat(least - 1) + atom + "+" : atom + "*")
                : atom.repeat(least) + (atom + "?").repeat(most - least));
              i += m[0].length; last = null; continue;
            }
            out += ch; i++; last = null; continue;
          }
          if ("|^$*+?".includes(ch)) last = null; else { last = out.length; lastGroup = false; }
          out += ch; i++;
        }
        return out;
      };
      // `\.site\.com\/rest` becomes `^[^:\/?#]+:\/\/[^\/?#]*\.site\.com\/rest`:
      // the same text, now only where it ends the address's host. Only for a
      // pattern that opens on a site it lists (bare, after `\.` or after
      // `\/`), with no sites excluded beside it and no substitution whose
      // groups would be renumbered. Rules against one site's own scripts
      // are often of this shape.
      const pinToSite = (r) => {
        const c = r.condition, redirect = r.action && r.action.redirect;
        if (!Array.isArray(c.requestDomains) || c.excludedRequestDomains) return null;
        const re = c.regexFilter;
        // `^https?://update.greasyfork\.org/…` names its host already: where
        // that host is one of the sites listed, or under one, the list adds
        // nothing and is let go. A dot left bare there would match any
        // character, so it is written `\.`, and the pattern matches no host
        // the list didn't name. A port written out stays as it is. Nothing
        // goes in front, so a substitution's \0 to \9 name what they did.
        // Tampermonkey catches script links with rules of this shape (#1975).
        // An alternative outside any group, or a slash made optional, would
        // reach hosts past the one named: such a pattern isn't pinned.
        const named = /^(\^(?:\(\?:[a-z?|]+\)|[a-z?]+):(?:\/\/|\\\/\\\/))([a-z0-9-]+(?:\\?\.[a-z0-9-]+)*)(?=(?::[0-9]+)?(?:\/|\\\/)(?![?*+{]))/i.exec(re);
        const alternates = (tail) => {
          let depth = 0;
          for (let k = 0; k < tail.length; k++) {
            const ch = tail[k];
            if (ch === "\\") { k++; continue; }
            if (ch === "[") {
              k++;
              if (tail[k] === "^") k++;
              while (k < tail.length && tail[k] !== "]") { if (tail[k] === "\\") k++; k++; }
              continue;
            }
            if (ch === "(") depth++;
            else if (ch === ")") depth--;
            else if (ch === "|" && depth <= 0) return true;
          }
          return false;
        };
        if (named && !alternates(re.slice(named[0].length))) {
          const host = named[2].replace(/\\\./g, ".").toLowerCase();
          const listed = c.requestDomains.some((site) => typeof site === "string" && site
            && (host === site.toLowerCase() || host.endsWith("." + site.toLowerCase())));
          if (listed && !host.split(".").includes("")) {
            const { requestDomains, ...rest } = c;
            return { ...r, condition: { ...rest, regexFilter: named[1] + named[2].replace(/\\?\./g, "\\.") + re.slice(named[0].length) } };
          }
        }
        if (redirect && redirect.regexSubstitution) return null;
        // An alternative (`a|b`) would sit outside the prefix and match
        // anywhere once the list is let go: such a rule stays left out.
        if (re.includes("|")) return null;
        for (const site of c.requestDomains) {
          if (typeof site !== "string" || !site) continue;
          const name = site.toLowerCase().replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "\\/";
          const host = re.startsWith("\\." + name) ? "[^\\/?#]*\\."
            : re.startsWith("\\/" + name) ? ""
            : re.startsWith(name) ? "([^\\/?#]*\\.)?" : null;
          if (host === null) continue;
          const { requestDomains, ...rest } = c;
          return { ...r, condition: { ...rest, regexFilter: "^[^:\\/?#]+:\\/\\/" + host + (re.startsWith(name) ? re : re.slice(2)) } };
        }
        return null;
      };
      const mendRule = (rule) => {
        if (!rule || typeof rule !== "object") return rule;
        const r = { ...rule, action: rule.action && { ...rule.action }, condition: rule.condition && { ...rule.condition } };
        const redirect = r.action && r.action.redirect;
        if (redirect && typeof redirect.url === "string" && base && redirect.url.startsWith(base)) {
          r.action.redirect = { extensionPath: "/" + redirect.url.slice(base.length) };
        }
        const c = r.condition;
        if (c && Array.isArray(c.resourceTypes)) {
          c.resourceTypes = c.resourceTypes.filter((t) => !unknownTypes.has(t));
          if (!c.resourceTypes.length) return null;
        }
        if (c && Array.isArray(c.excludedResourceTypes)) c.excludedResourceTypes = c.excludedResourceTypes.filter((t) => !unknownTypes.has(t));
        // An empty list of sites to leave out leaves out none, in Chrome. To
        // the retry below it read as a rule for all but some, so a block
        // rule with `excludedInitiatorDomains: []` was left out with that
        // kind.
        if (c) for (const key of ["excludedRequestDomains", "excludedInitiatorDomains", "excludedDomains"]) {
          if (Array.isArray(c[key]) && !c[key].length) delete c[key];
        }
        if (c && typeof c.regexFilter === "string") c.regexFilter = widen(c.regexFilter, !!(redirect && redirect.regexSubstitution));
        // A pattern beside a list of sites: WebKit drops the list and takes
        // the rule for every address its pattern matches (see
        // misreadByWebKit in ExtensionShims.swift). Where the pattern opens
        // on one of the sites it lists — `\.site\.com\/…` — it is pinned to
        // that site as the address's host, and the list let go: the rule
        // then acts on no more than it named, if on a little less. A pinned
        // rule WebKit would still misread (one on a response's headers) is
        // left out below like any other.
        if (misread(r)) {
          const pinned = pinToSite(r);
          if (pinned && !misread(pinned)) return pinned;
        }
        // Otherwise a redirect or a header change of that shape is left out
        // rather than carried out everywhere: uBlock Origin Lite's strict
        // blocking, `^https?://.*` for thousands of named sites, sent every
        // page to its warning (#709). So is a rule on a response's headers,
        // which WebKit has no word for and would carry out on every request
        // it otherwise matches.
        if (misread(r)) {
          try { native("debug.error", ["declarativeNetRequest: " + (r.action && r.action.type) + " rule " + r.id + " left out — WebKit would carry it out beyond what it names"]).catch(() => {}); } catch (x) {}
          return null;
        }
        return r;
      };
      // Supported if WebKit takes the widened pattern, or every piece
      // `spread` would split it into. uBlock Origin Lite drops a refused
      // regex before adding it, so it never reached `spread`.
      const regexSupported = (options, original) => {
        const ask = (o) => Promise.resolve(original(o)).then((r) => r || { isSupported: false, reason: "syntaxError" },
          () => ({ isSupported: false, reason: "syntaxError" }));
        if (!options || typeof options.regex !== "string") return ask(options);
        const whole = widen(options.regex, false);
        return ask({ ...options, regex: whole }).then((r) => {
          if (r.isSupported || !/\||\(\?:|\{\d/.test(whole)) return r;
          const pieces = expandRegex(whole);
          if (!pieces || !pieces.length || pieces.length > madeStride) return r;
          return Promise.all(pieces.map((regex) => ask({ ...options, regex })))
            .then((all) => all.every((x) => x.isSupported) ? { isSupported: true } : r);
        });
      };
      if (dnr && typeof dnr.isRegexSupported === "function") {
        const original = dnr.isRegexSupported.bind(dnr);
        put(dnr, "isRegexSupported", (options, callback) => {
          const p = regexSupported(options, original);
          if (typeof callback !== "function") return p;
          p.then((r) => callback(r));
        });
      }
      // WebKit's rules take a narrow kind of regular expression: no `|` and
      // no `(?:`. Tampermonkey's rule for .user.js links has both, so a
      // script couldn't be installed from a link (idea 197). A pattern
      // that can be written without them, matching exactly the same
      // addresses, becomes that many rules; one that can't (a choice inside
      // a repeated group, a look-around) is left out as before. Nothing is
      // widened: every rule matches what its pattern matched.
      //
      // A group keeps its brackets, one choice inside them, so a redirect's
      // \1 or \2 still names the same part of the address (#1776). Only a
      // group inside one of the choices would change the count: the
      // patterns come back marked `groupsInChoices` then, and a redirect
      // that counts groups isn't split.
      const expandRegex = (source, limit = 24) => {
        let i = 0, opened = 0, groupsInChoices = false;
        // The groups the pieces have beyond the pattern's, by number.
        const added = [];
        // An atom repeated a counted number of times, a{2,4}, written out
        // as a a a? a?: the same strings, without the braces WebKit refuses.
        const counted = (atom) => {
          const m = /^\{(\d+)(,(\d*))?\}/.exec(source.slice(i));
          if (!m) return atom;
          const least = Number(m[1]), most = m[2] === undefined ? least : m[3] === "" ? null : Number(m[3]);
          if (most === null || most < least || most > 12) return null;
          i += m[0].length;
          return atom.repeat(least) + (atom + "?").repeat(most - least);
        };
        const alternatives = () => {
          let options = [""];
          const all = [];
          const first = opened;
          let chose = false;
          // Groups added in here, for a choice around them (below).
          const addedFirst = added.length;
          while (i < source.length) {
            const c = source[i];
            if (c === "\\") {
              const kind = source[i + 1];
              const size = kind === "x" ? 4 : kind === "c" ? 3
                : kind === "u" ? (source[i + 2] === "{" ? source.indexOf("}", i) + 1 - i : 6) : 2;
              if (size < 2 || /[1-9]/.test(kind || "")) return null;
              const t = source.slice(i, i + size);
              i += size;
              const piece = counted(t);
              if (piece === null) return null;
              options = options.map((o) => o + piece);
              continue;
            }
            if (c === "[") {
              let j = i + 1;
              if (source[j] === "^") j++;
              if (source[j] === "]") j++;
              while (j < source.length && source[j] !== "]") { if (source[j] === "\\") j++; j++; }
              const t = source.slice(i, j + 1);
              i = j + 1;
              const piece = counted(t);
              if (piece === null) return null;
              options = options.map((o) => o + piece);
              continue;
            }
            if (c === "|") { all.push(...options); options = [""]; chose = true; i++; continue; }
            if (c === ")") break;
            if (c === "(") {
              i++;
              const captures = !source.startsWith("?:", i);
              // The count before this group's own: a group added for it
              // comes before any group inside it.
              const before = opened;
              if (!captures) i += 2;
              else if (source[i] === "?") return null;
              else opened++;
              const inner = alternatives();
              if (inner === null || source[i] !== ")") return null;
              i++;
              if (/^[*+?{]/.test(source[i] || "")) {
                if (inner.length > 1 || source[i] === "{") return null;
                // (?:…)? comes back as (…)?, a group more: its number is
                // kept, and a substitution's \1–\9 from there on are moved
                // past it (numbered below). Clickbait Remover 2.0 writes its
                // covers' optional part so, in each of its redirect rules.
                if (!captures) added.push(before + 1);
                options = options.map((o) => o + "(" + inner[0] + ")");
                continue;
              }
              options = options.flatMap((o) => inner.map((x) => o + (captures ? "(" + x + ")" : x)));
              if (options.length > limit) return null;
              continue;
            }
            i++;
            const piece = /[.\w/:-]/.test(c) ? counted(c) : c;
            if (piece === null) return null;
            options = options.map((o) => o + piece);
          }
          all.push(...options);
          // A group, or a group added, in one of the choices: the pieces
          // don't all count the same, so a redirect that counts isn't split.
          if (chose && (opened > first || added.length > addedFirst)) groupsInChoices = true;
          return all.length > limit ? null : all;
        };
        const out = alternatives();
        if (out === null || i !== source.length) return null;
        out.groupsInChoices = groupsInChoices;
        out.added = added;
        return out;
      };
      // A rule over the pieces of its regex. A group one of them has beyond
      // the pattern's leaves every \1–\9 after it naming one part further
      // along, so each is moved past as many added groups as sit before it.
      // A number that would pass \9 isn't written: the rule stays as it was.
      const numbered = (rule, patterns) => {
        const action = rule && rule.action, redirect = action && action.redirect;
        const substitution = redirect && redirect.regexSubstitution, extra = patterns.added || [];
        if (!extra.length || typeof substitution !== "string") return rule;
        let past = false;
        // A doubled backslash is one written out: a digit after it is text.
        const shifted = substitution.replace(/\\(\\|[1-9])/g, (whole, digit) => {
          if (digit === "\\") return whole;
          const at = Number(digit) + extra.filter((group) => group <= Number(digit)).length;
          if (at > 9) past = true;
          return "\\" + at;
        });
        return past ? null : { ...rule, action: { ...action, redirect: { ...redirect, regexSubstitution: shifted } } };
      };
      // The rules made from one are kept out of sight: the extension sees its
      // own, and taking it away takes them too. Their ids come from the
      // rule's own, so nothing has to be remembered — a relaunch, a worker
      // started afresh or a second page all know which they are (Security).
      const madeBase = 1000000000, madeStride = 32;
      const madeIds = (id) => Number.isInteger(id) && id >= 1 && id < 30000000
        ? Array.from({ length: madeStride - 1 }, (_, k) => madeBase + id * madeStride + k + 1) : [];
      // Session rules kept as dynamic ones have a range of their own, above
      // every rule made from another (see "Session rules, kept" below).
      const keptBase = 2000000000, keptSpan = 100000000;
      const madeFrom = (id, present) => {
        if (!Number.isInteger(id) || id <= madeBase || id >= keptBase) return null;
        const offset = id - madeBase, k = offset % madeStride, from = (offset - k) / madeStride;
        return k && present.has(from) ? from : null;
      };
      const spread = (name, rule, taken) => {
        const c = rule && rule.condition;
        const pattern = c && c.regexFilter;
        if (typeof pattern !== "string" || !/\||\(\?:|\{\d/.test(pattern)) return [rule];
        const substitution = rule.action && rule.action.redirect && rule.action.redirect.regexSubstitution;
        const patterns = expandRegex(pattern);
        if (!patterns || !patterns.length) return [rule];
        if (patterns.groupsInChoices && typeof substitution === "string" && /\\[1-9]/.test(substitution)) return [rule];
        const one = numbered(rule, patterns);
        if (!one) return [rule];
        const ids = madeIds(rule.id);
        // An id past what the scheme holds, or one already an extension's
        // own: this rule isn't written out, and is left out as before.
        if (patterns.length > 1 && (ids.length < patterns.length - 1 || ids.slice(0, patterns.length - 1).some((id) => taken.has(id)))) return [rule];
        return patterns.map((regexFilter, k) => ({ ...one, id: k === 0 ? rule.id : ids[k - 1], condition: { ...c, regexFilter } }));
      };
      // A frame's own request (sub_frame) against initiatorDomains or
      // excludedInitiatorDomains: WebKit checks the frame being loaded —
      // still about:blank — where Chrome checks the page that holds it.
      // Privacy Badger's "block soundcloud.com unless soundcloud.com asked"
      // so blocked SoundCloud's own sign-in frame on soundcloud.com, and
      // "Sign in" did nothing (idea 712); a rule for frames that given
      // pages hold let them through. The frame part of such a rule becomes
      // a rule of its own with the same sites as domains/excludedDomains,
      // which WebKit checks against the page; everything else stays with
      // the rule as written, which WebKit checks as Chrome does. Its id is
      // the last of the rule's own made ids, out of sight like the others.
      const frameIds = (id) => { const ids = madeIds(id); return ids.length ? ids[ids.length - 1] : null; };
      const framePart = (rule) => {
        const c = rule && rule.condition;
        if (!c || (c.initiatorDomains === undefined && c.excludedInitiatorDomains === undefined)) return null;
        if (c.domains !== undefined || c.excludedDomains !== undefined) return null;
        const types = c.resourceTypes;
        if (Array.isArray(types) ? !types.includes("sub_frame") : (c.excludedResourceTypes || []).includes("sub_frame")) return null;
        const rest = { ...c };
        if (Array.isArray(types)) {
          rest.resourceTypes = types.filter((t) => t !== "sub_frame");
        } else {
          rest.excludedResourceTypes = [...(c.excludedResourceTypes || ["main_frame"]), "sub_frame"];
        }
        const frame = { ...c, resourceTypes: ["sub_frame"] };
        delete frame.excludedResourceTypes;
        delete frame.initiatorDomains; delete frame.excludedInitiatorDomains;
        if (c.initiatorDomains !== undefined) frame.domains = c.initiatorDomains;
        if (c.excludedInitiatorDomains !== undefined) frame.excludedDomains = c.excludedInitiatorDomains;
        // A rule for frames alone stays one rule, under its own id.
        if (Array.isArray(rest.resourceTypes) && !rest.resourceTypes.length) return { rest: null, frame: { ...rule, condition: frame } };
        const id = frameIds(rule.id);
        if (id === null) return null;
        return { rest: { ...rule, condition: rest }, frame: { ...rule, id, condition: frame } };
      };
      const splitFrames = (rule, taken) => {
        const part = framePart(rule);
        if (part && part.rest && taken && taken.has(part.frame.id)) return [rule];
        return part ? [part.rest, part.frame].filter(Boolean) : [rule];
      };
      const rawGet = {}, rawUpdate = {};
      for (const [get, name] of [["getSessionRules", "updateSessionRules"], ["getDynamicRules", "updateDynamicRules"]]) {
        if (!dnr || typeof dnr[get] !== "function") continue;
        const original = dnr[get].bind(dnr);
        rawGet[name] = () => Promise.resolve(original()).then((r) => r || []);
        put(dnr, get, (filter, callback) => {
          if (typeof filter === "function") { callback = filter; filter = undefined; }
          const p = rawGet[name]().then((all) => {
            const present = new Set(all.map((r) => r.id));
            const own = all.filter((r) => madeFrom(r.id, present) === null);
            const ids = filter && Array.isArray(filter.ruleIds) ? new Set(filter.ruleIds) : null;
            return ids ? own.filter((r) => ids.has(r.id)) : own;
          });
          if (typeof callback !== "function") return p;
          p.then((r) => callback(r), (e) => withLastError(e, callback));
        });
      }
      // Rules built: WebKit compiled every one of them in the app, and what
      // it took is given back (Trim.swift).
      const built = () => { try { native("memory.rulesBuilt", []).catch(() => {}); } catch (x) {} };
      // The header rules of the rulesets its manifest declares, the ones
      // enabled now. The extension's own rules apply to its own requests in
      // Chrome whether it declared them in its manifest or added them since:
      // iCloud Hide My Email's rules.json sets Origin to www.icloud.com on
      // its call to iCloud's validate, which without it was refused (421)
      // and took every iCloud session cookie with its answer, so the
      // icloud.com tab was signed out a second after signing in (#2022).
      const readStaticHeaders = () => {
        if (!dnr || !((manifest && manifest.declarative_net_request) || {}).rule_resources) return Promise.resolve();
        // A fetch waits on this: never for more than two seconds.
        const late = new Promise((resolve) => setTimeout(resolve, 2000));
        return Promise.race([late, native("dnr.staticHeaderRules", []).then((sets) => {
          if (!sets || !Object.keys(sets).length) return;
          return Promise.resolve(typeof dnr.getEnabledRulesets === "function" ? dnr.getEnabledRulesets() : Object.keys(sets)).then((enabled) => {
            for (const key of [...headerRules.keys()]) if (key.startsWith("static:")) headerRules.delete(key);
            for (const set of enabled || []) {
              for (const rule of sets[set] || []) {
                if (headerRules.size >= 500) break;
                headerRules.set("static:" + set + ":" + rule.id, rule);
              }
            }
          });
        }).catch(() => {})]);
      };
      staticHeadersRead = readStaticHeaders();
      if (dnr && typeof dnr.updateEnabledRulesets === "function") {
        const enable = dnr.updateEnabledRulesets.bind(dnr);
        put(dnr, "updateEnabledRulesets", (options, callback) => {
          const p = enable(options);
          p.then(built, () => {});
          p.then(() => { staticHeadersRead = readStaticHeaders(); }, () => {});
          if (typeof callback !== "function") return p;
          p.then(() => callback(), (e) => withLastError(e, callback));
        });
      }
      if (dnr) for (const name of ["updateSessionRules", "updateDynamicRules"]) {
        if (typeof dnr[name] !== "function") continue;
        const original = dnr[name].bind(dnr);
        rawUpdate[name] = original;
        put(dnr, name, (options = {}, callback) => {
          const given = options;
          const ready = (rawGet[name] ? rawGet[name]() : Promise.resolve([])).catch(() => []).then((all) => {
            const present = new Set(all.map((r) => r.id));
            if (options && Array.isArray(options.removeRuleIds)) {
              const gone = new Set(options.removeRuleIds);
              const extra = all.map((r) => r.id).filter((id) => gone.has(madeFrom(id, present)));
              if (extra.length) options = { ...options, removeRuleIds: options.removeRuleIds.concat(extra) };
            }
            if (options && Array.isArray(options.addRules)) {
              const leaving = new Set(options.removeRuleIds || []);
              const taken = new Set([...present].filter((id) => !leaving.has(id) && !leaving.has(madeFrom(id, present))));
              options.addRules.forEach((r) => r && taken.add(r.id));
              options = { ...options, addRules: options.addRules.map(mendRule).filter(Boolean).flatMap((r) => spread(name, r, taken)).flatMap((r) => splitFrames(r, taken)) };
            }
          });
          const attempt = async (opts, left) => {
            try { return await original(opts); }
            catch (e) {
              // WebKit builds one content blocker of an extension's rules,
              // and it can't hold rules for some sites beside rules for all
              // but some: Tampermonkey's rule for any .user.js link, all but
              // its own sites, kept every other rule from loading. The
              // all-but rules are left out, as a refused rule is.
              if (/Unable to load declarativeNetRequest rules/.test(String(e && e.message)) && Array.isArray(opts.addRules) && left > 0) {
                const excluding = (r) => { const c = r && r.condition; return !!(c && (c.excludedRequestDomains || c.excludedInitiatorDomains || c.excludedDomains)); };
                const narrowing = (r) => { const c = r && r.condition; return !!(c && (c.requestDomains || c.initiatorDomains || c.domains)); };
                // Nor a pattern for all but some sites beside any other rule:
                // Tampermonkey's site rules name their host in the pattern
                // and come without their list now (pinToSite), and its rule
                // for any .user.js link still took them all down (#1975).
                const regexExcluding = (r) => excluding(r) && typeof r.condition.regexFilter === "string";
                const away = opts.addRules.some(excluding) && opts.addRules.some(narrowing) ? excluding
                  : opts.addRules.some(regexExcluding) ? regexExcluding : null;
                if (away) {
                  for (const rule of opts.addRules.filter(away)) {
                    const kind = rule && rule.action && rule.action.type || "?";
                    try { native("debug.error", ["declarativeNetRequest: " + kind + " rule " + (rule && rule.id) + " left out: it excludes sites, and WebKit couldn't load it beside the other rules"]).catch(() => {}); } catch (x) {}
                  }
                  return attempt({ ...opts, addRules: opts.addRules.filter((r) => !away(r)) }, left - 1);
                }
              }
              const at = /rule at index (\d+)/.exec(String(e && e.message));
              if (!at || !Array.isArray(opts.addRules) || left <= 0) throw e;
              const index = Number(at[1]);
              const rule = opts.addRules[index];
              // A header WebKit has no name for (VOT's x-client-data): only
              // that header is left out of the rule, the rest of it stays.
              // The browser still applies the whole rule to the extension's
              // own fetches it sends (see headerRules).
              const unknown = /The header `([^`]+)` is not recognized/.exec(String(e && e.message));
              if (unknown && rule && rule.action && rule.action.type === "modifyHeaders") {
                const name = unknown[1].toLowerCase();
                const keep = (list) => Array.isArray(list) ? list.filter((h) => !h || String(h.header).toLowerCase() !== name) : list;
                const action = { ...rule.action, requestHeaders: keep(rule.action.requestHeaders), responseHeaders: keep(rule.action.responseHeaders) };
                if (!action.requestHeaders || !action.requestHeaders.length) delete action.requestHeaders;
                if (!action.responseHeaders || !action.responseHeaders.length) delete action.responseHeaders;
                try { native("debug.error", ["declarativeNetRequest: header " + unknown[1] + " left out of rule " + rule.id + " — WebKit doesn't know it"]).catch(() => {}); } catch (x) {}
                const mended = action.requestHeaders || action.responseHeaders ? { ...rule, action } : null;
                return attempt({ ...opts, addRules: opts.addRules.flatMap((r, i) => i !== index ? [r] : mended ? [mended] : []) }, left - 1);
              }
              try { native("debug.error", ["declarativeNetRequest: rule " + (rule && rule.id) + " left out — " + e.message]).catch(() => {}); } catch (x) {}
              return attempt({ ...opts, addRules: opts.addRules.filter((_, i) => i !== index) }, left - 1);
            }
          };
          const p = ready.then(() => attempt(options, 100));
          p.then(built, () => {});
          // Its request-header rules, as it wrote them, for its own fetches
          // the browser sends (see headerRules) — with its allow rules, which
          // outrank them by priority — once WebKit has the update. Only
          // rules WebKit kept: one it dropped whole doesn't apply anywhere.
          p.then(() => (rawGet[name] ? rawGet[name]() : Promise.resolve([]))).then((all) => {
            const present = new Set(all.map((r) => r.id));
            const kept = (id) => present.has(id) || all.some((r) => madeFrom(r.id, present) === id);
            for (const id of (given && given.removeRuleIds) || []) headerRules.delete(name + ":" + id);
            for (const rule of (given && given.addRules) || []) {
              const type = rule && rule.action && rule.action.type;
              if (!(type === "modifyHeaders" && Array.isArray(rule.action.requestHeaders)) && type !== "allow") continue;
              if (!kept(rule.id)) continue;
              const regex = rule.condition && rule.condition.regexFilter;
              if (typeof regex === "string" && (regex.length > 2048 || /\\[1-9]|\\k<|\(\?<?[=!]/.test(regex))) {
                try { native("debug.error", ["declarativeNetRequest: rule " + rule.id + " isn't applied to requests the browser sends — its regexFilter is one Chrome wouldn't take"]).catch(() => {}); } catch (x) {}
                continue;
              }
              if (headerRules.size >= 500 && !headerRules.has(name + ":" + rule.id)) {
                if (!headerRules.full) {
                  headerRules.full = true;
                  try { native("debug.error", ["declarativeNetRequest: header rules beyond 500 aren't applied to requests the browser sends"]).catch(() => {}); } catch (x) {}
                }
                continue;
              }
              try { headerRules.set(name + ":" + rule.id, JSON.parse(JSON.stringify(rule))); } catch (e) {}
            }
          }).catch(() => {});
          // In a test run, an update that still fails is said, not only
          // handed back to an extension that may drop it.
          if (__SEARCH_VERBOSE__) p.catch((e) => { try { native("debug.error", ["declarativeNetRequest: " + name + " failed — " + (e && e.message)]).catch(() => {}); } catch (x) {} });
          if (typeof callback !== "function") return p;
          p.then(() => callback(), (e) => withLastError(e, callback));
        });
      }
      // The rules already in place when the worker starts again: WebKit's
      // copy, which is all there is of them now.
      if (dnr) for (const name of ["updateSessionRules", "updateDynamicRules"]) {
        if (!rawGet[name]) continue;
        rawGet[name]().then((all) => {
          // Rules stored before their frame part was split off (idea 712):
          // split now. A split rule no longer names frames, so this happens once.
          const present = new Set((all || []).map((r) => r.id));
          const stale = (all || []).filter((r) => madeFrom(r.id, present) === null && framePart(r));
          if (stale.length && rawUpdate[name]) {
            Promise.resolve(rawUpdate[name]({ removeRuleIds: stale.map((r) => r.id), addRules: stale.flatMap((r) => splitFrames(r, present)) }))
              .then(built, (e) => { if (__SEARCH_VERBOSE__) try { native("debug.error", ["declarativeNetRequest: frame rules not split — " + (e && e.message)]).catch(() => {}); } catch (x) {} });
          }
          for (const rule of all || []) {
            const key = name + ":" + rule.id;
            const type = rule && rule.action && rule.action.type;
            if (((type === "modifyHeaders" && Array.isArray(rule.action.requestHeaders)) || type === "allow")
                && !headerRules.has(key) && headerRules.size < 500) headerRules.set(key, rule);
          }
        }, () => {});
      }

      // Session rules, kept. WebKit compiles every rule an extension has,
      // its lists, its dynamic rules and its session rules, into one content
      // blocker, and compiles all of it again whenever any of them changes;
      // while it does, a page opened in a new tab has no rules at all. Session
      // rules are gone at each launch, so an extension that sets its own again
      // at startup (uBOL's strict blocking, 900-odd of them) had WebKit compile
      // everything again on every launch: 4 to 5 s in which new tabs weren't
      // blocked. So they are kept as dynamic rules, which WebKit's compiled
      // copy carries from one launch to the next, in ids of their own, hidden
      // from getDynamicRules: session rule `id` becomes keptBase + id * 32 + k,
      // k counting the rules a regex is split into (see expandRegex), 0 for
      // one that isn't. At launch they read as gone, as Chrome's do; the set
      // given again is compared with what is kept, and only a difference
      // reaches WebKit, so the same set costs nothing. Kept ones not given
      // again within `keptGrace` seconds of loading are taken away, by the
      // background's timer, or by the background Search starts for it a few
      // seconds later if that timer never ran. Whether this launch's set has
      // been given is Search's to remember for as long as it runs, and
      // whether any are kept from one launch to the next (dnr.session). Only
      // an extension with a background keeps any, since only one can take
      // them away. WebKit holds 29,999 dynamic rules and 29,999 session ones,
      // each apart, whatever MAX_NUMBER_OF_DYNAMIC_AND_SESSION_RULES says, so
      // kept rules take room the extension's own dynamic rules may want; they
      // give way (see updateDynamicRules below). A rule with an id too large
      // for the range, or a set WebKit won't take as dynamic rules, goes the
      // plain way.
      const keptGrace = 30, keptStride = 32;
      const plainUpdateSession = dnr && dnr.updateSessionRules, plainGetSession = dnr && dnr.getSessionRules;
      const plainUpdateDynamic = dnr && dnr.updateDynamicRules, plainGetDynamic = dnr && dnr.getDynamicRules;
      if (hasWorker && [plainUpdateSession, plainGetSession, plainUpdateDynamic, plainGetDynamic].every((f) => typeof f === "function") && rawGet.updateDynamicRules) {
        const isKept = (id) => Number.isInteger(id) && id >= keptBase && id < keptBase + keptSpan;
        const sessionIdOf = (id) => Math.floor((id - keptBase) / keptStride);
        const keepable = (rule) => !!rule && Number.isInteger(rule.id) && rule.id >= 1 && rule.id < keptSpan / keptStride;
        // A session rule as it is kept: mended, and split where its regex
        // has what WebKit refuses. [] for one that can't be split, which
        // WebKit would refuse whole; it is left out, as the plain way does.
        const asKept = (rule) => {
          const r = mendRule(rule);
          if (!r) return [];
          const c = r.condition, pattern = c && c.regexFilter;
          // A redirect's \1 counts groups, which a split keeps unless one
          // sits inside a choice: such a rule is kept whole, as spread
          // leaves it, for WebKit to take or refuse.
          const substitution = r.action && r.action.redirect && r.action.redirect.regexSubstitution;
          const counts = typeof substitution === "string" && /\\[1-9]/.test(substitution);
          const split = typeof pattern === "string" && /\||\(\?:|\{\d/.test(pattern) ? expandRegex(pattern) : [pattern];
          const patterns = counts && (!split || split.groupsInChoices) ? [pattern] : split;
          const one = patterns && numbered(r, patterns);
          if (!one || !patterns.length || patterns.length > keptStride) {
            try { native("debug.error", ["declarativeNetRequest: session rule " + r.id + " left out — its regex can't be split into ones WebKit takes"]).catch(() => {}); } catch (x) {}
            return [];
          }
          return patterns.map((regexFilter, k) => ({ ...one, id: keptBase + r.id * keptStride + k,
            ...(regexFilter === undefined ? {} : { condition: { ...c, regexFilter } }) }));
        };
        const canonical = (v) => Array.isArray(v) ? v.map(canonical) : v && typeof v === "object"
          ? Object.fromEntries(Object.keys(v).sort().filter((k) => v[k] !== undefined).map((k) => [k, canonical(v[k])])) : v;
        const alike = (a, b) => JSON.stringify(canonical(a)) === JSON.stringify(canonical(b));
        // What is kept, by kept id, as WebKit hands it back (unchanged: it
        // gives rules back exactly as they were given).
        const keptNow = () => rawGet.updateDynamicRules().then((all) => new Map(all.filter((r) => isKept(r.id)).map((r) => [r.id, r])));
        // Each session rule as the extension sees it: the first of its pieces.
        const asSession = (have) => [...have.values()].filter((r) => (r.id - keptBase) % keptStride === 0).map((r) => ({ ...r, id: sessionIdOf(r.id) }));
        // Search unreachable: taken as given, so nothing kept is held back.
        const session = () => native("dnr.session", ["state"]).catch(() => ({ given: true, age: 0, spilled: false }));
        // Whether any are kept is said too: Search takes away at its next
        // launch what isn't given again, should this worker not be running.
        const given = (kept) => native("dnr.session", ["given", kept]).catch(() => {});
        const kept = (any) => native("dnr.session", ["kept", any]).catch(() => {});
        let queue = Promise.resolve();
        const inTurn = (f) => { const p = queue.then(f); queue = p.catch(() => {}); return p; };
        // The rules the extension means to have kept, by kept id; WebKit is
        // told only where they differ from what is kept already.
        const settle = async (want, have) => {
          const remove = [...have.keys()].filter((id) => !want.has(id) || !alike(have.get(id), want.get(id)));
          const add = [...want.values()].filter((r) => !have.has(r.id) || !alike(have.get(r.id), r));
          if (remove.length || add.length) await plainUpdateDynamic({ removeRuleIds: remove, addRules: add });
          await given(want.size > 0);
        };
        const dropKept = async (ids) => {
          const have = await keptNow(), drop = [...have.keys()].filter((id) => ids.has(sessionIdOf(id)));
          if (drop.length) await plainUpdateDynamic({ removeRuleIds: drop });
          await kept(have.size > drop.length);
        };
        const dropPlain = async (ids) => {
          const drop = (await plainGetSession()).filter((r) => ids.has(r.id)).map((r) => r.id);
          if (drop.length) await plainUpdateSession({ removeRuleIds: drop });
        };
        put(dnr, "getSessionRules", (filter, callback) => {
          if (typeof filter === "function") { callback = filter; filter = undefined; }
          const p = inTurn(async () => {
            const plain = await plainGetSession(filter);
            if (!(await session()).given) return plain;
            const ids = filter && Array.isArray(filter.ruleIds) ? new Set(filter.ruleIds) : null;
            return asSession(await keptNow()).filter((r) => !ids || ids.has(r.id)).concat(plain);
          });
          if (typeof callback !== "function") return p;
          p.then((r) => callback(r), (e) => withLastError(e, callback));
        });
        put(dnr, "updateSessionRules", (options = {}, callback) => {
          const p = inTurn(async () => {
            const adds = Array.isArray(options && options.addRules) ? options.addRules : [];
            const removes = Array.isArray(options && options.removeRuleIds) ? options.removeRuleIds : [];
            const { given: settled, spilled } = await session();
            if (spilled) return plainUpdateSession(options);
            // Only taking rules away, before this launch's set is given: the
            // extension clearing what it believes is left (AdGuard removes
            // its stealth rules one by one at each start), when its session
            // is empty as far as it knows. That isn't the set: what is kept
            // stays until it comes, or keptGrace runs out. Taken as the set,
            // it emptied what was kept, and the set given a moment later put
            // it all back: two full compiles of every rule, ~20 s of CPU
            // after each launch with AdGuard (idea 1030).
            if (!settled && !adds.length) return dropPlain(new Set(removes));
            const keeping = adds.filter(keepable), plainAdds = adds.filter((r) => !keepable(r));
            const have = await keptNow();
            // Before this launch's set is given, what is kept is last launch's:
            // the extension believes its session empty, and so it starts.
            const want = new Map(settled ? have : []);
            const gone = new Set([...removes, ...adds.map((r) => r && r.id)]);
            for (const id of [...want.keys()]) if (gone.has(sessionIdOf(id))) want.delete(id);
            for (const rule of keeping) for (const piece of asKept(rule)) want.set(piece.id, piece);
            try { await settle(want, have); }
            catch (e) {
              if (settled) await dropKept(gone);
              return plainUpdateSession(options);
            }
            const plainGone = new Set([...removes, ...keeping.map((r) => r.id)]);
            await dropPlain(plainGone);
            if (plainAdds.length) await plainUpdateSession({ addRules: plainAdds });
          });
          if (typeof callback !== "function") return p;
          p.then(() => callback(), (e) => withLastError(e, callback));
        });
        put(dnr, "getDynamicRules", (filter, callback) => {
          if (typeof filter === "function") { callback = filter; filter = undefined; }
          const p = Promise.resolve(plainGetDynamic(filter)).then((all) => (all || []).filter((r) => !isKept(r.id)));
          if (typeof callback !== "function") return p;
          p.then((r) => callback(r), (e) => withLastError(e, callback));
        });
        // Kept rules give way to the extension's own dynamic ones: an update
        // WebKit refuses while any are kept, as one past its limit, is tried
        // again without them. Last launch's are dropped. This launch's go
        // back to being session rules, made ones under the ids spread would
        // have given them, and none are kept again until the extension next
        // loads.
        const spill = async (have) => {
          const back = [...have.values()].map((r) => {
            const k = (r.id - keptBase) % keptStride, id = sessionIdOf(r.id);
            return { ...r, id: k ? madeBase + id * madeStride + k : id };
          });
          await plainUpdateSession({ addRules: back });
          await plainUpdateDynamic({ removeRuleIds: [...have.keys()] });
          await native("dnr.session", ["spilled"]).catch(() => {});
          await kept(false);
        };
        put(dnr, "updateDynamicRules", (options = {}, callback) => {
          const p = inTurn(async () => {
            try { return await plainUpdateDynamic(options); }
            catch (e) {
              const have = await keptNow();
              if (!have.size) throw e;
              if ((await session()).given) await spill(have);
              else await settle(new Map(), have);
              return plainUpdateDynamic(options);
            }
          });
          if (typeof callback !== "function") return p;
          p.then(() => callback(), (e) => withLastError(e, callback));
        });
        // Not given again in time: what was kept from the last launch goes.
        if (background) session().then((s) => {
          if (s.given) return;
          setTimeout(() => inTurn(async () => {
            if (!(await session()).given) await settle(new Map(), await keptNow());
          }).catch(() => {}), Math.max(0, keptGrace - (s.age || 0)) * 1000);
        });
      }

      // Context menu entries for places Search has no menu for — the old
      // toolbar button contexts are the button's menu now, and there is no
      // app launcher at all.
      for (const name of ["contextMenus", "menus"]) {
        const menus = chrome[name];
        if (!menus || typeof menus.create !== "function") continue;
        const mend = (props) => {
          if (!props || !Array.isArray(props.contexts)) return props;
          const contexts = [...new Set(props.contexts.map((c) => c === "browser_action" || c === "page_action" ? "action" : c).filter((c) => c !== "launcher"))];
          return { ...props, contexts: contexts.length ? contexts : ["page"] };
        };
        // A link pattern WebKit can't read (uBlock Origin's "abp:*", for
        // its subscribe links) fails the whole call, where Chrome takes it;
        // uBlock Origin then stopped making its menu at that entry. The
        // entry is made with the patterns WebKit reads, or not at all when
        // none are left: with none, it would show on every link.
        const readable = (made, props, callback) => {
          for (;;) {
            try { return made(props, callback); } catch (e) {
              const text = String(e && e.message || e);
              const bad = /'([^']*)' is not a valid pattern/.exec(text), key = /'(targetUrlPatterns|documentUrlPatterns)'/.exec(text);
              const list = bad && key && props && props[key[1]];
              if (!Array.isArray(list) || !list.includes(bad[1])) throw e;
              const left = list.filter((u) => u !== bad[1]);
              if (!left.length) { if (typeof callback === "function") setTimeout(callback); return props.id; }
              props = { ...props, [key[1]]: left };
            }
          }
        };
        const create = menus.create.bind(menus), update = menus.update.bind(menus);
        // A manifest can load with invalid size keys that would make WebKit reject the entire menu action.
        // Its paths start at the extension's root; WebKit reads a menu icon's from the calling page's own folder.
        const rooted = (path) => "/" + path.trim().replace(/^\/+/, "");
        const menuIcons = () => {
          const manifest = runtime.getManifest();
          for (const source of [manifest.icons, manifest.action?.default_icon, manifest.browser_action?.default_icon]) {
            if (typeof source === "string" && source.trim()) {
              return rooted(source);
            }
            if (source && typeof source === "object" && !Array.isArray(source)) {
              const entries = Object.entries(source).filter(([size, path]) =>
                /^[1-9]\d*$/.test(size) && Number.isSafeInteger(Number(size)) && typeof path === "string" && path.trim())
                .map(([size, path]) => [size, rooted(path)]);
              if (entries.length) {
                return Object.fromEntries(entries);
              }
            }
          }
        };
        const createWithIcon = (props, callback) => {
          if (props && typeof props === "object" && props.parentId == null && props.type !== "separator" && !("icons" in props || "iconVariants" in props || "icon_variants" in props)) {
            try {
              const icons = menuIcons();
              if (icons) {
                return create({ ...props, icons }, callback);
              }
            } catch (e) {
              // If WebKit rejects the suggested icon before registration, keep the original command.
            }
          }
          return create(props, callback);
        };
        put(menus, "create", (props, callback) => readable(createWithIcon, mend(props), callback));
        put(menus, "update", (id, props, callback) => readable((p, cb) => update(id, p, cb), mend(props), callback));
      }

      // alarms.create with a callback last, as Chrome has taken since 111:
      // WebKit reads the callback as the alarm's details and refuses the
      // call, so the alarm was never set. uBlock Origin passes one to every
      // call, and none of its timers (saving its filters, updating its
      // lists) ever fired (#1208).
      if (chrome.alarms && typeof chrome.alarms.create === "function") {
        const alarms = chrome.alarms, create = alarms.create.bind(alarms);
        put(alarms, "create", (...args) => {
          const callback = args.length && typeof args[args.length - 1] === "function" ? args.pop() : null;
          // Without one, a promise, as Chrome gives in MV3: WebKit gives
          // nothing, and Claude's worker threw on create(…).catch.
          if (!callback) return Promise.resolve(create(...args)).then(() => undefined);
          let made;
          try { made = Promise.resolve(create(...args)); } catch (e) { made = Promise.reject(e); }
          made.then(() => callback(), (e) => withLastError(e, callback));
        });
      }

      // webRequest listeners with options WebKit doesn't take — blocking
      // needs a policy-installed extension in Chrome's MV3 too; extra headers
      // WebKit reports anyway — are added with the options it does take.
      // WebKit's statusLine is the reason alone, "OK"; Chrome's is the whole
      // line, "HTTP/1.1 200 OK". Neat Download Manager reads the code out of
      // it, got 0 for every response, and so never offered a video.
      const chromeLine = new WeakMap();
      const lined = (listener) => {
        if (typeof listener !== "function") return listener;
        if (!chromeLine.has(listener)) chromeLine.set(listener, function (details, ...rest) {
          if (details && typeof details.statusLine === "string" && details.statusCode && !/^HTTP\//.test(details.statusLine)) {
            details = { ...details, statusLine: ("HTTP/1.1 " + details.statusCode + " " + details.statusLine).trim() };
          }
          return listener.call(this, details, ...rest);
        });
        return chromeLine.get(listener);
      };
      // WebKit tells onCompleted of a page reached through a redirect by
      // the address it started from, so a listener waiting for where it
      // ends hears nothing. OneNote Web Clipper opens its sign-in in a
      // window of its own and listens, for that window, for its return to
      // onenote.com/webclipper/auth, to close it and fetch the account: the
      // sign-in comes back there through redirects, the window stayed on
      // OneNote, the clipper waited, and every clip asked to sign in again
      // (idea 1485). A listener held to a window or a tab is also told of
      // the pages its tabs finish loading (tabs.onUpdated, "complete"), at
      // the address they ended on: main frames only, held to its filter,
      // only for a site the extension has been granted, and once for a
      // page WebKit tells of too. tabs.onUpdated is heard only in a worker
      // whose code mentions it (see the end of the script), as OneNote's does.
      const viaTabs = new Map();
      // onCompleted's own wrapper, apart from chromeLine's: a function also
      // added to other events keeps its wrapper there.
      const completedLine = new WeakMap();
      const watchTabs = (listener, filter, spec) => {
        const tabs = chrome.tabs, heard = lined(listener);
        if (typeof listener !== "function" || viaTabs.has(listener) || !filter || !Array.isArray(filter.urls)
            || (filter.windowId === undefined && filter.tabId === undefined)
            || (Array.isArray(filter.types) && !filter.types.includes("main_frame"))
            || !tabs || !tabs.onUpdated || typeof tabs.onUpdated.addListener !== "function") return heard;
        const told = new Set();
        const tell = (key) => {
          if (told.has(key)) return false;
          told.add(key);
          setTimeout(() => told.delete(key), 10000);
          return true;
        };
        const native = function (details, ...rest) {
          if (details && details.type === "main_frame" && !tell(details.tabId + " " + details.url)) return;
          return heard.call(this, details, ...rest);
        };
        completedLine.set(listener, native);
        const onTab = (tabId, change, tab) => {
          if (!change || change.status !== "complete" || !tab || typeof tab.url !== "string") return;
          if (filter.tabId !== undefined && filter.tabId !== tabId) return;
          if (filter.windowId !== undefined && filter.windowId !== tab.windowId) return;
          let url;
          try { url = new URL(tab.url); } catch (e) { return; }
          if (!filter.urls.some((p) => patternMatches(p, url))) return;
          const granted = chrome.permissions && typeof chrome.permissions.contains === "function"
            ? chrome.permissions.contains({ origins: [url.origin + "/*"] }) : false;
          // After WebKit's own word for the same page, which then goes alone.
          setTimeout(() => Promise.resolve(granted).then((yes) => {
            if (!yes || viaTabs.get(listener) !== onTab || !tell(tabId + " " + tab.url)) return;
            const details = { requestId: "tab-" + tabId + "-" + Date.now(), url: tab.url, method: "GET", frameId: 0, parentFrameId: -1,
                              tabId, windowId: tab.windowId, type: "main_frame", timeStamp: Date.now(), fromCache: false };
            if (Array.isArray(spec) && spec.includes("responseHeaders")) details.responseHeaders = [];
            listener(details);
          }, () => {}), 250);
        };
        viaTabs.set(listener, onTab);
        try { tabs.onUpdated.addListener(onTab); } catch (e) { viaTabs.delete(listener); }
        return native;
      };
      const unwatchTabs = (listener) => {
        const onTab = viaTabs.get(listener);
        if (!onTab) return;
        viaTabs.delete(listener);
        try { chrome.tabs.onUpdated.removeListener(onTab); } catch (e) {}
      };
      if (chrome.webRequest) for (const key of Object.keys(chrome.webRequest)) {
        const target = chrome.webRequest[key];
        if (!/^on[A-Z]/.test(key) || !target || typeof target.addListener !== "function") continue;
        const add = target.addListener.bind(target);
        const own = ownRequests[key];
        if (typeof target.removeListener === "function") {
          const remove = target.removeListener.bind(target);
          put(target, "removeListener", (listener) => {
            if (own) for (let i = own.length - 1; i >= 0; i--) if (own[i].listener === listener) own.splice(i, 1);
            const wrapped = (key === "onCompleted" && completedLine.get(listener)) || chromeLine.get(listener) || listener;
            if (key === "onCompleted") { unwatchTabs(listener); completedLine.delete(listener); }
            return remove(wrapped);
          });
        }
        if (typeof target.hasListener === "function") {
          const has = target.hasListener.bind(target);
          put(target, "hasListener", (listener) => has((key === "onCompleted" && completedLine.get(listener)) || chromeLine.get(listener) || listener));
        }
        put(target, "addListener", (listener, filter, spec) => {
          // WebKit can't read ws:// and wss:// patterns, and refuses the
          // whole listener over one; Chrome watches sockets too. The
          // listener is kept for everything else.
          if (filter && Array.isArray(filter.urls)) {
            const urls = filter.urls.filter((u) => !/^wss?:/i.test(u));
            if (!urls.length) return;
            filter = { ...filter, urls };
          }
          // Nor "webtransport" or "webbundle", which Chrome's ResourceType
          // lists and WebKit refuses the whole listener over. AdBlock asks
          // for every type in that list, so its worker stopped at startup and
          // nothing was blocked. The listener is kept for the types WebKit has.
          if (filter && Array.isArray(filter.types)) {
            const types = filter.types.filter((t) => t !== "webtransport" && t !== "webbundle");
            if (!types.length) return;
            filter = { ...filter, types };
          }
          // Added after a worker's startup, WebKit refuses it; Chrome takes
          // it. It isn't heard, but neither does it stop the code that added
          // it — a listener for every request can't join the late list
          // (it would wake the worker for all of them).
          const late = (e) => { if (!/startup/i.test(String(e && e.message))) throw e; };
          // Kept for the extension's own fetches too (ownRequests), added
          // late or not: the worker is awake when it fetches.
          if (own && typeof listener === "function" && !own.some((e) => e.listener === listener)) {
            own.push({ listener, filter, spec: Array.isArray(spec) ? spec.slice() : [] });
          }
          const heard = key === "onCompleted" ? watchTabs(listener, filter, spec) : lined(listener);
          try {
            if (!Array.isArray(spec)) return add(heard, filter);
            const kept = spec.filter((s) => s === "requestHeaders" || s === "responseHeaders" || s === "requestBody");
            try { return add(heard, filter, kept); } catch (e) { if (/startup/i.test(String(e && e.message))) throw e; return add(heard, filter); }
          } catch (e) {
            if (key === "onCompleted" && !/startup/i.test(String(e && e.message))) { unwatchTabs(listener); completedLine.delete(listener); }
            late(e);
          }
        });
      }

      // A file injected into a website's isolated world runs with no shim
      // before it: the guard against WebKit's localStorage crash goes first
      // (see storageGuard; Fabric's clipper reloaded every page in a loop).
      // The extension's own files still run last, so the result is theirs.
      // chrome.scripting is mended where it is first there. An extension
      // that has it only as an optional permission gets it later, from
      // permissions.request, without its worker starting again: each mend
      // goes on the namespace as soon as it shows up (see mendScripting,
      // run again once a permission is added), or Trellus, which asks for
      // it at setup, read its registrations back as WebKit holds them
      // (idea 1601).
      const scriptingMends = [];
      const scriptingMended = new WeakSet();
      const mendScripting = () => {
        let s; try { s = chrome.scripting; } catch (e) { return; }
        if (!s || typeof s !== "object" || scriptingMended.has(s)) return;
        scriptingMended.add(s);
        kept.add(s);
        // The same object from now on, as for the namespaces held at start.
        try { Object.defineProperty(chrome, "scripting", { value: s, configurable: true, writable: true, enumerable: true }); } catch (e) {}
        for (const mend of scriptingMends) { try { mend(s); } catch (e) {} }
      };
      if (!inContent) scriptingMends.push((scripting) => {
        if (typeof scripting.executeScript !== "function") return;
        const executeScript = scripting.executeScript.bind(scripting);
        // WebKit answers with an entry for each file in each frame, so the
        // guard's own entries, which carry its mark, are taken out again.
        const mark = "\#(guardMark)";
        const run = (injection) => Promise.resolve(executeScript({ ...injection, files: ["\#(guardFile)", ...injection.files] }))
          .then((results) => Array.isArray(results) ? results.filter((r) => !(r && r.result === mark)) : results);
        put(scripting, "executeScript", (...args) => {
          const injection = args[0];
          if (!injection || typeof injection !== "object" || !Array.isArray(injection.files) || !injection.files.length
              || String(injection.world || "ISOLATED").toUpperCase() === "MAIN"
              || injection.files.some((f) => String(f).replace(/^\/+/, "") === "\#(guardFile)")) {
            return executeScript(...args);
          }
          const callback = typeof args[args.length - 1] === "function" ? args.pop() : null;
          const p = repeated(injection).then((answers) => {
            if (!answers) return run(injection);
            const fresh = answers.filter((a) => !a.result.had).map((a) => a.frameId);
            const skipped = answers.filter((a) => a.result.had)
              .map((a) => a.documentId === undefined ? { frameId: a.frameId } : { frameId: a.frameId, documentId: a.documentId });
            if (!skipped.length) return run(injection);
            if (!fresh.length) return skipped;
            return run({ ...injection, target: { tabId: injection.target.tabId, frameIds: fresh } })
              .then((results) => [...(Array.isArray(results) ? results : []), ...skipped]);
          });
          if (!callback) return p;
          p.then((r) => callback(r), (e) => withLastError(e, callback));
        });
        // A worker that WebKit put to sleep and started again runs its
        // start-up code again, and an extension that injects its files into
        // every open page as it starts (Bitwarden's 1.8 MB autofill script,
        // into every frame of every tab) sends them all once more. Chrome
        // does the same, and the copy is soon gone. Here every copy goes on
        // costing memory, counted against Search, as long as the page is
        // open: a tab left open for a day held 7.6 GB of them (#2066). So for
        // the first half minute after a worker starts, a frame whose document
        // already ran the same files from this load of the extension is left
        // out. A small probe in the extension's own world of that frame
        // says, and notes the files as it answers. Not when you have just
        // used the extension (its button, its menu, its page), whose click
        // may mean to run a file again; not in the page's own (MAIN) world,
        // nor where the extension names the documents itself; and
        // never past the first half minute.
        const probe = function (key) {
          const slot = Symbol.for("search.injectedFiles");
          let seen = globalThis[slot];
          if (!seen || typeof seen.has !== "function") {
            seen = new Set();
            try { Object.defineProperty(globalThis, slot, { value: seen }); } catch (e) { return { key, had: false }; }
          }
          const had = seen.has(key);
          seen.add(key);
          return { key, had };
        };
        // The probe's answers, a frame each, or null to inject as asked.
        const repeated = async (injection) => {
          const target = injection.target;
          if (!background || Date.now() - shimStarted > 30000 || Date.now() - lastGesture < 10000) return null;
          if (!target || typeof target !== "object" || !Number.isInteger(target.tabId) || target.documentIds !== undefined) return null;
          let load;
          try { load = await native("scripting.repeat", []); } catch (e) { return null; }
          if (typeof load !== "string" || !load) return null;
          const key = load + "\n" + injection.files.map((f) => String(f).replace(/^\/+/, "")).join("\n");
          const where = { tabId: target.tabId };
          if (Array.isArray(target.frameIds)) where.frameIds = target.frameIds;
          else if (target.allFrames) where.allFrames = true;
          let answers;
          try { answers = await executeScript({ target: where, world: "ISOLATED", injectImmediately: true, func: probe, args: [key] }); }
          catch (e) { return null; }
          if (!Array.isArray(answers) || !answers.length) return null;
          return answers.every((a) => a && Number.isInteger(a.frameId) && a.result && a.result.key === key && typeof a.result.had === "boolean")
            ? answers : null;
        };
      });

      // A proxy's sign-in (ExtensionProxyAuth.swift). WebKit never asks a
      // blocking onAuthRequired listener, and a proxy an extension set goes
      // through Search's relay, which WebKit doesn't see. So the listeners
      // that asked to block are kept here, and while there are any a port
      // is open to the browser, which asks them when a proxy answers 407:
      // the answer goes back on the same port. Tailchrome waits on exactly
      // this before it lets a page through its helper.
      if (background && chrome.webRequest && runtime && typeof runtime.connectNative === "function") {
        const web = chrome.webRequest;
        let auth = web.onAuthRequired;
        if (!auth || typeof auth.addListener !== "function") {
          auth = event();
          try { put(web, "onAuthRequired", auth); } catch (e) {}
        }
        const askers = [];
        const addAuth = auth.addListener.bind(auth);
        const removeAuth = typeof auth.removeListener === "function" ? auth.removeListener.bind(auth) : () => {};
        let authPort = null;
        const respond = async (to, question, details) => {
          let url = null;
          try { url = new URL(details.url); } catch (e) {}
          let result = {};
          for (const entry of askers.slice()) {
            const filter = entry.filter || {};
            if (url && Array.isArray(filter.urls) && !filter.urls.some((p) => patternMatches(p, url))) continue;
            let got = {};
            try {
              got = await new Promise((resolve) => {
                let done = false;
                const finish = (r) => { if (!done) { done = true; resolve(r || {}); } };
                const r = entry.listener({ ...details }, entry.async ? finish : undefined);
                if (!entry.async) {
                  if (r && typeof r.then === "function") r.then(finish, () => finish({})); else finish(r);
                } else if (r && typeof r.then === "function") r.then((v) => { if (v) finish(v); }, () => {});
              });
            } catch (e) { setTimeout(() => { throw e; }); }
            if (got && (got.authCredentials || got.cancel)) { result = got; break; }
          }
          const given = result.authCredentials;
          try {
            to.postMessage({ answer: question, cancel: !!result.cancel,
              authCredentials: given ? { username: String(given.username), password: String(given.password) } : null });
          } catch (e) {}
        };
        // A port WebKit opens as a worker starts again can carry nothing
        // either way (see watching): one never heard is let go and another
        // opened, a few times running.
        let reopened = 0;
        const openAuth = () => {
          if (authPort || !askers.length) return;
          let mine;
          try { mine = runtime.connectNative("search.proxyauth"); } catch (e) { return; }
          authPort = mine;
          let answered = false, tries = 0;
          const greet = () => { try { mine.postMessage({ listen: true, worker }); } catch (e) {} };
          const again = () => {
            if (answered || authPort !== mine) return;
            if (tries++ >= 20) {
              if (reopened++ < 5) { authPort = null; try { mine.disconnect(); } catch (e) {} openAuth(); }
              return;
            }
            greet();
            setTimeout(again, 100 * Math.min(tries, 5));
          };
          mine.onMessage.addListener((m) => {
            // Its own messages, come back to it (see watching).
            if (authPort !== mine || !m || typeof m !== "object" || m.listen || m.answer !== undefined) return;
            if (m.ready) { if (!answered) greet(); return; }
            answered = true;
            reopened = 0;
            if (typeof m.ask === "string") respond(mine, m.ask, m.details || {});
          });
          mine.onDisconnect.addListener(() => {
            if (authPort !== mine) return;
            // Let go by the browser, as it lets go one it can't hear:
            // another, while there are listeners to answer for.
            authPort = null;
            setTimeout(openAuth, 200);
          });
          again();
        };
        put(auth, "addListener", (listener, filter, spec) => {
          const blocks = Array.isArray(spec) && (spec.includes("blocking") || spec.includes("asyncBlocking"));
          if (blocks && typeof listener === "function" && !askers.some((e) => e.listener === listener)) {
            askers.push({ listener, filter, async: spec.includes("asyncBlocking") });
            openAuth();
          }
          try { return addAuth(listener, filter, spec); } catch (e) {}
        });
        put(auth, "removeListener", (listener) => {
          for (let i = askers.length - 1; i >= 0; i--) if (askers[i].listener === listener) askers.splice(i, 1);
          if (!askers.length && authPort) {
            const old = authPort;
            authPort = null;
            try { old.disconnect(); } catch (e) {}
          }
          try { return removeAuth(listener); } catch (e) {}
        });
      }

      // Tabs as Chrome describes them. Every tab has a groupId, which code
      // tests before anything else: -1 when in no group, and the group's
      // number, asked of the browser, for an extension that asked for
      // "tabGroups" — only those have any use for it, so the others are
      // spared the question. With the "tabs" permission an extension sees
      // every tab's address and title, where WebKit shows them only for
      // sites it has host access to.
      if (chrome.tabs) {
        const permissions = (() => { try { return runtime.getManifest().permissions || []; } catch (e) { return []; } })();
        const seesTabs = permissions.includes("tabs"), seesGroups = permissions.includes("tabGroups");
        const isTab = (t) => t && typeof t === "object" && typeof t.id === "number";
        // A private tab reads incognito: true, as in Chrome, to an extension
        // let into private tabs; no other sees one. WebKit takes privacy from
        // a tab's window, and a window here holds both kinds, so the browser
        // is asked the first time a tab comes by: whether this extension sees
        // any private tab, then, only if it does, which of these are, by their
        // places. "Not private" is kept only from the first answer, as a
        // place can change while the second is out.
        const privacy = new Map();
        const ask = async (tabs) => {
          if (privacy.size > 1000) privacy.clear();
          try {
            if (!(await native("tabs.private", []))) { for (const t of tabs) privacy.set(t.id, false); return; }
            const known = await frames();
            const answers = await native("tabs.private", [tabs.map((t) => placeOf(t, known))]);
            tabs.forEach((t, i) => {
              if (!answers || answers[i] !== true) return;
              privacy.set(t.id, true);
              try { t.incognito = true; } catch (e) {}
            });
          } catch (e) {}
        };
        // Mends in place; a promise only when the browser has to be asked.
        // `quick`: a click's own event, which waiting for privacy would cost
        // the click, so it waits only if it has to wait anyway.
        const mend = (list, quick) => {
          const tabs = list.filter(isTab);
          for (const t of tabs) {
            if (t.groupId === undefined) try { t.groupId = -1; } catch (e) {}
            if (privacy.get(t.id)) try { t.incognito = true; } catch (e) {}
          }
          const blind = seesTabs ? tabs.filter((t) => !t.url && t.index >= 0) : [];
          const placed = seesGroups ? tabs.filter((t) => t.index >= 0) : [];
          const unsure = quick && !blind.length && !placed.length ? [] : tabs.filter((t) => t.index >= 0 && !privacy.has(t.id));
          const asked = unsure.length ? ask(unsure) : null;
          if (!blind.length && !placed.length) return asked;
          return Promise.all([asked, frames().then((known) => Promise.all([
            blind.length && native("tabs.describe", [blind.map((t) => placeOf(t, known))]).then((info) => {
              blind.forEach((t, i) => {
                const d = info && info[i];
                if (!d) return;
                try {
                  if (d.url) t.url = d.url;
                  if (d.title && !t.title) t.title = d.title;
                  if (d.favIconUrl && !t.favIconUrl) t.favIconUrl = d.favIconUrl;
                } catch (e) {}
              });
            }, () => {}),
            placed.length && native("tabs.groups", [placed.map((t) => placeOf(t, known))]).then((ids) => {
              placed.forEach((t, i) => {
                if (ids && typeof ids[i] === "number") try { t.groupId = ids[i]; } catch (e) {}
              });
            }, () => {}),
          ]))]);
        };
        // A window's tabs, when it came with them; never the window, which
        // has a numeric id too but no place in a row.
        const tabsIn = (value) => Array.isArray(value) ? value.flatMap(tabsIn)
          : value && Array.isArray(value.tabs) ? value.tabs : isTab(value) && typeof value.index === "number" ? [value] : [];
        const mendResult = (target, name) => {
          if (!target || typeof target[name] !== "function") return;
          const original = target[name].bind(target);
          put(target, name, (...args) => {
            const callback = typeof args[args.length - 1] === "function" ? args.pop() : null;
            const p = Promise.resolve(original(...args)).then(async (r) => { await mend(tabsIn(r)); return r; });
            if (!callback) return p;
            p.then((r) => callback(r), (e) => withLastError(e, callback));
          });
        };
        for (const name of ["query", "get", "getCurrent", "create", "update", "duplicate", "move", "reload"]) mendResult(chrome.tabs, name);
        // A query for a group's tabs: WebKit knows no groupId, so it is asked
        // without one and the tabs are sorted out after.
        if (seesGroups && typeof chrome.tabs.query === "function") {
          const query = chrome.tabs.query.bind(chrome.tabs);
          put(chrome.tabs, "query", (info, callback) => {
            if (typeof info === "function") { callback = info; info = {}; }
            const wanted = info && info.groupId;
            let p;
            if (wanted === undefined) p = query(info || {});
            else {
              const rest = Object.assign({}, info);
              delete rest.groupId;
              p = Promise.resolve(query(rest)).then((tabs) => tabs.filter((t) => t.groupId === wanted));
            }
            if (typeof callback !== "function") return p;
            p.then((r) => callback(r), (e) => withLastError(e, callback));
          });
        }
        // A group's window, by WebKit's number for it, which the browser
        // can't know: read from a tab in the group. Claude in Chrome opens
        // its next tab with tabs.create({ windowId }) from tabGroups.get,
        // and the stand-in number the browser gave was "Window not found"
        // (#2256). One query for every group asked about at once.
        if (seesGroups && chrome.tabGroups && typeof chrome.tabs.query === "function") {
          const placeGroups = async (groups) => {
            const list = groups.filter((g) => g && typeof g === "object" && typeof g.id === "number");
            if (!list.length) return;
            // Only ever an addition: the group comes back as the browser
            // gave it if the tabs can't be had.
            let tabs;
            try { tabs = await chrome.tabs.query({}); } catch (e) { return; }
            if (!Array.isArray(tabs)) return;
            const windowOf = new Map();
            for (const t of tabs) {
              if (isTab(t) && typeof t.groupId === "number" && t.groupId !== -1 && typeof t.windowId === "number"
                  && !windowOf.has(t.groupId)) windowOf.set(t.groupId, t.windowId);
            }
            for (const g of list) if (windowOf.has(g.id)) try { g.windowId = windowOf.get(g.id); } catch (e) {}
          };
          for (const name of ["get", "query", "update"]) {
            if (typeof chrome.tabGroups[name] !== "function") continue;
            const original = chrome.tabGroups[name].bind(chrome.tabGroups);
            put(chrome.tabGroups, name, (...args) => {
              const callback = typeof args[args.length - 1] === "function" ? args.pop() : null;
              const p = Promise.resolve(original(...args)).then(async (r) => {
                await placeGroups(Array.isArray(r) ? r : [r]);
                return r;
              });
              if (!callback) return p;
              p.then((r) => callback(r), (e) => withLastError(e, callback));
            });
          }
        }
        for (const name of ["get", "getAll", "getCurrent", "getLastFocused", "create"]) mendResult(chrome.windows, name);
        // A new window in Chrome holds only the tabs it was made with. Here
        // it holds the space's pins too, and they come first in its row, so
        // the tabs it was made with are put first in the answer, their
        // indexes left true: an extension takes tabs[0] for the one it made
        // (Claude in Chrome groups it, and a pin can't be grouped, #872).
        // Not in a website's frame: there windows.create goes through the
        // worker (see `embedded`), and a stand-in built here on WebKit's own
        // would take that one's place and call WebKit directly, which ends
        // the website's process (Affinity Pathfinder's sign-in).
        if (!embedded && chrome.windows && typeof chrome.windows.create === "function") {
          const ns = chrome.windows;
          const create = ns.create.bind(ns);
          const ours = (...args) => {
            const callback = typeof args[args.length - 1] === "function" ? args.pop() : null;
            const p = Promise.resolve(create(...args)).then(async (w) => {
              await mend(tabsIn(w));
              if (w && Array.isArray(w.tabs)) {
                const own = w.tabs.filter((t) => !t.pinned), pins = w.tabs.filter((t) => t.pinned);
                try { w.tabs = own.concat(pins); } catch (e) {}
              }
              return w;
            });
            if (!callback) return p;
            p.then((r) => callback(r), (e) => withLastError(e, callback));
          };
          put(ns, "create", ours);
          // WebKit answers windows.create from its own object, ahead of
          // anything set on it (see the stand-in for a website's frame):
          // ours is then given through a stand-in `chrome`, WebKit's own
          // objects for everything else.
          if (ns.create !== ours) {
            const windows = new Proxy(ns, { get: (target, key) => {
              if (key === "create") return ours;
              const value = Reflect.get(target, key);
              return typeof value === "function" ? value.bind(target) : value;
            } });
            const current = root.chrome;
            try { root.chrome = new Proxy(current, { get: (target, key) => key === "windows" ? windows : Reflect.get(target, key) }); } catch (e) {}
          }
        }
        // WebKit's windows.getCurrent ignores which extension page called
        // it and returns the frontmost window. In a top-level extension page
        // opened in a tab — a popup window's page among them (Bitwarden's
        // passkey window) — find that page's current tab each time and ask
        // for its window instead. When there is no real tab, as in a toolbar
        // action popup or an offscreen page, keep WebKit's answer; workers
        // and content scripts never enter here. From #408, by lulkebit.
        if (!inContent && !embedded && typeof document !== "undefined"
            && chrome.windows && typeof chrome.windows.getCurrent === "function"
            && typeof chrome.windows.get === "function" && typeof chrome.tabs.getCurrent === "function") {
          const getCurrentWindow = chrome.windows.getCurrent.bind(chrome.windows);
          const getWindow = chrome.windows.get.bind(chrome.windows);
          const getCurrentTab = chrome.tabs.getCurrent.bind(chrome.tabs);
          put(chrome.windows, "getCurrent", (...args) => {
            const callback = typeof args[args.length - 1] === "function" ? args.pop() : null;
            const getInfo = typeof args[0] === "function" ? undefined : args[0];
            const options = getInfo === undefined ? [] : [getInfo];
            const p = Promise.resolve().then(() => getCurrentTab()).then((tab) => {
              const windowId = tab && tab.windowId;
              const hasPlace = tab && Number.isInteger(tab.index) && tab.index >= 0 && tab.index < 1e6
                && Number.isInteger(windowId) && windowId >= 0;
              return hasPlace ? getWindow(windowId, ...options) : getCurrentWindow(...options);
            }, () => getCurrentWindow(...options));
            if (!callback) return p;
            p.then((window) => callback(window), (error) => withLastError(error, callback));
          });
        }
        // Listeners given a tab: the tab is mended before they see it. An
        // event held for that holds back the ones after it, so they still
        // arrive in WebKit's order; a new tab's onActivated used to beat its
        // onCreated. A click's own event (`quick`) never waits in line.
        let held = null;
        const mendArgs = (target, positions, told, skip, quick) => {
          if (!target || typeof target.addListener !== "function") return;
          const add = target.addListener.bind(target), remove = target.removeListener.bind(target);
          const wrapped = new Map();
          put(target, "addListener", (listener, ...rest) => {
            const state = new Map();
            const w = function (...args) {
              if (skip && skip(args)) return;
              if (quick) lastGesture = Date.now();
              const run = () => { if (told) told(args, state); return listener.apply(this, args); };
              const pending = mend(positions.map((i) => args[i]), quick);
              if (!pending && (quick || !held)) return run();
              const turn = Promise.all([quick ? null : held, pending]).then(run).catch((e) => { setTimeout(() => { throw e; }); });
              if (quick) return;
              held = turn;
              turn.then(() => { if (held === turn) held = null; });
            };
            wrapped.set(listener, w);
            return add(w, ...rest);
          });
          put(target, "removeListener", (listener) => { const w = wrapped.get(listener); wrapped.delete(listener); return remove(w || listener); });
          put(target, "hasListener", (listener) => wrapped.has(listener));
        };
        // An offscreen document is a tab to WebKit, so that its frames'
        // content scripts can name it, but in no window: the extension
        // never hears of it coming or going, as in Chrome (#192).
        mendArgs(chrome.tabs.onCreated, [0], null, (args) => isTab(args[0]) && args[0].windowId === -1);
        mendArgs(chrome.tabs.onRemoved, [], null, (args) => !!args[1] && args[1].windowId === -1);
        // What changed, in onUpdated's changeInfo. Without host access
        // WebKit blanks url and title there ("") and leaves favIconUrl out,
        // and a tab manager, or an extension watching its sign-in tab, reads
        // them there. A blanked one is filled from the tab; one left out is
        // added when it differs from what this listener last saw of the tab.
        const told = seesTabs ? (args, state) => {
          const info = args[1], tab = args[2];
          if (!info || typeof info !== "object" || !isTab(tab) || !tab.url) return;
          const before = state.get(tab.id);
          const fill = (key, changed) => {
            const value = tab[key];
            if (value && (info[key] === "" || (info[key] === undefined && changed))) try { info[key] = value; } catch (e) {}
          };
          fill("url", before ? before.url !== tab.url : info.status === "loading");
          fill("title", !!before && before.title !== tab.title);
          fill("favIconUrl", !!before && before.favIconUrl !== tab.favIconUrl);
          state.set(tab.id, { url: tab.url, title: tab.title, favIconUrl: tab.favIconUrl });
        } : null;
        mendArgs(chrome.tabs.onUpdated, [2], told);
        // Given no tab, but in line behind the ones that are.
        for (const name of ["onActivated", "onHighlighted", "onMoved", "onAttached", "onDetached", "onReplaced"]) mendArgs(chrome.tabs[name], []);
        mendArgs(chrome.action && chrome.action.onClicked, [0], null, null, true);
        mendArgs(chrome.contextMenus && chrome.contextMenus.onClicked, [1], null, null, true);
        mendArgs(chrome.menus && chrome.menus.onClicked, [1], null, null, true);
        mendArgs(chrome.commands && chrome.commands.onCommand, [1], null, null, true);
      }

      // WebKit posts cookie changes from a worker with no cookie on some
      // notifications. Chrome never does: every onChanged event has a
      // cookie and a cause. GPTZero reads event.cookie at the top of its
      // listener, and an empty one stopped its worker. A valid change is
      // passed on untouched; an incomplete notification is not Chrome's
      // event and is ignored rather than handed to listeners that assume it.
      if (chrome.cookies && chrome.cookies.onChanged && typeof chrome.cookies.onChanged.addListener === "function") {
        const changed = chrome.cookies.onChanged;
        const add = changed.addListener.bind(changed), remove = changed.removeListener.bind(changed);
        const has = changed.hasListener.bind(changed), wrapped = new WeakMap();
        put(changed, "addListener", (listener, ...rest) => {
          if (typeof listener !== "function") return add(listener, ...rest);
          let filtered = wrapped.get(listener);
          if (!filtered) {
            filtered = function (change, ...args) {
              if (!change || typeof change !== "object" || !change.cookie || typeof change.cookie !== "object") return;
              return listener.apply(this, [change, ...args]);
            };
          }
          // Chrome keeps one registration per listener, however often the
          // extension adds it. The same wrapper is what WebKit hears; keep it
          // only once WebKit has taken it, so a refused add can be tried again.
          if (!has(filtered)) {
            add(filtered, ...rest);
            wrapped.set(listener, filtered);
          }
        });
        put(changed, "removeListener", (listener) => remove(wrapped.get(listener) || listener));
        put(changed, "hasListener", (listener) => has(wrapped.get(listener) || listener));
      }

      // Permissions. WebKit knows its own and throws on any other name,
      // where Chrome answers false. The ones Search answers itself are
      // Search's to grant: those a manifest names are granted, optional
      // ones are asked for.
      if (chrome.permissions) {
        const webkit = new Set(["activeTab", "alarms", "clipboardWrite", "contextMenus", "cookies", "declarativeNetRequest",
          "declarativeNetRequestFeedback", "declarativeNetRequestWithHostAccess", "menus", "nativeMessaging", "scripting",
          "storage", "tabs", "unlimitedStorage", "webNavigation", "webRequest"]);
        const ours = new Set(["bookmarks", "history", "downloads", "downloads.open", "downloads.shelf", "downloads.ui",
          "tabGroups", "sidePanel", "offscreen", "notifications", "tts", "fontSettings", "management", "identity",
          "identity.email", "idle", "power", "privacy", "browsingData", "sessions", "topSites", "search", "system.cpu",
          "system.memory", "system.storage", "system.display", "readingList", "contentSettings", "proxy", "favicon",
          "clipboardRead", "geolocation", "userScripts"]);
        const manifest = (() => { try { return runtime.getManifest() || {}; } catch (e) { return {}; } })();
        const declared = new Set(manifest.permissions || []);
        // A permission the manifest names that neither WebKit nor Search
        // knows (pageCapture…) used to fail the whole request with no
        // question asked. Chrome would grant it with the rest, so it is
        // left out of the question instead; only names the manifest never
        // gave still make the request fail, as in Chrome.
        // contains() then says yes for such a name, which isn't there to
        // have: enough for Figma, which only checks before going on.
        const named = new Set([...(manifest.permissions || []), ...(manifest.optional_permissions || [])]);
        const split = (list = []) => ({
          theirs: list.filter((p) => webkit.has(p)), mine: list.filter((p) => ours.has(p)),
          unknown: list.filter((p) => !webkit.has(p) && !ours.has(p) && !named.has(p)),
        });
        const p = chrome.permissions;
        const contains = p.contains.bind(p), request = p.request.bind(p), getAll = p.getAll.bind(p), remove = p.remove.bind(p);
        const granted = () => native("permissions.granted", []).then((list) => new Set([...declared, ...(list || [])]));
        const withCb = (f) => (arg, callback) => {
          const pr = f(arg || {});
          if (typeof callback !== "function") return pr;
          pr.then((v) => callback(v), (e) => withLastError(e, callback));
        };
        // Extension pages are never an extension's to reach, as in Chrome,
        // where such a pattern isn't even valid (see
        // Extensions.reachesExtensions): never held, never asked for. Nor
        // files, as in Chrome with file access left off (Extensions.reachesFiles).
        const extensionPages = (origins) => origins.some((o) => /^((chrome|webkit)-extension|file):/i.test(String(o)));
        // <all_urls> is reached as *://*/* once given (see Extensions.fence).
        const websites = (origins) => origins.map((o) => (o === "<all_urls>" ? "*://*/*" : o));
        // ftp:, ws: and wss: patterns, valid in Chrome, make WebKit throw
        // the whole request away: Proton VPN's Next, which asks for them
        // beside every website, closed its popup and led nowhere. Named by
        // the manifest, they are left out of the question, as a permission
        // nobody knows is: nothing is given for them, a site's sockets
        // going with its http(s) pattern. Never named, the answer is no.
        const otherScheme = (o) => /^(ftp|wss?):/i.test(String(o));
        const schemesNamed = new Set([...(manifest.host_permissions || []), ...(manifest.optional_host_permissions || []),
          ...named].filter(otherScheme).map((o) => String(o).toLowerCase().split(":")[0]));
        const unnamedScheme = (origins) => origins.some((o) => otherScheme(o) && !schemesNamed.has(String(o).toLowerCase().split(":")[0]));
        const asked = (origins) => origins.filter((o) => !otherScheme(o));
        put(p, "contains", withCb(async ({ permissions = [], origins = [] }) => {
          if (unnamedScheme(origins)) return false;
          origins = websites(asked(origins));
          const { theirs, mine, unknown } = split(permissions);
          if (unknown.length || extensionPages(origins)) return false;
          if (mine.length) { const have = await granted(); if (!mine.every((m) => have.has(m))) return false; }
          return theirs.length || origins.length ? contains({ permissions: theirs, origins }) : true;
        }));
        put(p, "request", withCb(async ({ permissions = [], origins = [] }) => {
          if (unnamedScheme(origins)) return false;
          origins = asked(origins);
          const { theirs, mine, unknown } = split(permissions);
          if (unknown.length || extensionPages(origins)) return false;
          if (mine.length) {
            const have = await granted();
            const missing = mine.filter((m) => !have.has(m));
            if (missing.length && !(await native("permissions.request", [missing]))) return false;
          }
          if (!theirs.length && !origins.length) return true;
          // Call WebKit while the click is still active, including in an
          // extension frame embedded in a regular website.
          try {
            const allowed = await request({ permissions: theirs, origins });
            if (!allowed) return false;
            // WebKit can acknowledge an optional all-hosts request while
            // deferring approval until individual hosts are visited.
            const broad = origins.filter((o) => /^(?:https?|\*):\/\/\*\//.test(o) || o === "<all_urls>");
            if (broad.length) {
              return native("permissions.confirmAllHosts", [[], broad]);
            }
            return true;
          } catch (e) {
            if (!/user gesture/i.test(String(e && e.message))) throw e;
            if (await Promise.resolve(contains({ permissions: theirs, origins: websites(origins) })).catch(() => false)) return true;
            return native("permissions.afterClick", [theirs, origins]);
          }
        }));
        put(p, "getAll", (callback) => {
          const pr = (async () => {
            const [all, have] = await Promise.all([getAll(), granted()]);
            return { ...all, permissions: [...new Set([...(all.permissions || []), ...[...have].filter((m) => ours.has(m))])] };
          })();
          if (typeof callback !== "function") return pr;
          pr.then((v) => callback(v), (e) => withLastError(e, callback));
        });
        put(p, "remove", withCb(async ({ permissions = [], origins = [] }) => {
          const { theirs, mine } = split(permissions);
          if (mine.length) await native("permissions.remove", [mine]);
          // <all_urls> given back gives back what it is held as, *://*/*,
          // too (see Extensions.fence): contains() then says no to both.
          // Search takes those back itself, not WebKit, whose remove()
          // took every site <all_urls> covers with them — the ones the
          // manifest requires too, which Chrome keeps — and left the
          // content scripts running everywhere (#705). Not when the
          // manifest itself asks for every website, its content scripts
          // included: what it can't give back stays, and WebKit says so.
          const every = (o) => o === "<all_urls>" || o === "*://*/*";
          const required = new Set([...(manifest.host_permissions || []), ...(manifest.permissions || []),
            ...(manifest.content_scripts || []).flatMap((c) => c.matches || [])]);
          const always = [...required].some(every);
          const optional = [...(manifest.optional_host_permissions || []), ...(manifest.optional_permissions || [])];
          const ours = !always && optional.some(every) && origins.some(every);
          const rest = ours ? origins.filter((o) => !every(o)) : origins;
          const done = theirs.length || rest.length ? await remove({ permissions: theirs, origins: rest }) : true;
          if (done && ours) await native("permissions.removeWebsites", []);
          return done;
        }));
      }

      // chrome.userScripts — what Tampermonkey, Violentmonkey and the
      // advanced rules of the ad blockers run on — carried out through
      // WebKit's registered content scripts. The browser writes each script
      // into a file of the extension's (content scripts come from files),
      // wrapped so the globs Chrome takes are honoured and, for Chrome's
      // USER_SCRIPT world, so its messages reach onUserScriptMessage rather
      // than the extension's own onMessage. The list lives with the browser,
      // and is registered again whenever the worker starts.
      const scripting = chrome.scripting;
      // WebKit's own, before it is wrapped below: the user scripts' list
      // reads it unfiltered.
      const rawRegistered = scripting && typeof scripting.getRegisteredContentScripts === "function"
        ? scripting.getRegisteredContentScripts.bind(scripting) : null;
      // What an extension registers for a page's own world has Search's
      // passkey patch before it, as its manifest's do (see prepare): a
      // password manager keeps a reference to navigator.credentials as it
      // finds it, and falls back to that. Isolated registrations need the
      // same compatibility shim as manifest content scripts, before they
      // capture fetch or runtime methods. An update that names no world gets
      // the passkey patch too. The page's own world gets only that patch.
      scriptingMends.push((scripting) => {
        const first = (scripts, updating) => Array.isArray(scripts) ? scripts.map((s) => {
          if (!s || !Array.isArray(s.js)) return s;
          const world = String(s.world || "").toUpperCase();
          const before = world === "MAIN" ? ["search-passkeys.js"]
            : updating && !world ? ["search-passkeys.js", "search-shim-content.js"] : ["search-shim-content.js"];
          // An older Search's whole shim, named by a registration it kept,
          // gives way to the content script's part of it.
          const js = s.js.filter((file) => file !== "search-shim.js");
          return { ...s, js: [...before.filter((file) => !js.includes(file)), ...js] };
        }) : scripts;
        // Taken out, then put back as they were: React Developer Tools does
        // it at every start of its worker, and its worker starts again each
        // time WebKit lets it sleep, which every open page's port wakes. Each
        // time, WebKit sent every tab its scripts again, the content shim
        // put before each of them, and the main process kept every copy
        // while the tab stayed open: with React Developer Tools and three
        // other extensions, 18 tabs left alone grew it by up to 315 MB in ten
        // minutes. So the scripts an unregister names stay with WebKit until
        // what the extension does next in the same turn: registered again
        // there, all as they were, nothing is sent; anything else, they are
        // taken out first, as asked.
        //
        // Only in the background, and only as it starts. A popup that turns
        // its scripts off may close at once, and its timer with it: the
        // scripts would have stayed on every page. And only for that turn,
        // so a tab reloaded after they went doesn't run them again. Not
        // Search's own registrations for chrome.userScripts, whose files
        // change under the same names.
        const rawGet = typeof scripting.getRegisteredContentScripts === "function"
          ? scripting.getRegisteredContentScripts.bind(scripting) : null;
        const rawUnregister = typeof scripting.unregisterContentScripts === "function"
          ? scripting.unregisterContentScripts.bind(scripting) : null;
        // What is on its way out, and the unregister still being worked out:
        // the extension may not wait for it before its next call.
        let leaving = null, turn = null;
        const ours = (s) => s && typeof s.id === "string" && !s.id.startsWith("search-us-");
        const flush = () => {
          const ids = leaving ? [...leaving.keys()] : [];
          leaving = null;
          return ids.length ? Promise.resolve(rawUnregister({ ids })).catch(() => {}) : Promise.resolve();
        };
        const strings = (v) => Array.isArray(v) ? v.map(String) : [];
        const shape = (s) => JSON.stringify([
          strings(s.js), strings(s.css), strings(s.matches), strings(s.excludeMatches),
          !!s.allFrames, String(s.runAt || "document_idle"), String(s.world || "ISOLATED").toUpperCase(),
          !!s.matchOriginAsFallback, s.persistAcrossSessions !== false,
        ]);
        const compared = new Set(["id", "js", "css", "matches", "excludeMatches", "allFrames", "runAt", "world",
          "matchOriginAsFallback", "persistAcrossSessions"]);
        // All of them or none, as a registration is: with one that differs,
        // or that names something not compared here, WebKit gets the whole list.
        const asTheyWere = (scripts) => Array.isArray(scripts) && scripts.length > 0
          && new Set(scripts.map((s) => s && s.id)).size === scripts.length
          && scripts.every((s) => {
            const was = s && leaving && leaving.get(s.id);
            // A style's origin isn't compared: one that had another than the
            // default is registered afresh.
            return !!was && String(was.cssOrigin || "author").toLowerCase() === "author"
              && Object.keys(s).every((key) => compared.has(key)) && shape(was) === shape(s);
          });
        const answer = (promise, callback) => {
          if (typeof callback !== "function") return promise;
          promise.then((value) => callback(value), (e) => withLastError(e, callback));
        };
        for (const name of ["registerContentScripts", "updateContentScripts"]) {
          const original = scripting[name];
          if (typeof original === "function") {
            const updating = name === "updateContentScripts";
            put(scripting, name, function (scripts, ...rest) {
              if (!leaving && !turn) return original.call(scripting, first(scripts, updating), ...rest);
              const callback = typeof rest[rest.length - 1] === "function" ? rest.pop() : null;
              return answer((async () => {
                await turn;
                const list = first(scripts, updating);
                const same = !updating && asTheyWere(list);
                if (same) for (const s of list) leaving.delete(s.id);
                await flush();
                if (!same) return original.call(scripting, list, ...rest);
              })(), callback);
            });
          }
        }
        if (rawGet && rawUnregister) {
          put(scripting, "unregisterContentScripts", function (...args) {
            if (!leaving && !turn && !(background && Date.now() - shimStarted < 5000)) return rawUnregister(...args);
            const callback = typeof args[args.length - 1] === "function" ? args.pop() : null;
            const filter = args[0];
            const before = turn;
            const p = (async () => {
              await before;
              // One after another goes as WebKit has it, its answer for an id
              // already gone included.
              await flush();
              const now = (await rawGet()) || [];
              const ids = filter && Array.isArray(filter.ids) ? filter.ids.map(String) : null;
              const known = new Set(now.filter(ours).map((s) => s.id));
              if (ids && !ids.every((id) => known.has(id))) return rawUnregister(filter);
              const others = ids ? [] : now.filter((s) => s && !ours(s)).map((s) => s.id);
              if (others.length) await rawUnregister({ ids: others });
              leaving = new Map(now.filter((s) => ours(s) && (!ids || ids.includes(s.id))).map((s) => [s.id, s]));
              setTimeout(flush, 0);
            })();
            const done = p.catch(() => {}).then(() => { if (turn === done) turn = null; });
            turn = done;
            return answer(p, callback);
          });
        }
        // Read back as the extension registered it: without the files put
        // before its own, and without Search's own registrations for
        // chrome.userScripts, which Chrome doesn't list here, and with the
        // world named as Chrome names it. Trellus compares what it reads
        // with what it asked for, js list and world included, and took the
        // difference for a failed registration (idea 1601).
        if (typeof scripting.getRegisteredContentScripts === "function") {
          const raw = scripting.getRegisteredContentScripts.bind(scripting);
          const added = new Set(["search-passkeys.js", "search-shim-content.js", "search-shim.js"]);
          const bare = (list) => Array.isArray(list) ? list
            .filter((s) => !(s && typeof s.id === "string" && s.id.startsWith("search-us-")))
            .map((s) => {
              if (!s || typeof s !== "object") return s;
              const out = { ...s };
              // WebKit reads the world back in lower case; Chrome as
              // ExecutionWorld has it, "MAIN".
              if (typeof s.world === "string") out.world = s.world.toUpperCase();
              if (Array.isArray(s.js)) {
                let i = 0;
                while (i < s.js.length && added.has(s.js[i])) i++;
                out.js = s.js.slice(i);
              }
              return out;
            }) : list;
          put(scripting, "getRegisteredContentScripts", function (filter, callback) {
            if (typeof filter === "function") { callback = filter; filter = undefined; }
            const get = () => Promise.resolve(filter === undefined ? raw() : raw(filter));
            // Not what is on its way out: that goes first.
            const read = (leaving || turn ? Promise.resolve(turn).then(flush).then(get) : get()).then(bare);
            if (typeof callback !== "function") return read;
            read.then((value) => callback(value), (e) => withLastError(e, callback));
          });
        }
      });
      mendScripting();
      // Added later: mended there and then, in the worker and in every page
      // of the extension's that hears of it.
      try {
        const added = chrome.permissions && chrome.permissions.onAdded;
        if (added) (Object.getPrototypeOf(added).addListener || added.addListener).call(added, () => mendScripting());
      } catch (e) {}
      const wantsUserScripts = (() => { try { return (runtime.getManifest().permissions || []).includes("userScripts"); } catch (e) { return false; } })();
      if (!chrome.userScripts && wantsUserScripts && scripting && typeof scripting.registerContentScripts === "function") {
        const tag = "search-us-";
        const content = async (script) => ({
          id: tag + script.id,
          matches: script.matches && script.matches.length ? script.matches : ["*://*/*"],
          excludeMatches: script.excludeMatches || [],
          js: [await native("userScripts.file", [script])],
          runAt: script.runAt || "document_idle",
          allFrames: !!script.allFrames,
          world: script.world === "MAIN" ? "MAIN" : "ISOLATED",
          persistAcrossSessions: false,
        });
        const registered = async () => (await rawRegistered()).filter((s) => s.id.startsWith(tag));
        const list = () => native("userScripts.list", []).then((l) => l || []);
        const save = (l) => native("userScripts.save", [l]);
        const sync = async () => {
          const [want, have] = await Promise.all([list(), registered().then((l) => new Set(l.map((s) => s.id)))]);
          const missing = want.filter((s) => !have.has(tag + s.id));
          if (!missing.length) return;
          const scripts = await Promise.all(missing.map(content));
          // Two starts of the worker racing each other: the later one takes
          // the registration over.
          await scripting.registerContentScripts(scripts).catch(async (e) => {
            if (!/duplicate/i.test(String(e && e.message))) throw e;
            await scripting.unregisterContentScripts({ ids: scripts.map((s) => s.id) }).catch(() => {});
            await scripting.registerContentScripts(scripts);
          });
        };
        const pick = (filter, l) => filter && Array.isArray(filter.ids) ? l.filter((s) => filter.ids.includes(s.id)) : l;
        const api = {
          register: async (scripts) => {
            const l = await list();
            for (const s of scripts) if (l.some((o) => o.id === s.id)) throw new Error("Duplicate script id '" + s.id + "'");
            await scripting.registerContentScripts(await Promise.all(scripts.map(content)));
            await save([...l, ...scripts]);
          },
          update: async (scripts) => {
            const l = await list();
            const merged = scripts.map((s) => {
              const old = l.find((o) => o.id === s.id);
              if (!old) throw new Error("Script with id '" + s.id + "' does not exist");
              return { ...old, ...s };
            });
            await scripting.unregisterContentScripts({ ids: merged.map((s) => tag + s.id) }).catch(() => {});
            await scripting.registerContentScripts(await Promise.all(merged.map(content)));
            await save(l.map((o) => merged.find((m) => m.id === o.id) || o));
          },
          unregister: async (filter) => {
            const l = await list();
            const gone = pick(filter, l);
            const ids = (await registered()).map((s) => s.id).filter((id) => gone.some((g) => tag + g.id === id));
            if (ids.length) await scripting.unregisterContentScripts({ ids });
            await save(l.filter((o) => !gone.includes(o)));
          },
          getScripts: async (filter) => pick(filter, await list()),
          configureWorld: (properties) => native("userScripts.world", [properties || {}]),
          getWorldConfigurations: () => native("userScripts.worlds", []),
          resetWorldConfiguration: (worldId) => native("userScripts.world", [{ worldId, reset: true }]),
          execute: async (injection) => {
            const file = await native("userScripts.file", [{ id: "execute-" + Date.now(), js: injection.js || [], world: injection.world }]);
            return scripting.executeScript({ target: injection.target, files: [file], world: injection.world === "MAIN" ? "MAIN" : "ISOLATED",
              injectImmediately: !!injection.injectImmediately });
          },
        };
        const callbacks = Object.fromEntries(Object.entries(api).map(([k, f]) => [k, (...args) => {
          const callback = args.length && typeof args[args.length - 1] === "function" ? args.pop() : null;
          const p = f(...args);
          if (!callback) return p;
          p.then((v) => callback(v), (e) => withLastError(e, callback));
        }]));
        put2("userScripts", { ...callbacks, ExecutionWorld: { MAIN: "MAIN", USER_SCRIPT: "USER_SCRIPT" } });
        if (background) sync().catch((e) => { try { native("debug.error", ["userScripts: " + e.message]).catch(() => {}); } catch (x) {} });

        // Messages from the USER_SCRIPT world come tagged (see the file's
        // wrapper); they go to onUserScriptMessage and onUserScriptConnect.
        const onMessage = runtime.onUserScriptMessage, onConnect = runtime.onUserScriptConnect;
        root.__searchUserScriptMessage = (message, sender, respond) => {
          let keep = false;
          for (const f of [...onMessage.listeners]) {
            const r = f(message, sender, respond);
            if (r === true) keep = true;
            else if (r && typeof r.then === "function") { keep = true; r.then(respond); }
          }
          return keep;
        };
        if (runtime.onConnect && typeof runtime.onConnect.addListener === "function") {
          const marker = "search-us:";
          const add = runtime.onConnect.addListener.bind(runtime.onConnect);
          const remove = runtime.onConnect.removeListener.bind(runtime.onConnect);
          const wrapped = new Map();
          try {
            add((port) => {
              if (!String(port.name).startsWith(marker)) return;
              const view = Object.create(port, { name: { value: port.name.slice(marker.length) } });
              for (const f of [...onConnect.listeners]) f(view);
            });
          } catch (e) {}
          put(runtime.onConnect, "addListener", (listener) => {
            const w = (port) => { if (!String(port.name).startsWith(marker)) return listener(port); };
            wrapped.set(listener, w);
            return add(w);
          });
          put(runtime.onConnect, "removeListener", (listener) => { const w = wrapped.get(listener); if (w) { wrapped.delete(listener); remove(w); } });
        }
      }

      // WebKit says "install" for any load of the same version once the
      // browser has been up five seconds: a relaunch with many extensions,
      // a Reload, a worker brought back. Extensions open their welcome page
      // on "install", and did on every launch. Search says what it is (see
      // Extensions.installReason): an install once, an update for one taken
      // up again in this run, and otherwise nothing — Chrome tells a worker
      // nothing of the browser starting but onStartup.
      //
      // WebKit may also tell a fresh install as a browser start: onStartup,
      // and no onInstalled at all. It did for the first extension installed
      // in each launch, and an extension that sets itself up only on
      // "install" was never set up. So the worker asks as it starts, and a
      // fresh install hears "install" once, whatever WebKit sent or in
      // whichever order, and no "startup", as in Chrome.
      //
      // And either event may come while the worker is still importing the
      // file that listens for it (see `importing`): a worker that adds its
      // listeners in a file it imports found the event had come and gone.
      // So the shim listens from the start and holds each event until no
      // import is running; the worker's listeners hear it then.
      if (background && runtime.onInstalled && typeof runtime.onInstalled.addListener === "function") {
        const hold = (event, decide) => {
          const listeners = [], queue = [];
          let timer = null;
          const flush = () => {
            timer = null;
            if (importing) { timer = setTimeout(flush, 5); return; }
            for (const args of queue.splice(0)) {
              for (const f of [...listeners]) { try { f(...args); } catch (e) { setTimeout(() => { throw e; }); } }
            }
          };
          const tell = (args) => { queue.push(args); if (!timer) timer = setTimeout(flush); };
          try { event.addListener((...args) => { Promise.resolve(decide(...args)).then((out) => { if (out) tell(out); }); }); } catch (e) {}
          put(event, "addListener", (f) => { if (typeof f === "function" && !listeners.includes(f)) listeners.push(f); });
          put(event, "removeListener", (f) => { const i = listeners.indexOf(f); if (i >= 0) listeners.splice(i, 1); });
          put(event, "hasListener", (f) => listeners.includes(f));
          put(event, "hasListeners", () => listeners.length > 0);
          return tell;
        };
        // Asked once per worker life; undefined when the question failed.
        const asked = native("background.installReason", []).then((v) => v == null ? null : String(v), () => undefined);
        let toldInstall = false;
        const install = () => { if (toldInstall) return null; toldInstall = true; return [{ reason: "install" }]; };
        const installed = hold(runtime.onInstalled, (details) => {
          if (!details || details.reason !== "install") return [details];
          return asked.then((r) => r === "install" || r === undefined ? install()
            : r === "update" ? [{ ...details, reason: "update", previousVersion: runtime.getManifest().version }] : null);
        });
        asked.then((r) => { const out = r === "install" && install(); if (out) installed(out); });
        if (runtime.onStartup && typeof runtime.onStartup.addListener === "function") {
          hold(runtime.onStartup, (...args) => asked.then((r) => r === "install" ? null : args));
        }
      }

      // A worker may add listeners only while it starts; WebKit throws for
      // one added later, where Chrome takes it. So for every event this
      // extension's code mentions, the worker has one listener of WebKit's
      // from the start, and a late one joins the list behind it. Events it
      // never mentions still take late listeners without throwing — they
      // just aren't heard. (Request events are left alone: a listener for
      // all of them would wake the worker for every request.)
      if (background) {
        const mentioned = new Set(__SEARCH_EVENTS__);
        for (const space of Object.keys(chrome)) {
          if (space === "webRequest") continue;
          let ns; try { ns = chrome[space]; } catch (e) { continue; }
          if (!ns || typeof ns !== "object") continue;
          const names = new Set();
          for (let o = ns; o && o !== Object.prototype; o = Object.getPrototypeOf(o)) Object.getOwnPropertyNames(o).forEach((k) => names.add(k));
          for (const key of names) {
            if (!/^on[A-Z]/.test(key) || (space === "runtime" && /^onMessage/.test(key))) continue;
            let target; try { target = ns[key]; } catch (e) { continue; }
            if (!target || typeof target.addListener !== "function" || target.listeners) continue;
            const add = target.addListener.bind(target), remove = target.removeListener.bind(target);
            const late = new Set();
            if (mentioned.has(space + "." + key)) {
              try {
                add(function (...args) {
                  let answer;
                  for (const f of [...late]) { try { const r = f(...args); if (r !== undefined) answer = r; } catch (e) { setTimeout(() => { throw e; }); } }
                  return answer;
                });
              } catch (e) {}
            }
            put(target, "addListener", (listener, ...rest) => {
              try { return add(listener, ...rest); }
              catch (e) { if (/startup/i.test(String(e && e.message))) late.add(listener); else throw e; }
            });
            put(target, "removeListener", (listener) => { late.delete(listener); try { remove(listener); } catch (e) {} });
          }
        }
      }

      // What one of the extension's pages or its worker posts to another
      // before their port has opened — at once after connect, or from inside
      // onConnect — WebKit keeps until the other end takes the port, then
      // hands on once for each end's world: between two of the extension's
      // own, the same world, so twice. iCloud Passwords' popup asks its
      // worker for its state that way, and was answered twice. So between
      // the extension's own ends every message goes numbered by the end
      // that sends it, and a number already heard is let go by. A content
      // script's port, or an app's, goes as it is.
      if (runtime && typeof runtime.connect === "function" && runtime.onConnect) {
        const own = runtime.getURL("");
        const numbered = new WeakSet();
        // Set on the port itself, not with `put`, which holds what it touches
        // for good: a port is the extension's to let go. Its onMessage is held
        // by what is set here, so it isn't made afresh without it.
        const set = (target, key, value) => { try { Object.defineProperty(target, key, { value, configurable: true, writable: true }); } catch (e) {} };
        const number = (port) => {
          const event = port && port.onMessage, post = port && port.postMessage;
          if (!event || typeof event.addListener !== "function" || typeof post !== "function" || numbered.has(port)) return port;
          numbered.add(port);
          const me = Math.random().toString(36).slice(2);
          let sent = 0;
          const heard = new Map();
          const listeners = new Set();
          event.addListener.call(event, (message, ...rest) => {
            // A content script's keyed port that WebKit crossed with this one
            // (see `keyed`): not for it.
            if (message && typeof message === "object" && "__searchKey" in message) return;
            const tag = message && typeof message === "object" ? message.__searchPort : null;
            if (Array.isArray(tag)) {
              if (tag[1] <= (heard.get(tag[0]) || 0)) return;
              heard.set(tag[0], tag[1]);
              message = message.message;
            }
            // The port this was numbered on, not the one WebKit hands the
            // listener, which may be another object for the same port: Vimium
            // C keeps what it knows of a port on the port it was given in
            // onConnect, and read it back off this one ('l.s.Jl').
            for (const f of [...listeners]) { try { f(message, port, ...rest.slice(1)); } catch (e) { setTimeout(() => { throw e; }); } }
          });
          // WebKit makes a port's onMessage afresh once nothing holds it, and
          // a fresh one has none of what is set below: a listener added to it
          // later would hear the numbered wrapper. Held on the port, it stays.
          set(port, "onMessage", event);
          set(port, "postMessage", (message) => post.call(port, { __searchPort: [me, ++sent], message }));
          // Vue DevTools opens its port before it has a message callback.
          set(event, "addListener", (f) => { if (typeof f === "function") listeners.add(f); });
          set(event, "removeListener", (f) => { listeners.delete(f); });
          set(event, "hasListener", (f) => listeners.has(f));
          set(event, "hasListeners", () => listeners.size > 0);
          return port;
        };
        // Every port, the extension's own or a website's content script's:
        // its onMessage and onDisconnect listeners are handed the port its
        // end was given (by onConnect, or by connect), as in Chrome. WebKit
        // hands them another object for the same port, without what the
        // extension kept on it: Vimium C keeps its state for each tab on the
        // port onConnect gave ('port.s') and reads it back off the one its
        // listener gets, so every key a page sent its worker threw there
        // (`n.b` of undefined) and no key did anything (Sridhar, 1.0.7).
        // Only the extension's own ports were handed theirs before, through
        // `number`.
        const pinned = new WeakSet();
        const pin = (port, view) => {
          if (!port || typeof port !== "object" || pinned.has(port)) return;
          pinned.add(port);
          for (const name of ["onMessage", "onDisconnect"]) {
            const event = port[name];
            if (!event || typeof event.addListener !== "function") continue;
            const add = event.addListener, remove = event.removeListener;
            const given = new Map();
            const at = name === "onMessage" ? 1 : 0;
            set(port, name, event);
            set(event, "addListener", (f) => {
              if (typeof f !== "function") return add.call(event, f);
              if (given.has(f)) return;
              const w = (...args) => { args[at] = view; return f(...args); };
              given.set(f, w);
              add.call(event, w);
            });
            set(event, "removeListener", (f) => {
              const w = given.get(f);
              given.delete(f);
              try { remove.call(event, w || f); } catch (e) {}
            });
            set(event, "hasListener", (f) => given.has(f));
            set(event, "hasListeners", () => given.size > 0);
          }
        };
        const connect = runtime.connect;
        // Only a port to the extension itself, and never a content script's:
        // another extension would hear the numbered wrapper, not the message,
        // and a content script's port reaches the worker with the website as
        // sender, so the worker leaves it plain; numbering one end only hides
        // its messages from the extension. An empty id is the extension's
        // own, as Chrome takes it: LastPass's popup opens its state port
        // with connect("", {name}), and left plain it was handed the
        // worker's wrapper, threw, and fell back to its sign-in.
        put(runtime, "connect", (...args) => {
          const toOther = typeof args[0] === "string" && args[0] && args[0] !== runtime.id;
          let kept;
          if (inContent || toOther) kept = connect.apply(runtime, args);
          else {
            const { given, key, name } = withKey(args);
            kept = keyed(number(connect.apply(runtime, given)), key, name, true);
          }
          pin(kept, kept);
          return kept;
        });
        const onConnect = runtime.onConnect;
        const add = onConnect.addListener, remove = onConnect.removeListener, has = onConnect.hasListener;
        const wrapped = new WeakMap();
        // The worker's sender is the bare origin, with no slash after it.
        const fromOwn = (port) => !!port && !!port.sender && (String(port.sender.url) + "/").startsWith(own);
        put(onConnect, "addListener", (listener, ...rest) => {
          if (typeof listener !== "function") return add.call(onConnect, listener, ...rest);
          let w = wrapped.get(listener);
          if (!w) {
            w = (port) => {
              const given = port && port.sender, sender = untabbed(given);
              noteDocument(given);
              // The last mark: the key goes after the extension's own name, which
              // may itself hold the mark (taken from a page, say).
              const full = port ? String(port.name) : "", mark = full.lastIndexOf(keyMark);
              const name = mark < 0 ? full : full.slice(0, mark);
              if (fromOwn(port)) port = number(port);
              if (mark >= 0) port = keyed(port, full.slice(mark + keyMark.length), name);
              // WebKit makes a port's sender afresh at each look, over
              // anything set on the port: the port is seen through a proxy.
              const target = port;
              if (sender !== given || mark >= 0) {
                port = new Proxy(port, { get: (target, key) => {
                  if (key === "sender") return sender;
                  if (key === "name") return name;
                  const value = target[key];
                  return typeof value === "function" ? value.bind(target) : value;
                } });
              }
              pin(target, port);
              return listener(port);
            };
            wrapped.set(listener, w);
          }
          return add.call(onConnect, w, ...rest);
        });
        put(onConnect, "removeListener", (listener) => remove.call(onConnect, wrapped.get(listener) || listener));
        put(onConnect, "hasListener", (listener) => has.call(onConnect, wrapped.get(listener) || listener));

        // A framed page's tabs.connect, brought here (see `embedded`): the
        // worker opens the port to the tab and carries what passes, and a
        // disconnect, both ways. Only for the extension's own pages, and
        // never shown to the extension's own onConnect listeners.
        if (background && chrome.tabs && typeof chrome.tabs.connect === "function") {
          const tabs = chrome.tabs;
          const tabsConnect = tabs.connect;
          const relays = onConnect.addListener;
          relays.call(onConnect, (port) => {
            if (!port || !String(port.name).startsWith(tabsConnectRelay)) return;
            if (!fromOwn(port)) { try { port.disconnect(); } catch (e) {} return; }
            let to;
            try { to = JSON.parse(port.name.slice(tabsConnectRelay.length)); } catch (e) {}
            if (!to || typeof to.tabId !== "number") { try { port.disconnect(); } catch (e) {} return; }
            const info = { name: typeof to.name === "string" ? to.name : "" };
            if (typeof to.frameId === "number") info.frameId = to.frameId;
            if (typeof to.documentId === "string") info.documentId = to.documentId;
            let open = true;
            const fail = (message) => {
              if (!open) return;
              open = false;
              try { if (message) port.postMessage({ __searchGone: message }); } catch (e) {}
              try { port.disconnect(); } catch (e) {}
            };
            let inner;
            try { inner = tabsConnect.call(tabs, to.tabId, info); } catch (e) { fail(String(e && e.message || e)); return; }
            inner.onMessage.addListener((message) => { if (open) { try { port.postMessage({ __searchRelayed: message }); } catch (e) {} } });
            inner.onDisconnect.addListener(() => {
              const error = runtime.lastError;
              fail(error ? String(error.message || error) : "");
            });
            port.onMessage.addListener((message) => {
              if (!open || !message || typeof message !== "object") return;
              // The frame's disconnect, which WebKit doesn't carry (see the
              // frame's end, under `embedded`).
              if (message.__searchBye === true) {
                open = false;
                try { inner.disconnect(); } catch (e) {}
                try { port.disconnect(); } catch (e) {}
                return;
              }
              if (!("__searchRelayed" in message)) return;
              try { inner.postMessage(message.__searchRelayed); } catch (e) {}
            });
            port.onDisconnect.addListener(() => {
              if (!open) return;
              open = false;
              try { inner.disconnect(); } catch (e) {}
            });
          });
          const hidden = new WeakMap();
          const shown = onConnect.addListener, unshown = onConnect.removeListener, asked = onConnect.hasListener;
          put(onConnect, "addListener", (listener, ...rest) => {
            if (typeof listener !== "function") return shown.call(onConnect, listener, ...rest);
            let w = hidden.get(listener);
            if (!w) {
              w = (port, ...more) => {
                if (port && String(port.name).startsWith(tabsConnectRelay)) return;
                return listener(port, ...more);
              };
              hidden.set(listener, w);
            }
            return shown.call(onConnect, w, ...rest);
          });
          put(onConnect, "removeListener", (listener) => unshown.call(onConnect, hidden.get(listener) || listener));
          put(onConnect, "hasListener", (listener) => asked.call(onConnect, hidden.get(listener) || listener));
        }
      }

      // Members of namespaces WebKit has.
      if (chrome.i18n && !chrome.i18n.detectLanguage) put(chrome.i18n, "detectLanguage", call("i18n.detectLanguage"));
      // WebKit's i18n functions answer null (getMessage) when called loose, off
      // their object: `const t = chrome.i18n.getMessage; t("key")` — how Monarch
      // Money's bundle reads every string, so its options page had no text.
      // Chrome's are plain functions. Bound to their object, as Chrome's act.
      // And getMessage("") is "" in Chrome, where WebKit throws: uBlock
      // Origin's i18n module asks it for every bare aria-label as it loads,
      // so the module failed and with it the popup's whole script — its
      // dashboard button and switches did nothing (idea 975).
      for (const ns of new Set([chrome.i18n, root.browser && root.browser.i18n])) {
        if (!ns) continue;
        for (const key of ["getMessage", "getUILanguage", "detectLanguage", "getAcceptLanguages"]) {
          const fn = ns[key];
          if (typeof fn === "function" && !fn.__searchBound) {
            const bound = key === "getMessage"
              ? function (name) { return name === "" ? "" : fn.apply(ns, arguments); }
              : function () { return fn.apply(ns, arguments); };
            try { Object.defineProperty(bound, "__searchBound", { value: true }); } catch (e) {}
            put(ns, key, bound);
          }
        }
      }
      if (runtime && !runtime.getContexts) put(runtime, "getContexts", call("runtime.getContexts"));

      // Chrome's old FileSystem API — requestFileSystem, entries, FileWriter and
      // `filesystem:` URLs — which WebKit never had. Extensions still save to it:
      // GoFullPage writes every capture there and shows, copies and downloads it
      // by a `filesystem:<origin>/persistent/...` URL it builds itself. So it is
      // rebuilt on the origin private file system: PERSISTENT and TEMPORARY are
      // the folders "persistent" and "temporary" at its root, so a filesystem: URL
      // and the file it names have the same path. WebKit can't load that scheme,
      // so where such a URL is handed to something that loads it is swapped for
      // the file: a blob: URL in an image, a link or fetch; a data: URL for a
      // download or a new tab, which the browser loads outside this page.
      // Extension pages only: a worker has no DOM to mend, and a content script
      // shares the page's origin.
      (() => {
        const root = globalThis;
        if (root.requestFileSystem || root.webkitRequestFileSystem || typeof document === "undefined"
            || !(root.navigator && navigator.storage && navigator.storage.getDirectory)) return;

        const TEMPORARY = 0, PERSISTENT = 1;
        const kinds = ["temporary", "persistent"];
        // Chrome answers with DOMExceptions whose name says what went wrong; the
        // legacy code comes with the name (NotFoundError is 8, and so on).
        const fail = (name, message) => new DOMException(message || name, name);
        const asError = (e) => e instanceof DOMException ? e : fail(e && e.name || "InvalidStateError", e && e.message || String(e));
        // Chrome calls back later, never in the same turn, success or not.
        // A callback that throws is reported as uncaught, not as a rejection.
        const invoke = (f, v) => { try { f(v); } catch (e) { setTimeout(() => { throw e; }); } };
        const settle = (promise, success, error) => {
          promise.then((v) => { if (typeof success === "function") invoke(success, v); },
            (e) => { if (typeof error === "function") invoke(error, asError(e)); });
        };

        // Paths are kept as their segments; "/a/b" is ["a", "b"].
        const segments = (base, path) => {
          path = String(path ?? "");
          const out = path.startsWith("/") ? [] : base.split("/").filter(Boolean);
          for (const part of path.split("/")) {
            if (!part || part === ".") continue;
            if (part === "..") out.pop(); else out.push(part);
          }
          return out;
        };
        const join = (segs) => "/" + segs.join("/");

        const top = [];
        const folder = (type) => top[type] || (top[type] = navigator.storage.getDirectory()
          .then((d) => d.getDirectoryHandle(kinds[type], { create: true })));
        const walk = async (type, segs, create = false) => {
          let dir = await folder(type);
          for (const name of segs) dir = await dir.getDirectoryHandle(name, { create });
          return dir;
        };
        // The handle at a path, whichever kind it is, or null.
        const lookup = async (type, segs) => {
          if (!segs.length) return folder(type);
          const dir = await walk(type, segs.slice(0, -1));
          const name = segs[segs.length - 1];
          try { return await dir.getFileHandle(name); } catch (e) {
            if (e.name !== "TypeMismatchError") { if (e.name === "NotFoundError") return null; throw e; }
          }
          return dir.getDirectoryHandle(name);
        };
        const need = async (type, segs) => {
          const handle = await lookup(type, segs).catch((e) => { if (e.name === "NotFoundError") return null; throw e; });
          if (!handle) throw fail("NotFoundError", "A requested file or directory could not be found.");
          return handle;
        };

        // OPFS files come without a type; a blob: URL or download wants one.
        const types = { png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg", gif: "image/gif", webp: "image/webp",
          svg: "image/svg+xml", pdf: "application/pdf", txt: "text/plain", html: "text/html", json: "application/json",
          mp4: "video/mp4", webm: "video/webm" };
        const typed = (file) => {
          const type = file.type || types[(file.name.split(".").pop() || "").toLowerCase()] || "";
          return type === file.type ? file : new File([file], file.name, { type, lastModified: file.lastModified });
        };

        // blob: URLs already made, by "<type>:<path>", so the same file set on an
        // image twice gets the same URL, and at once. Changing a file drops its.
        const made = new Map();
        const forget = (type, path) => {
          for (const [key, url] of made) {
            const [t, p] = [Number(key[0]), key.slice(2)];
            if (t === type && (p === path || p.startsWith(path === "/" ? "/" : path + "/"))) {
              made.delete(key);
              Promise.resolve(url).then((u) => { if (u) setTimeout(() => URL.revokeObjectURL(u), 60000); }, () => {});
            }
          }
        };

        const systems = [];
        const system = (type) => systems[type] || (systems[type] = (() => {
          const fs = { name: location.host + ":" + (type ? "Persistent" : "Temporary") };
          fs.root = new DirectoryEntry(fs, type, "/");
          return fs;
        })());

        class Entry {
          constructor(fs, type, path) {
            Object.defineProperty(this, "_type", { value: type });
            this.filesystem = fs;
            this.fullPath = path;
            this.name = path === "/" ? "" : path.split("/").pop();
          }
          get _segs() { return segments("/", this.fullPath); }
          toURL() {
            return "filesystem:" + location.origin + "/" + kinds[this._type]
              + (this.fullPath === "/" ? "/" : this._segs.map(encodeURIComponent).map((s) => "/" + s).join(""));
          }
          toInternalURL() { return this.toURL(); }
          getParent(success, error) {
            settle(Promise.resolve(new DirectoryEntry(this.filesystem, this._type, join(this._segs.slice(0, -1)))), success, error);
          }
          getMetadata(success, error) {
            settle((async () => {
              const handle = await need(this._type, this._segs);
              if (handle.kind === "directory") return { modificationTime: new Date(), size: 0 };
              const file = await handle.getFile();
              return { modificationTime: new Date(file.lastModified), size: file.size };
            })(), success, error);
          }
          remove(success, error) {
            settle((async () => {
              const segs = this._segs;
              if (!segs.length) throw fail("InvalidModificationError", "The root directory cannot be removed.");
              const handle = await need(this._type, segs);
              // Not recursive: a directory with something in it is refused, as in
              // Chrome — WebKit says UnknownError there, Chrome InvalidModificationError.
              await (await walk(this._type, segs.slice(0, -1))).removeEntry(segs[segs.length - 1]).catch((e) => {
                throw handle.kind === "directory" && e.name !== "NotFoundError" ? fail("InvalidModificationError", "The directory is not empty.") : e;
              });
              forget(this._type, this.fullPath);
            })(), success, error);
          }
          moveTo(parent, name, success, error) { settle(this._transfer(parent, name, true), success, error); }
          copyTo(parent, name, success, error) { settle(this._transfer(parent, name, false), success, error); }
          async _transfer(parent, name, move) {
            if (!(parent instanceof DirectoryEntry)) throw fail("TypeMismatchError", "The parent is not a directory.");
            name = name == null || name === "" ? this.name : String(name);
            if (!name || name.includes("/") || name === "." || name === "..") throw fail("EncodingError", "Invalid name.");
            const from = this._segs, to = [...parent._segs, name];
            const same = parent._type === this._type;
            if (!from.length) throw fail("InvalidModificationError", "The root directory cannot be moved or copied.");
            if (same && (join(to) === this.fullPath || join(to).startsWith(this.fullPath + "/")))
              throw fail("InvalidModificationError", "An entry cannot be moved or copied onto or into itself.");
            const handle = await need(this._type, from);
            const into = await need(parent._type, parent._segs);
            if (into.kind !== "directory") throw fail("NotFoundError");
            // What is already there is replaced if it is a file over a file, or an
            // empty directory over a directory; otherwise Chrome refuses.
            const there = await lookup(parent._type, to).catch(() => null);
            if (there) {
              if (there.kind !== handle.kind) throw fail("InvalidModificationError", "An entry of another kind is in the way.");
              await into.removeEntry(name).catch(() => { throw fail("InvalidModificationError", "The directory in the way is not empty."); });
              forget(parent._type, join(to));
            }
            let moved = false;
            if (move && same && typeof handle.move === "function") {
              try { await handle.move(into, name); moved = true; } catch (e) {}
            }
            if (!moved) {
              await copy(handle, into, name);
              if (move) await (await walk(this._type, from.slice(0, -1))).removeEntry(from[from.length - 1], { recursive: true });
            }
            if (move) forget(this._type, this.fullPath);
            const Kind = this.isDirectory ? DirectoryEntry : FileEntry;
            return new Kind(parent.filesystem, parent._type, join(to));
          }
        }
        const copy = async (handle, into, name) => {
          if (handle.kind === "file") {
            const w = await (await into.getFileHandle(name, { create: true })).createWritable();
            await w.write(await handle.getFile());
            return w.close();
          }
          const dir = await into.getDirectoryHandle(name, { create: true });
          for await (const [child, h] of handle.entries()) await copy(h, dir, child);
        };

        class DirectoryEntry extends Entry {
          get isFile() { return false; }
          get isDirectory() { return true; }
          createReader() { return new DirectoryReader(this); }
          getFile(path, options, success, error) { settle(this._get(path, options, "file"), success, error); }
          getDirectory(path, options, success, error) { settle(this._get(path, options, "directory"), success, error); }
          async _get(path, options, kind) {
            const create = !!(options && options.create), exclusive = !!(options && options.exclusive);
            const segs = segments(this.fullPath, path);
            if (!segs.length) {
              if (kind === "file") throw fail("TypeMismatchError", "The root is a directory.");
              if (create && exclusive) throw fail("InvalidModificationError", "The directory already exists.");
              return this.filesystem.root;
            }
            const dir = await walk(this._type, segs.slice(0, -1)).catch((e) => {
              throw e.name === "TypeMismatchError" ? fail("NotFoundError") : e;
            });
            const name = segs[segs.length - 1];
            if (create && exclusive) {
              const there = await lookup(this._type, segs).catch(() => null);
              if (there) throw fail("InvalidModificationError", "The entry already exists.");
            }
            await (kind === "file" ? dir.getFileHandle(name, { create }) : dir.getDirectoryHandle(name, { create }));
            const Kind = kind === "file" ? FileEntry : DirectoryEntry;
            return new Kind(this.filesystem, this._type, join(segs));
          }
          removeRecursively(success, error) {
            settle((async () => {
              const segs = this._segs;
              if (!segs.length) throw fail("InvalidModificationError", "The root directory cannot be removed.");
              await need(this._type, segs);
              await (await walk(this._type, segs.slice(0, -1))).removeEntry(segs[segs.length - 1], { recursive: true });
              forget(this._type, this.fullPath);
            })(), success, error);
          }
        }

        // Chrome hands a directory's entries over in batches, then an empty one to
        // say it's done; callers loop until they see it.
        class DirectoryReader {
          constructor(dir) { this._dir = dir; this._left = null; }
          readEntries(success, error) {
            settle((async () => {
              const dir = this._dir;
              if (!this._left) {
                const handle = await need(dir._type, dir._segs);
                this._left = [];
                for await (const [name, h] of handle.entries()) {
                  const Kind = h.kind === "file" ? FileEntry : DirectoryEntry;
                  this._left.push(new Kind(dir.filesystem, dir._type, join([...dir._segs, name])));
                }
              }
              return this._left.splice(0, 100);
            })(), success, error);
          }
        }

        class FileEntry extends Entry {
          get isFile() { return true; }
          get isDirectory() { return false; }
          file(success, error) {
            settle((async () => {
              const handle = await need(this._type, this._segs);
              if (handle.kind !== "file") throw fail("TypeMismatchError");
              return typed(await handle.getFile());
            })(), success, error);
          }
          createWriter(success, error) {
            settle((async () => {
              const handle = await need(this._type, this._segs);
              if (handle.kind !== "file") throw fail("TypeMismatchError");
              return new FileWriter(this, handle, (await handle.getFile()).size);
            })(), success, error);
          }
        }

        // One write or truncate at a time, each a writable opened on the file as it
        // is and closed — OPFS commits on close — with Chrome's events around it:
        // writestart, write, writeend, or error then writeend.
        class FileWriter extends EventTarget {
          constructor(entry, handle, length) {
            super();
            Object.defineProperty(this, "_entry", { value: entry });
            Object.defineProperty(this, "_handle", { value: handle });
            Object.defineProperty(this, "_token", { value: null, writable: true });
            this.readyState = 0; this.position = 0; this.length = length; this.error = null;
            this.onwritestart = this.onprogress = this.onwrite = this.onabort = this.onerror = this.onwriteend = null;
          }
          _fire(type, loaded, total) {
            const event = new ProgressEvent(type, { lengthComputable: true, loaded, total });
            this.dispatchEvent(event);
            const handler = this["on" + type];
            if (typeof handler === "function") handler.call(this, event);
          }
          _run(size, work, after) {
            if (this.readyState === 1) throw fail("InvalidStateError", "A write is already in progress.");
            this.readyState = 1; this.error = null;
            const run = this._token = {};
            setTimeout(async () => {
              if (this._token !== run) return;
              this._fire("writestart", 0, size);
              try {
                const w = await this._handle.createWritable({ keepExistingData: true });
                try { await work(w); await w.close(); } catch (e) { await w.abort().catch(() => {}); throw e; }
                if (this._token !== run) return;
                after();
                forget(this._entry._type, this._entry.fullPath);
                this.readyState = 2;
                this._fire("progress", size, size);
                this._fire("write", size, size);
              } catch (e) {
                if (this._token !== run) return;
                this.error = asError(e);
                this.readyState = 2;
                this._fire("error", 0, size);
              }
              this._fire("writeend", this.readyState === 2 ? size : 0, size);
            });
          }
          write(data) {
            if (!(data instanceof Blob)) throw new TypeError("Failed to execute 'write' on 'FileWriter': parameter 1 is not of type 'Blob'.");
            const at = this.position;
            this._run(data.size, (w) => w.write({ type: "write", position: at, data }), () => {
              this.position = at + data.size;
              this.length = Math.max(this.length, this.position);
            });
          }
          truncate(size) {
            size = Math.max(0, Number(size) || 0);
            this._run(0, (w) => w.truncate(size), () => {
              this.length = size;
              this.position = Math.min(this.position, size);
            });
          }
          seek(offset) {
            if (this.readyState === 1) throw fail("InvalidStateError", "A write is in progress.");
            offset = Number(offset) || 0;
            if (offset < 0) offset = Math.max(0, this.length + offset);
            this.position = Math.min(offset, this.length);
          }
          abort() {
            if (this.readyState !== 1) return;
            this._token = null;
            this.readyState = 2;
            this.error = fail("AbortError", "The write was aborted.");
            this._fire("abort", 0, 0);
            this._fire("writeend", 0, 0);
          }
        }
        for (const [k, v] of [["INIT", 0], ["WRITING", 1], ["DONE", 2]]) {
          Object.defineProperty(FileWriter, k, { value: v });
          Object.defineProperty(FileWriter.prototype, k, { value: v });
        }

        const requestFileSystem = (type, size, success, error) => {
          type = Number(type);
          settle(type === TEMPORARY || type === PERSISTENT
            ? folder(type).then(() => system(type))
            : Promise.reject(fail("InvalidModificationError", "Unknown file system type.")), success, error);
        };

        // filesystem:<this origin>/<persistent|temporary>/<path>, or null.
        const parse = (url) => {
          const s = String(url);
          if (!s.startsWith("filesystem:")) return null;
          const m = /^filesystem:([^/]+:\/\/[^/]+)\/(temporary|persistent)(\/[^?#]*)?/i.exec(s);
          if (!m || m[1] !== location.origin) return null;
          let segs;
          try { segs = segments("/", (m[3] || "/").split("/").map(decodeURIComponent).join("/")); } catch (e) { return null; }
          return { type: kinds.indexOf(m[2].toLowerCase()), segs };
        };
        const resolveURL = (url, success, error) => {
          settle((async () => {
            const at = parse(url);
            if (!at) throw fail(String(url).startsWith("filesystem:") ? "SecurityError" : "EncodingError", "Not a filesystem: URL of this origin.");
            const handle = await need(at.type, at.segs);
            const fs = system(at.type);
            if (!at.segs.length) return fs.root;
            return new (handle.kind === "file" ? FileEntry : DirectoryEntry)(fs, at.type, join(at.segs));
          })(), success, error);
        };

        const fileAt = async (url) => {
          const at = parse(url);
          if (!at) throw fail("NotFoundError");
          const handle = await need(at.type, at.segs);
          if (handle.kind !== "file") throw fail("NotFoundError");
          return typed(await handle.getFile());
        };
        // The blob: URL now standing for a filesystem: URL, made once per file.
        const blobURL = (url) => {
          const at = parse(url);
          if (!at) return Promise.reject(fail("NotFoundError"));
          const key = at.type + ":" + join(at.segs);
          if (!made.has(key)) {
            const p = fileAt(url).then((file) => { const u = URL.createObjectURL(file); made.set(key, u); return u; });
            made.set(key, p);
            p.catch(() => { if (made.get(key) === p) made.delete(key); });
          }
          return Promise.resolve(made.get(key));
        };
        const ready = (url) => { const at = parse(url); const u = at && made.get(at.type + ":" + join(at.segs)); return typeof u === "string" ? u : null; };
        const dataURL = (url) => fileAt(url).then((file) => new Promise((resolve, reject) => {
          const reader = new FileReader();
          reader.onload = () => resolve(reader.result);
          reader.onerror = () => reject(reader.error);
          reader.readAsDataURL(file);
        }));

        const define = (target, key, value) => {
          try { Object.defineProperty(target, key, { value, configurable: true, writable: true, enumerable: true }); } catch (e) {}
        };
        define(root, "TEMPORARY", TEMPORARY);
        define(root, "PERSISTENT", PERSISTENT);
        define(root, "requestFileSystem", requestFileSystem);
        define(root, "webkitRequestFileSystem", requestFileSystem);
        define(root, "resolveLocalFileSystemURL", resolveURL);
        define(root, "webkitResolveLocalFileSystemURL", resolveURL);
        // Code for this API asks for quota first; OPFS has its own, so any is granted.
        const quota = {
          requestQuota: (size, success, error) => settle(Promise.resolve(size), success, error),
          queryUsageAndQuota: (success, error) => settle(navigator.storage.estimate().then((e) => [e.usage || 0, e.quota || 0]),
            (v) => typeof success === "function" && success(v[0], v[1]), error),
        };
        if (!navigator.webkitPersistentStorage) define(navigator, "webkitPersistentStorage", quota);
        if (!navigator.webkitTemporaryStorage) define(navigator, "webkitTemporaryStorage", quota);
        for (const [name, Kind] of [["FileSystemEntry", Entry], ["FileSystemDirectoryEntry", DirectoryEntry],
          ["FileSystemFileEntry", FileEntry], ["FileSystemDirectoryReader", DirectoryReader]]) {
          // WebKit has these for dropped files; its instanceof checks keep its own.
          if (!root[name]) define(root, name, Kind);
        }
        if (!root.FileWriter) define(root, "FileWriter", FileWriter);

        // Where a filesystem: URL is loaded. An image or link gets the blob: URL
        // once it's made — at once when it already was, so a src set again stays
        // put — and reads back the filesystem: URL, as in Chrome. A file that
        // isn't there leaves the URL as it was, so the image fails as it would.
        const shown = new WeakMap();
        const hook = (proto, prop) => {
          const d = proto && Object.getOwnPropertyDescriptor(proto, prop);
          if (!d || !d.set || !d.get) return;
          Object.defineProperty(proto, prop, Object.assign({}, d, {
            get() {
              const value = d.get.call(this), was = shown.get(this);
              return was && was.blob === value ? was.url : value;
            },
            set(value) {
              const url = typeof value === "string" ? value : null;
              if (!url || !url.startsWith("filesystem:") || !parse(url)) { shown.delete(this); return d.set.call(this, value); }
              const now = ready(url);
              if (now) { shown.set(this, { url, blob: now }); return d.set.call(this, now); }
              const was = { url, blob: null };
              shown.set(this, was);
              blobURL(url).then((blob) => {
                if (shown.get(this) !== was) return;
                was.blob = blob;
                d.set.call(this, blob);
              }, () => { if (shown.get(this) === was) { shown.delete(this); d.set.call(this, url); } });
            },
          }));
        };
        hook(root.HTMLImageElement && HTMLImageElement.prototype, "src");
        hook(root.HTMLAnchorElement && HTMLAnchorElement.prototype, "href");
        // React and templates set the attribute, not the property.
        const setAttribute = Element.prototype.setAttribute;
        Element.prototype.setAttribute = function (name, value) {
          if (typeof value === "string" && value.startsWith("filesystem:")) {
            const n = String(name).toLowerCase();
            if ((n === "src" && this instanceof HTMLImageElement) || (n === "href" && this instanceof HTMLAnchorElement)) {
              this[n] = value;
              return;
            }
          }
          return setAttribute.call(this, name, value);
        };

        if (typeof root.fetch === "function") {
          const fetch = root.fetch;
          root.fetch = function (input, init) {
            const url = typeof input === "string" ? input : input instanceof URL ? input.href : null;
            if (!url || !url.startsWith("filesystem:") || !parse(url)) return fetch.apply(this, arguments);
            return fileAt(url).then((file) => new Response(file, { status: 200, headers: { "Content-Type": file.type || "application/octet-stream", "Content-Length": String(file.size) } }),
              () => { throw new TypeError("Load failed"); });
          };
        }

        // The browser downloads and opens tabs from outside this page, where a blob:
        // URL of this page means nothing: those get the file itself, as a data: URL.
        const chrome = root.chrome || root.browser;
        const lastError = (e, callback) => {
          const runtime = chrome && chrome.runtime;
          try { Object.defineProperty(runtime, "lastError", { value: { message: String(e && e.message || e) }, configurable: true }); } catch (x) {}
          try { callback(); } finally { try { delete runtime.lastError; } catch (x) {} }
        };
        const held = [];
        const swap = (space, method, urls) => {
          const ns = chrome && chrome[space];
          const original = ns && ns[method];
          if (typeof original !== "function") return;
          held.push(ns); // WebKit's namespace objects are dropped when nothing holds them, and what was set with them.
          define(ns, method, function (options, ...rest) {
            const list = options && urls(options);
            if (!list || !list.some((u) => typeof u === "string" && parse(u))) return original.call(this, options, ...rest);
            const callback = typeof rest[rest.length - 1] === "function" ? rest.pop() : null;
            const p = Promise.all(list.map((u) => typeof u === "string" && parse(u) ? dataURL(u) : u)).then((done) => {
              const copy = Object.assign({}, options, { url: Array.isArray(options.url) ? done : done[0] });
              return original.call(this, copy, ...rest);
            });
            if (!callback) return p;
            p.then((v) => callback(v), (e) => lastError(e, callback));
          });
        };
        const one = (o) => typeof o.url === "string" ? [o.url] : Array.isArray(o.url) ? o.url : null;
        swap("downloads", "download", one);
        swap("tabs", "create", one);
        swap("windows", "create", one);
      })();

      // Errors in an extension's own pages and worker are told to the browser,
      // which lists them — the only window onto a worker there is.
      if (root.addEventListener) {
        const tell = (text) => { try { native("debug.error", [String(text).slice(0, 2000)]).catch(() => {}); } catch (e) {} };
        root.addEventListener("error", (e) => tell((e.message || "error") + " @ " + String(e.filename || "").split("/").slice(3).join("/") + ":" + e.lineno));
        root.addEventListener("unhandledrejection", (e) => tell("unhandled: " + (e.reason && ((e.reason.message || "") + " — " + (e.reason.stack || "")) || e.reason)));
        // In a test run, what the extension says went wrong, too.
        if (__SEARCH_VERBOSE__ && root.console) {
          let told = 0;
          for (const level of ["error", "warn"]) {
            const original = console[level].bind(console);
            console[level] = (...args) => {
              original(...args);
              if (told++ < 60) tell("console." + level + ": " + args.map((a) => {
                if (a instanceof Error) return a.message + " — " + (a.stack || "");
                try { return typeof a === "string" ? a : JSON.stringify(a); } catch (e) { return String(a); }
              }).join(" "));
            };
          }
        }
      }
    })();
    """#

    // MARK: - answering

    /// Remembered per extension: the side panel it set, and whether its
    /// button should open it.
    static var panelPath: [String: String] = [:]
    static var panelOnClick: Set<String> = []
    /// Turned off for the whole window (setOptions enabled: false).
    static var panelOff: Set<String> = []
    /// What setOptions said for one tab, by the extension's tab id.
    static var panelTabs: [String: [Int: (path: String?, enabled: Bool?)]] = [:]
    /// Which of Search's tabs each of those tab ids is, as the extension's
    /// shim found it (sidePanel.placed).
    static var panelTabIDs: [String: [Int: Tab.ID]] = [:]
    /// One voice for every extension that reads aloud.
    static let speaker = AVSpeechSynthesizer()

    /// Chrome's rate, 1 the usual pace and 2 twice as fast, as the
    /// synthesizer counts it. Its 0.5 is the usual pace, but its 1 is four
    /// times that and its 0 half (measured on macOS 26's voices), so each
    /// side of 1 has a slope of its own.
    nonisolated static func pace(_ rate: Double) -> Swift.Float {
        guard rate.isFinite else { return AVSpeechUtteranceDefaultSpeechRate }
        let pace = 0.5 + (rate > 1 ? (rate - 1) / 6 : rate - 1)
        return min(max(Swift.Float(pace), AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
    }

    /// The Mac's voices by the name an extension picks one with. Some share
    /// theirs across languages (Eddy speaks fourteen), so those say which.
    static func voices() -> [(name: String, voice: AVSpeechSynthesisVoice)] {
        let all = AVSpeechSynthesisVoice.speechVoices()
        let shared = Dictionary(grouping: all, by: \.name).filter { $0.value.count > 1 }
        return all.map { (shared[$0.name] == nil ? $0.name : "\($0.name) (\($0.language))", $0) }
    }

    static func answer(_ message: Any, from context: WKWebExtensionContext, owner: Extensions) async throws -> Any? {
        guard let body = message as? [String: Any], let api = body["api"] as? String else {
            return ["error": "Not a Search message"]
        }
        let args = body["args"] as? [Any] ?? []
        do {
            return ["value": try await run(api, args, context: context, owner: owner) ?? NSNull()]
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    /// The groups an extension is shown: never one without a tab. The same
    /// with groups off in Settings, where they are kept without a heading
    /// in the column (see the tab groups cases in `run`).
    static func listedGroups(_ browser: Browser) -> [TabGroup] {
        browser.tabGroups.filter { !browser.tabs(in: $0.id).isEmpty }
    }

    /// A group by its number in whichever window has it.
    private static func listedGroup(_ number: Any?, owner: Extensions) throws -> (group: TabGroup, browser: Browser) {
        for browser in owner.browsers {
            if let group = try? listedGroup(number, in: browser) { return (group, browser) }
        }
        throw Unsupported(what: "No group with id: \((number as? Int).map { "\($0)" } ?? "none").")
    }

    private static func listedGroup(_ number: Any?, in browser: Browser) throws -> TabGroup {
        guard let number = number as? Int,
              let group = listedGroups(browser).first(where: { TabGroup.number($0.id) == number })
        else { throw Unsupported(what: "No group with id: \(number.map { "\($0)" } ?? "none").") }
        return group
    }

    /// A group as Chrome describes it. Search's groups have no colour; grey
    /// is Chrome's first.
    private static func chromeGroup(_ group: TabGroup) -> [String: Any] {
        ["id": TabGroup.number(group.id), "title": group.name, "collapsed": group.collapsed,
         "color": "grey", "windowId": 1, "shared": false]
    }

    struct Unsupported: LocalizedError {
        let what: String
        var errorDescription: String? { what }
    }

    /// The families whose answers leave the extension's own origin: what the
    /// browser knows about the person using it. WebKit keeps no permission
    /// object for them, they are the APIs this shim exists to supply, so the
    /// gate reads the names the extension's own manifest asked for.
    private static let gates: [String: String] = [
        "bookmarks": "bookmarks",
        "history": "history",
        "downloads": "downloads",
        "sessions": "sessions",
        "topSites": "topSites",
        "browsingData": "browsingData",
        "readingList": "readingList",
        "userScripts": "userScripts",
        "identity": "identity",
        "search": "search",
        "notifications": "notifications",
        "idle": "idle",
        "power": "power",
        "tts": "tts",
        "tabGroups": "tabGroups",
        "fontSettings": "fontSettings",
        "system.cpu": "system.cpu",
        "system.memory": "system.memory",
        "system.storage": "system.storage",
        "system.display": "system.display",
    ]

    /// The family a call belongs to, as `gates` names it: `system.*` are
    /// each their own permission in Chrome, so they keep two parts.
    static func family(of api: String) -> String {
        let parts = api.split(separator: ".")
        return parts.prefix(parts.first == "system" ? 2 : 1).joined(separator: ".")
    }

    /// What this extension asked for: the names in its manifest and any
    /// optional ones granted since. The checks inside the shim are a
    /// courtesy to honest code, the shim runs beside the extension's own,
    /// so the one that counts is here. The manifest is the one WebKit
    /// already holds, not the file read again on every call.
    /// A tab's icon for favIconUrl: the picture the tab wears, as a small
    /// PNG. Search keeps icons as pictures, not addresses, and Chrome's
    /// favIconUrl may be a data: URL. Made once per site and kept.
    /// A tab as the shim names it: `i`, its place in its window's row as
    /// extensions see it, and `w`, that window's frame from windows.getAll()
    /// (see Extensions.tab(windowFrame:index:)). A bare number, or no frame,
    /// is only understood while there is one window.
    static func located(_ place: Any?, context: WKWebExtensionContext, owner: Extensions) -> Tab? {
        let spec = place as? [String: Any]
        guard let index = (place as? NSNumber)?.intValue ?? (spec?["i"] as? NSNumber)?.intValue else { return nil }
        let number = { (value: Any?) in (value as? NSNumber)?.doubleValue }
        if let w = spec?["w"] as? [String: Any], let left = number(w["left"]), let top = number(w["top"]),
           let width = number(w["width"]), let height = number(w["height"]) {
            return owner.tab(windowFrame: CGRect(x: left, y: top, width: width, height: height), index: index,
                             address: spec?["u"] as? String, for: context)
        }
        guard owner.browsers.count <= 1 else { return nil }
        let visible = owner.windowTabs(for: context)
        return visible.indices.contains(index) ? visible[index] : nil
    }

    /// An installed extension as chrome.management describes it (Chrome's
    /// ExtensionInfo). One turned off in Settings has no context: it is read
    /// from its folder, as Chrome still lists a disabled one. Its icon is a
    /// small PNG, Search having no chrome://extension-icon to point at.
    private static func managementInfo(_ id: String, owner: Extensions) async -> [String: Any] {
        let item = owner.installed.first { $0.id == id }
        var found = owner.contexts[id]?.webExtension
        if found == nil { found = try? await WKWebExtension(resourceBaseURL: owner.package(id)) }
        let manifest = found?.manifest ?? [:]
        let strings = { (key: String) in (manifest[key] as? [Any] ?? []).compactMap { $0 as? String } }
        let hosts = strings("host_permissions") + (manifest["manifest_version"] as? Int == 2
            ? strings("permissions").filter { $0.contains("://") || $0 == "<all_urls>" } : [])
        var info: [String: Any] = [
            "id": id, "name": found?.displayName ?? item?.name ?? "", "shortName": found?.displayShortName ?? item?.name ?? "",
            "version": found?.version ?? item?.version ?? "", "description": found?.displayDescription ?? "",
            "enabled": item?.enabled ?? true, "type": "extension", "isApp": false,
            "installType": item?.fromStore == false ? "development" : "normal",
            "mayDisable": true, "mayEnable": true, "offlineEnabled": manifest["offline_enabled"] as? Bool ?? false,
            "homepageUrl": manifest["homepage_url"] as? String ?? "",
            "optionsUrl": owner.contexts[id]?.optionsPageURL?.absoluteString ?? "",
            "permissions": strings("permissions").filter { !$0.contains("://") && $0 != "<all_urls>" },
            "hostPermissions": hosts,
        ]
        if item?.enabled == false { info["disabledReason"] = "unknown" }
        if let found, let versionName = found.displayVersion, versionName != found.version { info["versionName"] = versionName }
        if let icon = found?.icon(for: CGSize(width: 48, height: 48)), let url = pngURL(icon, side: 48) {
            info["icons"] = [["size": 48, "url": url]]
        }
        return info
    }

    private static func pngURL(_ icon: NSImage, side: Int) -> String? {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:]).map { "data:image/png;base64," + $0.base64EncodedString() }
    }

    /// Each icon drawn once; the image is held so its identity stays its own.
    private static var favIcons: [ObjectIdentifier: (icon: NSImage, url: String)] = [:]
    static func forgetIcons() { favIcons.removeAll() }

    private static func favIconURL(_ tab: Tab) -> String? {
        guard let icon = tab.icon ?? Favicons.shared.cached(for: tab.address, shy: tab.shy) else { return nil }
        if let known = favIcons[ObjectIdentifier(icon)] { return known.url }
        guard let url = pngURL(icon, side: 32) else { return nil }
        if favIcons.count > 500 { favIcons.removeAll() }
        favIcons[ObjectIdentifier(icon)] = (icon, url)
        return url
    }

    /// Where extension clipboard shims read and write: the Mac's clipboard,
    /// or a private pasteboard in tests so unit tests never touch the user's.
    /// A probe started with SEARCH_CLIPBOARD=name keeps to the pasteboard of
    /// that name (Tests/extension_offscreen_html.py).
    static var clipboardBoard: NSPasteboard = {
        guard Store.testing, let name = ProcessInfo.processInfo.environment["SEARCH_CLIPBOARD"], !name.isEmpty else { return .general }
        return NSPasteboard(name: NSPasteboard.Name(name))
    }()
    /// Extensions refused clipboard reading this run, so one can't nag.
    private static var clipboardReadRefused: Set<String> = []
    /// How long after a real click or key an extension page may use the clipboard.
    static let clipboardGestureWindow: TimeInterval = 5

    /// Which visible surface authorized a gesture-gated clipboard request.
    enum ClipboardGestureSource: Equatable {
        case touchedTabFrame(shy: Bool)
        case touchedExtensionPage
    }

    static func clipboardReadKey(_ id: String) -> String { "extensions.clipboardRead.\(id)" }

    static func forgetClipboard(_ id: String, in owner: Extensions) {
        owner.defaults.removeObject(forKey: clipboardReadKey(id))
        let scope = owner.scoped(id)
        clipboardReadRefused.remove(scope)
        Extensions.touchedView[scope] = nil
    }

    /// True only when the user approved `clipboardRead` — at install time
    /// (after Search warned about it) or through `permissions.request`.
    /// Extensions installed before this change never saw the wording, so their
    /// manifest declaration alone does not skip the one-time confirmation.
    static func hasApprovedClipboardRead(_ id: String, installed: [Installed], defaults: UserDefaults) -> Bool {
        if installed.first(where: { $0.id == id })?.permissions.contains("search:clipboardRead") == true {
            return true
        }
        return (defaults.stringArray(forKey: "extensions.granted.\(id)") ?? []).contains("clipboardRead")
    }

    static func hasApprovedClipboardRead(_ id: String, owner: Extensions) -> Bool {
        hasApprovedClipboardRead(id, installed: owner.installed, defaults: owner.defaults)
    }

    /// Enumerates child frames of `web` whose securityOrigin belongs to
    /// extension `id` (or matches `host` for tests).
    static func childFrames(of web: WKWebView, matchingExtension id: String? = nil) async -> [WKFrameInfo] {
        let pick = NSSelectorFromString("_frames:")
        guard web.responds(to: pick) else { return [] }
        typealias Frames = @convention(c) (AnyObject, Selector, @escaping @convention(block) (AnyObject?) -> Void) -> Void
        let query = unsafeBitCast(web.method(for: pick), to: Frames.self)
        return await withCheckedContinuation { continuation in
            query(web, pick) { root in
                MainActor.assumeIsolated {
                    var nodes: [AnyObject] = root.map { [$0] } ?? []
                    var matched: [WKFrameInfo] = []
                    var seen = 0
                    while let node = nodes.popLast(), seen < 200 {
                        seen += 1
                        if let info = node.value(forKey: "info") as? WKFrameInfo, !info.isMainFrame {
                            if let id {
                                let origin = info.securityOrigin
                                if Browser.extensionScheme(origin.protocol),
                                   origin.host.lowercased() == id.lowercased() {
                                    matched.append(info)
                                }
                            } else {
                                matched.append(info)
                            }
                        }
                        if let kids = node.value(forKey: "childFrames") as? [AnyObject] {
                            nodes.append(contentsOf: kids)
                        }
                    }
                    continuation.resume(returning: matched)
                }
            }
        }
    }

    /// Whether `frame` (nil = main frame) of `web` knows `token`, asked of the
    /// function its page keeps under `name`.
    static func holds(_ token: String, under name: String, in frame: WKFrameInfo?, of web: WKWebView) async -> Bool {
        await withCheckedContinuation { continuation in
            web.callAsyncJavaScript(
                "return Boolean(globalThis[Symbol.for(name)]?.(token));",
                arguments: ["token": token, "name": name], in: frame, in: .page
            ) { result in
                MainActor.assumeIsolated {
                    if case .success(let value) = result {
                        continuation.resume(returning: (value as? Bool) ?? ((value as? NSNumber)?.boolValue ?? false))
                    } else {
                        continuation.resume(returning: false)
                    }
                }
            }
        }
    }

    /// Verifies on Search's side that `token` belongs to a live frame of
    /// extension `id` inside `web` and consumes it once.
    static func claimClipboardToken(_ token: String, for id: String, in web: WKWebView, embeddedOnly: Bool) async -> Bool {
        if !embeddedOnly {
            guard let url = web.url, let scheme = url.scheme, Browser.extensionScheme(scheme),
                  url.host()?.lowercased() == id.lowercased() else { return false }
            return await holds(token, under: "search.ext.clipboardToken", in: nil, of: web)
        }
        let frames = await childFrames(of: web, matchingExtension: id)
        for frame in frames {
            if await holds(token, under: "search.ext.clipboardToken", in: frame, of: web) { return true }
        }
        return false
    }

    /// Verifies that the clipboard request came from either:
    /// 1) extension `id`'s own child frame inside the exact web page tab that
    ///    just received a real click or key (`pageTouchedView`), or
    /// 2) a visible page belonging to extension `id` (popup, side panel, or
    ///    extension tab — never an offscreen document or background page).
    /// Consumes the gesture immediately once verified so a single click or key
    /// cannot authorize repeated clipboard operations.
    static func verifyAndConsumeClipboardGesture(
        id: String,
        token: String,
        context: WKWebExtensionContext?,
        owner: Extensions,
        now: Date = Date(),
        claimInWeb: (@MainActor (WKWebView, String, Bool) async -> Bool)? = nil
    ) async -> ClipboardGestureSource? {
        guard !token.isEmpty, token.count <= 128 else { return nil }
        let scope = owner.scoped(id)
        let claim: @MainActor (WKWebView, String, Bool) async -> Bool = claimInWeb ?? { web, token, embeddedOnly in
            await Self.claimClipboardToken(token, for: id, in: web, embeddedOnly: embeddedOnly)
        }

        if let when = owner.pageTouched, now.timeIntervalSince(when) < clipboardGestureWindow,
           let web = owner.pageTouchedView, web.window != nil || Store.testing {
            let tab = owner.browsers.lazy.flatMap(\.tabs).first { $0.built === web }
            let privateOK = tab.map { !$0.shy || (context?.hasAccessToPrivateData ?? false) } ?? true
            if privateOK, await claim(web, token, true) {
                // Re-check that the same gesture wasn't already consumed while awaiting.
                guard let currentWhen = owner.pageTouched, currentWhen == when,
                      owner.pageTouchedView === web else { return nil }
                owner.pageTouched = nil
                owner.pageTouchedView = nil
                return .touchedTabFrame(shy: tab?.shy ?? false)
            }
        }

        let extWhen = [Extensions.touched[scope], Extensions.clicked[scope]].compactMap { $0 }.max()
        if let extWhen, now.timeIntervalSince(extWhen) < clipboardGestureWindow {
            var candidates: [WKWebView] = []
            if let touched = Extensions.touchedView[scope]?.view,
               ExtensionOffscreen.reasons(of: touched) == nil,
               touched.window != nil || Store.testing {
                candidates.append(touched)
            }
            if let popup = ExtensionPopup.shared.webView(for: id, owner: owner),
               !candidates.contains(where: { $0 === popup }) {
                candidates.append(popup)
            }
            for web in candidates {
                if await claim(web, token, false) {
                    let latest = [Extensions.touched[scope], Extensions.clicked[scope]].compactMap { $0 }.max()
                    guard latest == extWhen else { return nil }
                    Extensions.touched[scope] = nil
                    Extensions.clicked[scope] = nil
                    Extensions.touchedView[scope] = nil
                    return .touchedExtensionPage
                }
            }
        }

        return nil
    }

    /// `html` goes on beside the text, or alone when there is no text, just
    /// as the extension wrote it: only Chrome's own charset mark comes before
    /// it, without which Mac apps read its accents as another encoding.
    static func writeClipboardText(_ text: String, html: String? = nil, passing: Bool, to board: NSPasteboard? = nil) {
        let board = board ?? clipboardBoard
        if passing {
            board.prepareForNewContents(with: .currentHostOnly)
        } else {
            board.clearContents()
        }
        if let html, !html.isEmpty {
            board.setString("<meta charset='utf-8'>" + html, forType: .html)
            if !text.isEmpty { board.setString(text, forType: .string) }
        } else {
            board.setString(text, forType: .string)
        }
        if passing {
            board.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        }
    }

    static func writeClipboard(
        _ text: String, html: String? = nil, id: String, token: String, hasWritePermission: Bool,
        activeShy: Bool, context: WKWebExtensionContext? = nil, owner: Extensions,
        now: Date = Date(), to board: NSPasteboard? = nil,
        claimInWeb: (@MainActor (WKWebView, String, Bool) async -> Bool)? = nil
    ) async throws {
        if hasWritePermission {
            writeClipboardText(text, html: html, passing: activeShy, to: board)
            return
        }
        guard let source = await verifyAndConsumeClipboardGesture(
            id: id, token: token, context: context, owner: owner, now: now, claimInWeb: claimInWeb
        ) else {
            throw Unsupported(what: "Clipboard write requires a user gesture in the extension's frame or the clipboardWrite permission.")
        }
        let passing: Bool
        switch source {
        case .touchedTabFrame(let shy): passing = shy
        case .touchedExtensionPage: passing = activeShy
        }
        writeClipboardText(text, html: html, passing: passing, to: board)
    }

    static func readClipboard(
        id: String, token: String, hasApprovedRead: Bool,
        context: WKWebExtensionContext? = nil, owner: Extensions,
        now: Date = Date(), from board: NSPasteboard? = nil,
        claimInWeb: (@MainActor (WKWebView, String, Bool) async -> Bool)? = nil,
        ask: () async -> Bool
    ) async throws -> String {
        let board = board ?? clipboardBoard
        let scope = owner.scoped(id)
        if !hasApprovedRead {
            guard await verifyAndConsumeClipboardGesture(
                id: id, token: token, context: context, owner: owner, now: now, claimInWeb: claimInWeb
            ) != nil else {
                throw Unsupported(what: "Clipboard read requires a user gesture in the extension's frame.")
            }
            if !owner.defaults.bool(forKey: clipboardReadKey(id)) {
                guard !clipboardReadRefused.contains(scope) else {
                    throw Unsupported(what: "Clipboard read was refused.")
                }
                guard await ask() else {
                    clipboardReadRefused.insert(scope)
                    throw Unsupported(what: "Clipboard read was refused.")
                }
                owner.defaults.set(true, forKey: clipboardReadKey(id))
            }
        }
        return board.string(forType: .string) ?? ""
    }

    static func allowed(_ id: String, context: WKWebExtensionContext) -> Set<String> {
        let asked = (context.webExtension.manifest["permissions"] as? [Any] ?? []).compactMap { $0 as? String }
        // No owner, no grants kept: never another profile's (Personal's).
        guard let defaults = Extensions.owner(of: context)?.defaults else { return Set(asked) }
        return Set(asked + (defaults.stringArray(forKey: "extensions.granted.\(id)") ?? []))
    }

    private static func run(_ api: String, _ args: [Any], context: WKWebExtensionContext, owner: Extensions) async throws -> Any? {
        if api.hasPrefix("devtools.") {
            return try await ExtensionDevtools.run(api, args, context: context, owner: owner)
        }
        if api.hasPrefix("webauthn.") {
            return try await ExtensionAuthenticator.run(api, args, context: context, owner: owner)
        }
        guard let browser = owner.browser else { throw Unsupported(what: "No browser window") }
        let first = args.first
        let id = context.uniqueIdentifier
        let scope = owner.scoped(id)

        if api.hasPrefix("setting.") {
            // A browser setting (chrome.privacy…) belongs to the family its
            // name starts with, and only an extension that asked for that
            // family may read or change it, as in Chrome.
            let name = api.split(separator: ":", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
            let family = String(name.prefix(while: { $0 != "." }))
            guard !family.isEmpty, allowed(id, context: context).contains(family) else {
                throw Unsupported(what: "The extension never asked for \u{201C}\(family)\u{201D}")
            }
            return try setting(api, first as? [String: Any] ?? [:], extension: id, owner: owner)
        }

        // What leaves this app is answered here, not in the injected script:
        // the shim runs beside the extension's own code, so its checks stop
        // only the honest. A family this extension never asked for is an
        // error, the way Chrome answers a call to an API it lacks.
        // `tabs.describe` is the one call inside a family WebKit does own
        // where the permission guards reading a tab rather than moving or
        // selecting it. WebKit keeps that permission, optional grants
        // included, so it is asked.
        if api == "tabs.describe", !context.hasPermission(.tabs) {
            throw Unsupported(what: "The extension never asked for \u{201C}tabs\u{201D}")
        }
        if let needed = gates[family(of: api)], !allowed(id, context: context).contains(needed) {
            throw Unsupported(what: "The extension never asked for \u{201C}\(needed)\u{201D}")
        }

        switch api {
        // MARK: bookmarks
        case "bookmarks.getTree":
            return [root(browser.bookmarks.roots)]
        case "bookmarks.getSubTree":
            guard let key = first as? String else { return [] }
            if key == "0" { return [root(browser.bookmarks.roots)] }
            if key == "1" { return [bar(browser.bookmarks.roots)] }
            return find(key, in: browser.bookmarks.roots).map { [node($0.node, parent: $0.parent, index: $0.index, deep: true)] } ?? []
        case "bookmarks.getChildren":
            let key = first as? String ?? "1"
            if key == "0" { return [bar(browser.bookmarks.roots, deep: false)] }
            let kids = key == "1" ? browser.bookmarks.roots : (find(key, in: browser.bookmarks.roots)?.node.children ?? [])
            return kids.enumerated().map { node($1, parent: key, index: $0, deep: false) }
        case "bookmarks.get":
            let keys = (first as? [String]) ?? (first as? String).map { [$0] } ?? []
            // The root and the bar answer too: every top-level bookmark names
            // "1" as its parent, and sync extensions such as Floccus walk
            // parentId up with get until a node has none.
            // An id that names nothing is an error, as in Chrome, not an empty
            // answer: Floccus asks for Firefox's "root________" and falls back
            // to getTree only when that fails.
            return try keys.map { key in
                if key == "0" { return root(browser.bookmarks.roots, deep: false) }
                if key == "1" { return bar(browser.bookmarks.roots, deep: false) }
                guard let hit = find(key, in: browser.bookmarks.roots) else {
                    throw Unsupported(what: "Can't find bookmark for id.")
                }
                return node(hit.node, parent: hit.parent, index: hit.index, deep: false)
            }
        case "bookmarks.getRecent":
            // Never below none: suffix() stops the app on a negative length.
            let count = max(0, (first as? Int) ?? 10)
            return flat(browser.bookmarks.roots).filter { !$0.node.isFolder }.suffix(count).reversed()
                .map { node($0.node, parent: $0.parent, index: $0.index, deep: false) }
        case "bookmarks.search":
            let query = (first as? String) ?? ((first as? [String: Any])?["query"] as? String) ?? ""
            let wantURL = (first as? [String: Any])?["url"] as? String
            let wantTitle = (first as? [String: Any])?["title"] as? String
            let words = query.lowercased().split(separator: " ").map(String.init)
            return flat(browser.bookmarks.roots).filter { hit in
                let n = hit.node
                if let wantURL, n.url != wantURL { return false }
                if let wantTitle, n.title != wantTitle { return false }
                let hay = (n.title + " " + (n.url ?? "")).lowercased()
                return words.allSatisfy { hay.contains($0) }
            }.map { node($0.node, parent: $0.parent, index: $0.index, deep: false) }
        case "bookmarks.create":
            let spec = first as? [String: Any] ?? [:]
            let title = spec["title"] as? String ?? ""
            let parent = (spec["parentId"] as? String).flatMap(UUID.init(uuidString:))
            let index = spec["index"] as? Int
            let made: Bookmark
            if let url = (spec["url"] as? String).flatMap(URL.init(string:)) {
                made = browser.bookmarks.insert(.site(title, url), into: parent, at: index)
            } else {
                made = browser.bookmarks.insert(.folder(title, []), into: parent, at: index)
            }
            return find(made.id.uuidString, in: browser.bookmarks.roots).map { node($0.node, parent: $0.parent, index: $0.index, deep: false) }
        case "bookmarks.update":
            guard let key = first as? String, let uuid = UUID(uuidString: key) else { throw Unsupported(what: "No such bookmark") }
            let changes = args.count > 1 ? args[1] as? [String: Any] ?? [:] : [:]
            browser.bookmarks.update(uuid, title: changes["title"] as? String, url: changes["url"] as? String)
            return find(key, in: browser.bookmarks.roots).map { node($0.node, parent: $0.parent, index: $0.index, deep: false) }
        case "bookmarks.move":
            guard let key = first as? String, let uuid = UUID(uuidString: key) else { throw Unsupported(what: "No such bookmark") }
            let spec = (args.count > 1 ? args[1] as? [String: Any] : nil) ?? [:]
            // No parent named keeps it in the folder it is in, as in Chrome;
            // "1", the bar, is the top level.
            let target = (spec["parentId"] as? String).map(UUID.init(uuidString:)) ?? browser.bookmarks.parent(of: uuid)
            browser.bookmarks.move(uuid, into: target, at: spec["index"] as? Int)
            return find(key, in: browser.bookmarks.roots).map { node($0.node, parent: $0.parent, index: $0.index, deep: false) }
        case "bookmarks.remove", "bookmarks.removeTree":
            guard let key = first as? String, let uuid = UUID(uuidString: key) else { throw Unsupported(what: "No such bookmark") }
            browser.bookmarks.remove(uuid)
            return nil

        // MARK: history
        case "history.search":
            let spec = first as? [String: Any] ?? [:]
            let text = spec["text"] as? String ?? ""
            let start = (spec["startTime"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
                ?? Date().addingTimeInterval(-24 * 3600)
            let end = (spec["endTime"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } ?? .distantFuture
            // Never below none: prefix() stops the app on a negative length.
            let limit = max(0, spec["maxResults"] as? Int ?? 100)
            // Already newest first.
            return Array(browser.history.everything(matching: text)
                .lazy
                .filter { $0.last >= start && $0.last <= end }
                .prefix(limit)
                .map(visit))
        case "history.getVisits":
            let url = (first as? [String: Any])?["url"] as? String ?? ""
            guard let trace = browser.history.trace(at: url) else { return [[String: Any]]() }
            return [["id": trace.key, "visitId": "1", "visitTime": trace.last.timeIntervalSince1970 * 1000,
                     "referringVisitId": "0", "transition": "link"]]
        case "history.addUrl":
            if let url = ((first as? [String: Any])?["url"] as? String).flatMap(URL.init(string:)) {
                browser.history.record(url, title: "")
            }
            return nil
        case "history.deleteUrl":
            let url = (first as? [String: Any])?["url"] as? String ?? ""
            browser.history.forget(at: url)
            return nil
        case "history.deleteRange":
            let spec = first as? [String: Any] ?? [:]
            let start = Date(timeIntervalSince1970: (spec["startTime"] as? Double ?? 0) / 1000)
            let end = Date(timeIntervalSince1970: (spec["endTime"] as? Double ?? 0) / 1000)
            browser.history.forget(from: start, to: end)
            return nil
        case "history.deleteAll":
            browser.history.forget()
            // As Clear History does: the pages icons were kept for go too.
            Favicons.shared.forgetAll()
            Shared.forgetDownloadAddresses(of: browser.profileID)
            return nil

        // MARK: downloads
        case "downloads.download":
            let spec = first as? [String: Any] ?? [:]
            guard let url = (spec["url"] as? String).flatMap(URL.init(string:)) else { throw Unsupported(what: "No url to download") }
            guard let web = ExtensionShims.downloadPage(active: browser.active, tabs: browser.tabs) else {
                throw Unsupported(what: "No page to download through")
            }
            if let name = spec["filename"] as? String, !name.isEmpty {
                // A name it asks for, which may carry folders: as in Chrome,
                // they are made inside Downloads (Browser.downloadPath).
                browser.namedDownloads[url] = name
            }
            owner.askedDownloads[url] = id
            let download = await web.startDownload(using: URLRequest(url: url))
            browser.keep(download)
            return browser.loot.kept.count + 1
        case "downloads.search":
            return browser.loot.kept.enumerated().map { index, keep in
                ["id": index + 1, "url": keep.url.absoluteString, "finalUrl": keep.url.absoluteString,
                 "filename": keep.path, "state": "complete", "exists": keep.stillThere,
                 "startTime": ISO8601DateFormatter().string(from: keep.date), "mime": ""] as [String: Any]
            }
        case "downloads.open", "downloads.show":
            guard let index = first as? Int, browser.loot.kept.indices.contains(index - 1) else { return nil }
            let keep = browser.loot.kept[index - 1]
            if api == "downloads.open" {
                // As in Chrome, opening asks for its own permission; and only
                // a file this extension downloaded itself, not any of yours.
                guard allowed(id, context: context).contains("downloads.open") else {
                    throw Unsupported(what: "The extension never asked for \u{201C}downloads.open\u{201D}")
                }
                // Only when you have just done something in it, as Chrome
                // asks: never on its own, from its worker.
                guard Extensions.justUsed(scope) else {
                    throw Unsupported(what: "downloads.open() may only be called in response to a user gesture.")
                }
                guard owner.ownDownloads[id]?.contains(keep.path) == true else {
                    throw Unsupported(what: "Only a download this extension started can be opened by it")
                }
                browser.loot.open(keep)
            } else {
                browser.loot.reveal(keep)
            }
            return nil
        case "downloads.showDefaultFolder":
            NSWorkspace.shared.open(browser.downloadsFolder)
            return nil
        case "downloads.erase":
            return []
        case "downloads.pause", "downloads.resume", "downloads.cancel", "downloads.removeFile", "downloads.getFileIcon":
            throw Unsupported(what: "\(api) isn't available in Search yet")

        // MARK: side panel — the window's, beside the page (SidePanel.swift)
        case "sidePanel.setOptions":
            let options = first as? [String: Any] ?? [:]
            if let tab = options["tabId"] as? Int {
                var kept = panelTabs[scope]?[tab] ?? (nil, nil)
                if let path = options["path"] as? String { kept.path = path }
                if let enabled = options["enabled"] as? Bool { kept.enabled = enabled }
                panelTabs[scope, default: [:]][tab] = kept
            } else {
                if let path = options["path"] as? String { panelPath[scope] = path }
                if let enabled = options["enabled"] as? Bool {
                    if enabled { panelOff.remove(scope) } else { panelOff.insert(scope) }
                }
            }
            // Turned off while it is up: it goes, as in Chrome.
            if options["enabled"] as? Bool == false {
                for browser in owner.browsers {
                    if case .page(let shown, _, _) = browser.sidePanel, shown == id { browser.closeSidePanel() }
                }
            }
            return nil
        case "sidePanel.getOptions":
            let tab = (first as? [String: Any])?["tabId"] as? Int
            let own = tab.flatMap { panelTabs[scope]?[$0] }
            return ["enabled": own?.enabled ?? !panelOff.contains(scope),
                    "path": own?.path ?? panelPath[scope] ?? defaultPanel(context) ?? ""]
        case "sidePanel.setPanelBehavior":
            if let on = (first as? [String: Any])?["openPanelOnActionClick"] as? Bool {
                if on { panelOnClick.insert(scope) } else { panelOnClick.remove(scope) }
            }
            return nil
        case "sidePanel.getPanelBehavior":
            return ["openPanelOnActionClick": panelOnClick.contains(scope)]
        case "sidePanel.placed":
            if let number = first as? Int, let tab = located(args.dropFirst().first, context: context, owner: owner) {
                panelTabIDs[scope, default: [:]][number] = tab.id
            }
            return nil
        case "sidePanel.open":
            // For a tab, its own page when it was given one, and the panel
            // goes with that tab; otherwise the window's.
            let tab = (first as? [String: Any])?["tabId"] as? Int
            let own = tab.flatMap { panelTabs[scope]?[$0] }
            guard own?.enabled ?? !panelOff.contains(scope),
                  let path = own?.path ?? panelPath[scope] ?? defaultPanel(context),
                  let url = ExtensionShims.page(path, in: context), let browser = owner.browser
            else { throw Unsupported(what: "No active side panel for this extension") }
            // The tab asked for, when it is one the panel was set for: up
            // now if that tab is in front, else waiting on it, to come up
            // when it is, as Chrome does; never over the tab in front (idea
            // 643).
            let target = own?.path == nil ? nil : tab.flatMap { panelTabIDs[scope]?[$0] }
            let home = target.flatMap { target in owner.browsers.first { $0.tabs.contains { $0.id == target } } } ?? browser
            if let target, home.activeID != target {
                SidePanelPages.shared.bind(.page(extensionID: id, url: url, tab: target), to: target, in: home)
                return nil
            }
            // The panel, or, if it can't be made, the page as a tab of its
            // own, as before there was a panel to put it in. Beside a
            // private tab it may not see, nothing opens at all.
            if home.showSidePanel(context, url: url, for: own?.path != nil ? home.activeID : nil) == .noPanel {
                home.open(url, foreground: true)
            }
            return nil
        case "sidePanel.close":
            for browser in owner.browsers {
                if case .page(let shown, _, _) = browser.sidePanel, shown == id { browser.closeSidePanel() }
            }
            return nil

        // MARK: offscreen — a page with a DOM for a worker that has none
        // MARK: capture — a stream id for the worker's chooseDesktopMedia
        case "capture.grant":
            return await ExtensionCapture.shared.grant(for: context)

        case "offscreen.createDocument":
            guard let path = (first as? [String: Any])?["url"] as? String
            else { throw Unsupported(what: "No page for the offscreen document") }
            let reasons = (first as? [String: Any])?["reasons"] as? [String] ?? []
            try await ExtensionOffscreen.create(path, reasons: reasons, for: context)
            return nil
        case "offscreen.closeDocument":
            ExtensionOffscreen.close(for: scope)
            return nil
        case "offscreen.hasDocument":
            return ExtensionOffscreen.hasDocument(for: scope)
        case "offscreen.sendMessage":
            guard args.count == 3, let token = first as? String,
                  let sender = args[2] as? [String: Any] else { return ["handled": false] }
            return try await ExtensionOffscreen.send(args[1], sender: sender, token: token, for: scope)

        // MARK: fonts — what the Mac has; the page's own fonts stay the page's
        case "fontSettings.getFontList":
            return NSFontManager.shared.availableFontFamilies.map { ["fontId": $0, "displayName": $0] }
        case "fontSettings.getFont":
            return ["fontId": "", "levelOfControl": "not_controllable"]
        case "fontSettings.getDefaultFontSize":
            return ["pixelSize": 16, "levelOfControl": "not_controllable"]
        case "fontSettings.getDefaultFixedFontSize":
            return ["pixelSize": 13, "levelOfControl": "not_controllable"]
        case "fontSettings.getMinimumFontSize":
            return ["pixelSize": 0, "levelOfControl": "not_controllable"]
        case _ where api.hasPrefix("fontSettings.set") || api.hasPrefix("fontSettings.clear"):
            return nil

        // MARK: management — itself for anyone; the others, as in Chrome,
        // only with "management" (#1431)
        case "management.getSelf":
            return await managementInfo(id, owner: owner)
        case "management.get":
            let asked = first as? String ?? id
            guard asked == id || allowed(id, context: context).contains("management") else {
                throw Unsupported(what: "The extension never asked for \u{201C}management\u{201D}")
            }
            guard owner.installed.contains(where: { $0.id == asked }) else {
                throw Unsupported(what: "Failed to find extension with id \(asked).")
            }
            return await managementInfo(asked, owner: owner)
        case "management.getAll":
            guard allowed(id, context: context).contains("management") else {
                throw Unsupported(what: "The extension never asked for \u{201C}management\u{201D}")
            }
            var all: [[String: Any]] = []
            for item in owner.installed { all.append(await managementInfo(item.id, owner: owner)) }
            return all
        case "management.setEnabled", "management.uninstallSelf":
            throw Unsupported(what: "Extensions are turned on and off in Settings › Extensions")

        // MARK: language
        case "i18n.detectLanguage":
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(first as? String ?? "")
            let guesses = recognizer.languageHypotheses(withMaximum: 3)
            return ["isReliable": (guesses.values.max() ?? 0) > 0.6,
                    "languages": guesses.sorted { $0.value > $1.value }.map { ["language": $0.key.rawValue, "percentage": Int($0.value * 100)] }]
        case "runtime.getContexts":
            // The extension's own pages that Chrome would list: its worker,
            // its popup while it is up, its offscreen document. Bitwarden
            // asks for these to know where to send its messages.
            let filter = first as? [String: Any] ?? [:]
            let types = filter["contextTypes"] as? [String]
            let urls = filter["documentUrls"] as? [String]
            var found: [[String: Any]] = []
            func add(_ type: String, _ url: URL?) {
                guard types == nil || types!.contains(type) else { return }
                let address = url?.absoluteString ?? ""
                guard urls == nil || urls!.contains(address) else { return }
                found.append([
                    "contextType": type, "contextId": "\(id)-\(type)", "tabId": -1, "windowId": -1,
                    "frameId": type == "BACKGROUND" ? -1 : 0, "documentUrl": address,
                    "documentOrigin": url.map { "\($0.scheme ?? "")://\($0.host ?? "")" } ?? "",
                    "incognito": false,
                ])
            }
            if context.webExtension.hasBackgroundContent {
                let manifest = context.webExtension.manifest["background"] as? [String: Any] ?? [:]
                let script = manifest["service_worker"] as? String ?? manifest["page"] as? String
                add("BACKGROUND", script.map { context.baseURL.appendingPathComponent($0) })
            }
            if ExtensionPopup.shared.owner === owner, ExtensionPopup.shared.extensionID == id { add("POPUP", ExtensionPopup.shared.view?.url) }
            // Its panel, in each window that has it up. Not bound to one tab
            // in what is said here (-1), which Chrome's panel opened for the
            // whole window says too.
            for browser in owner.browsers {
                guard case .page(let owner, _, _) = browser.sidePanel, owner == id,
                      let url = SidePanelPages.shared.web(in: browser)?.url else { continue }
                add("SIDE_PANEL", url)
            }
            found += ExtensionOffscreen.contexts(for: scope, matching: filter)
            return found

        // MARK: notifications — the Mac's own
        case "notifications.create":
            let named = first as? String
            let options = (named == nil ? first : (args.count > 1 ? args[1] : nil)) as? [String: Any] ?? [:]
            let key = named ?? UUID().uuidString
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            let content = UNMutableNotificationContent()
            content.title = options["title"] as? String ?? (context.webExtension.displayName ?? "")
            content.body = options["message"] as? String ?? ""
            content.subtitle = context.webExtension.displayName ?? ""
            try? await center.add(UNNotificationRequest(identifier: "\(id).\(key)", content: content, trigger: nil))
            return key
        case "notifications.clear":
            if let key = first as? String {
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["\(id).\(key)"])
            }
            return true
        case "notifications.getAll":
            return [String: Any]()
        case "notifications.getPermissionLevel":
            return "granted"
        case "notifications.update":
            return false

        // MARK: speech
        case "tts.speak":
            let options = (args.count > 1 ? args[1] : nil) as? [String: Any] ?? [:]
            if !(options["enqueue"] as? Bool ?? false) { speaker.stopSpeaking(at: .immediate) }
            let utterance = AVSpeechUtterance(string: first as? String ?? "")
            if let voice = options["voiceName"] as? String {
                utterance.voice = voices().first { $0.name == voice }?.voice
            }
            if utterance.voice == nil, let lang = options["lang"] as? String { utterance.voice = AVSpeechSynthesisVoice(language: lang) }
            if let rate = options["rate"] as? Double { utterance.rate = pace(rate) }
            speaker.speak(utterance)
            return nil
        case "tts.stop":
            speaker.stopSpeaking(at: .immediate)
            return nil
        case "tts.pause":
            speaker.pauseSpeaking(at: .immediate)
            return nil
        case "tts.resume":
            speaker.continueSpeaking()
            return nil
        case "tts.isSpeaking":
            return speaker.isSpeaking
        case "tts.getVoices":
            return voices().map { name, voice -> [String: Any] in
                ["voiceName": name, "lang": voice.language, "remote": false, "eventTypes": ["start", "end"]]
            }

        // MARK: the worker, up before a page talks to it
        case "background.observe":
            guard owner.contexts[id] === context, context.isLoaded else { return nil }
            return await owner.recovery.observe(id, generation: first as? Int ?? 0, token: args.dropFirst().first as? String ?? "")
        case "background.unobserve":
            guard owner.contexts[id] === context else { return nil }
            owner.recovery.cancel(id, token: first as? String ?? "")
            return nil
        case "background.wake":
            guard context.webExtension.hasBackgroundContent else { return nil }
            // WebKit sometimes fails to start a worker again after unloading
            // it, and then never tries again: every message waits for ever.
            // Tried twice more, then the extension is taken up afresh.
            for attempt in 0..<3 {
                guard await Extensions.startBackground(of: context) != nil else {
                    owner.workerStarted(id)
                    return nil
                }
                if attempt < 2 { try? await Task.sleep(for: .milliseconds(400)) }
            }
            owner.revive(id, because: "its worker wouldn't start")
            return nil
        // What WebKit's "install" really is (see Extensions.installReason):
        // "install", "update", or nothing to tell.
        case "background.installReason":
            return owner.installReason(id) ?? NSNull()
        // A page found the worker gone though WebKit believes it runs (see
        // the shim's ping).
        case "background.revive":
            return owner.revive(id, because: "its worker stopped answering", checkFirst: false)

        // MARK: session rules kept as dynamic ones (see the shim)
        // "given": this load's set has been given. "kept": whether any are
        // kept now, given with it or apart. "spilled": none are kept again
        // this load. "state": whether this load's set has been given, how
        // many seconds ago the extension loaded, and whether it spilled.
        case "dnr.session":
            if first as? String == "spilled" {
                owner.sessionRulesSpilled.insert(id)
                return nil
            }
            if first as? String == "given" { owner.sessionRulesGiven.insert(id) }
            if first as? String == "given" || first as? String == "kept" {
                owner.keepsSessionRules(id, args.dropFirst().first as? Bool ?? false)
                return nil
            }
            return ["given": owner.sessionRulesGiven.contains(id),
                    "age": owner.loadedAt[id].map { Date().timeIntervalSince($0) } ?? 0,
                    "spilled": owner.sessionRulesSpilled.contains(id)]

        // The request-header rules of its manifest's rulesets, by ruleset
        // (see staticHeaderRules); the shim keeps those of the enabled ones.
        case "dnr.staticHeaderRules":
            let manifest = context.webExtension.manifest
            let version = context.webExtension.version ?? ""
            if let kept = staticHeaders[id], kept.version == version { return kept.sets }
            let folder = owner.package(id)
            nonisolated(unsafe) let given = manifest
            let sets = await Task.detached { staticHeaderRules(given, in: folder) }.value
            staticHeaders[id] = (version, sets)
            return sets

        // MARK: what went wrong inside
        case "debug.error":
            owner.noteError(first as? String ?? "?", for: id)
            return nil
        case "memory.rulesBuilt":
            Trim.rulesBuilt()
            return nil

        // MARK: its own pages, for clients.matchAll() (see the shim)
        case "clients.pages":
            var pages: [[String: Any]] = []
            if ExtensionPopup.shared.owner === owner, let popup = ExtensionPopup.shared.client(of: id) { pages.append(popup) }
            for tab in browser.tabs where owner.seen(tab, for: context) {
                guard let web = tab.built, let url = web.url, Browser.extensionHost(of: url) == id else { continue }
                let shown = tab.id == browser.activeID && web.window?.occlusionState.contains(.visible) == true
                pages.append(["id": tab.id.uuidString, "url": url.absoluteString, "visible": shown, "focused": shown && web.window?.isKeyWindow == true])
            }
            // Its offscreen document too, as Chrome lists it.
            if let url = ExtensionOffscreen.url(for: scope) { pages.append(["id": "offscreen", "url": url.absoluteString, "visible": false, "focused": false]) }
            return pages

        // MARK: the button's popup
        case "action.popup":
            let path = first as? String ?? ""
            let index = args.dropFirst().first as? Int ?? -1
            let visible = owner.windowTabs(for: context)
            if index >= 0, visible.indices.contains(index) {
                popups[scope, default: [:]][visible[index].id.uuidString] = path
            } else {
                popups[scope, default: [:]]["*"] = path
                popups[scope] = popups[scope]?.filter { $0.key == "*" }
            }
            return nil

        case "action.open":
            guard owner.openPopup(for: context) else { throw Unsupported(what: "Failed to open popup.") }
            return nil

        // MARK: script injection and user scripts
        // Which load of the extension a worker just started again belongs
        // to, for the files it injects as it starts (see the shim's
        // executeScript): a frame that ran them in this load isn't sent them
        // again. Nil while you have just used the extension, whose click
        // may mean to run a file once more, and once it is unloaded.
        case "scripting.repeat":
            let used = [Extensions.clicked[scope], Extensions.pressed[scope], Extensions.touched[scope]].compactMap { $0 }.max()
            guard owner.contexts[id] === context, context.isLoaded, used.map({ Date().timeIntervalSince($0) >= 10 }) ?? true,
                  let loaded = owner.loadedAt[id] else { return nil }
            return String(loaded.timeIntervalSinceReferenceDate)
        case "scripting.file":
            return try scriptingFile(first as? String ?? "", arguments: args.dropFirst().first as? [Any] ?? [], in: owner.package(id))
        case "userScripts.file":
            return try userScriptFile(first as? [String: Any] ?? [:], in: owner.package(id))
        case "userScripts.list":
            return (try? JSONSerialization.jsonObject(with: Data(contentsOf: owner.package(id).appendingPathComponent("_search/userscripts.json")))) ?? []
        case "userScripts.save":
            let folder = owner.package(id).appendingPathComponent("_search", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let scripts = first as? [[String: Any]] ?? []
            try JSONSerialization.data(withJSONObject: scripts).write(to: folder.appendingPathComponent("userscripts.json"), options: .atomic)
            // Files no saved script is written in any more, once a moment
            // has passed — one being injected right now is left alone.
            let keep = Set(scripts.compactMap { try? userScriptFile($0, in: owner.package(id)) }.map { URL(fileURLWithPath: $0).lastPathComponent })
            for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            where file.lastPathComponent.hasPrefix("us-") && !keep.contains(file.lastPathComponent) {
                let age = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { -$0.timeIntervalSinceNow } ?? 999
                if age > 60 { try? FileManager.default.removeItem(at: file) }
            }
            return nil
        case "userScripts.world", "userScripts.worlds":
            let url = owner.package(id).appendingPathComponent("_search/worlds.json")
            var worlds = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [[String: Any]] ?? []
            if api == "userScripts.worlds" { return worlds }
            let props = first as? [String: Any] ?? [:]
            let world = props["worldId"] as? String ?? ""
            worlds.removeAll { ($0["worldId"] as? String ?? "") == world }
            if props["reset"] as? Bool != true { worlds.append(props) }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: worlds).write(to: url, options: .atomic)
            return nil

        // MARK: permissions Search grants itself
        case "permissions.granted":
            return owner.defaults.stringArray(forKey: "extensions.granted.\(id)") ?? []
        case "permissions.request":
            let wanted = (first as? [String]) ?? []
            // As in Chrome: only what the manifest named, as a permission or
            // an optional one. What was agreed to at install still describes
            // the extension; it can't ask later for something it never named.
            let manifest = context.webExtension.manifest
            let named = Set(((manifest["permissions"] as? [Any] ?? []) + (manifest["optional_permissions"] as? [Any] ?? [])).compactMap { $0 as? String })
            guard wanted.allSatisfy(named.contains) else {
                throw Unsupported(what: "Only permissions specified in the manifest may be requested.")
            }
            // Those Chrome grants without a word, having nothing to warn of.
            let silent: Set<String> = ["tabGroups", "sidePanel", "offscreen", "idle", "power", "fontSettings", "search",
                                       "system.cpu", "system.memory", "system.display", "favicon"]
            let names = wanted.map { $0.replacingOccurrences(of: ".", with: " ") }.joined(separator: ", ")
            let yes = wanted.allSatisfy(silent.contains) ? true : await owner.ask(more: names, context: context)
            guard yes else { return false }
            let had = owner.defaults.stringArray(forKey: "extensions.granted.\(id)") ?? []
            owner.defaults.set(Array(Set(had + wanted)).sorted(), forKey: "extensions.granted.\(id)")
            return true
        case "permissions.confirmAllHosts", "permissions.afterClick":
            // permissions.request for WebKit's own permissions and sites,
            // made from a click on the extension's button whose moment
            // WebKit lost while the shim filled in the tab it was given
            // (see `mend`). Only within seconds of that click, once, and
            // only what the manifest names, asked as WebKit would ask it.
            // A click or key in one of the extension's own pages counts too
            // (its options page in a tab, its popup): Chrome treats that as
            // the user gesture, and WebKit loses it as soon as the page
            // awaits anything before calling permissions.request.
            if api == "permissions.confirmAllHosts" {
                guard let names = first as? [String], names.isEmpty,
                      let patterns = args.dropFirst().first as? [String], !patterns.isEmpty,
                      patterns.allSatisfy({ (try? WKWebExtension.MatchPattern(string: $0))?.matchesAllHosts == true }) else {
                    throw Unsupported(what: "No pending request for all websites.")
                }
                let held = context.grantedPermissionMatchPatterns.keys
                if patterns.allSatisfy({ value in
                    guard let pattern = try? WKWebExtension.MatchPattern(string: value) else { return false }
                    return held.contains { $0.matchesAllHosts && $0.matches(pattern) }
                }) { return true }
                // WebKit's mark for an all-sites request it put off is kept
                // with no date: taken as pending only within 10 s of a real
                // click or key, in a page or in the extension's own.
                let when = [owner.pageTouched, Extensions.clicked[scope], Extensions.touched[scope]].compactMap { $0 }.max()
                guard context.hasRequestedOptionalAccessToAllHosts, let when, Date().timeIntervalSince(when) <= 10 else {
                    context.hasRequestedOptionalAccessToAllHosts = false
                    throw Unsupported(what: "No pending request for all websites.")
                }
                context.hasRequestedOptionalAccessToAllHosts = false
                owner.pageTouched = nil
            } else {
                let when = [Extensions.clicked[scope], Extensions.touched[scope]].compactMap { $0 }.max()
                guard let when, Date().timeIntervalSince(when) < 10 else {
                    throw Unsupported(what: "Invalid call to permissions.request(). Must be called during a user gesture.")
                }
                Extensions.clicked[scope] = nil
                Extensions.touched[scope] = nil
                context.hasRequestedOptionalAccessToAllHosts = false
            }
            let found = context.webExtension
            let wanted = ((first as? [String]) ?? []).map { WKWebExtension.Permission(rawValue: $0) }
            let origins = ((args.dropFirst().first as? [String]) ?? []).compactMap { try? WKWebExtension.MatchPattern(string: $0) }
                .filter { !Extensions.withheld($0) }
            let named = found.requestedPermissions.union(found.optionalPermissions)
            // Sites as the manifest names them, optional ones included —
            // which allRequestedMatchPatterns leaves out.
            let places = found.allRequestedMatchPatterns.union(found.optionalPermissionMatchPatterns)
            // A manifest wildcard permits asking for an individual site, not
            // just the literal pattern. Match in that direction only, as
            // WebKit does for permissions.request, with host paths ignored.
            guard wanted.allSatisfy(named.contains), origins.allSatisfy({ origin in
                places.contains { $0.matches(origin, options: .ignorePaths) }
            }) else {
                throw Unsupported(what: "Only permissions specified in the manifest may be requested.")
            }
            let missing = wanted.filter { context.permissionStatus(for: $0) != .grantedExplicitly }
            let unreached = origins.filter { pattern in
                if api == "permissions.confirmAllHosts" {
                    return !context.grantedPermissionMatchPatterns.keys.contains { $0.matchesAllHosts && $0.matches(pattern) }
                }
                let status = context.permissionStatus(for: pattern)
                if status == .grantedExplicitly || status == .grantedImplicitly { return false }
                if status == .deniedExplicitly || status == .deniedImplicitly { return true }
                if context.deniedPermissionMatchPatterns.keys.contains(where: { !$0.matchesAllHosts && $0.matches(pattern) }) { return true }
                // WebKit can report a named pattern as requested even when a wildcard grants it.
                return !context.currentPermissionMatchPatterns.contains { granted in
                    Extensions.covers(granted, pattern)
                }
            }
            guard !missing.isEmpty || !unreached.isEmpty else { return true }
            let every = unreached.contains { $0.matchesAllHosts || $0.matchesAllURLs }
            let sites = every ? "every website" : unreached.map(\.string).sorted().joined(separator: ", ")
            let question = unreached.isEmpty ? "asks for more access" : "wants to read and change \(sites)"
            let detail = missing.isEmpty ? "Until you remove the extension." : missing.map(\.rawValue).sorted().joined(separator: ", ")
            guard await owner.ask(question, detail: detail, context: context) else { return false }
            for permission in missing { context.setPermissionStatus(.grantedExplicitly, for: permission) }
            for pattern in unreached { Extensions.grant(pattern, in: context) }
            Extensions.fence(context)
            return true
        case "permissions.removeWebsites":
            // What fence() keeps of <all_urls> once it is given back, and
            // <all_urls> itself: both, and exactly those, so a host the
            // manifest names stays. Taken out of the granted list as it is:
            // WebKit's own "unknown" leaves *://*/* granted beside a named
            // host (AllURLsRemovalTests), and its permissions.remove takes
            // the named hosts too.
            //
            // Taken out of the list, WebKit leaves the content scripts it
            // put in for every website, and the extension went on running
            // everywhere (#705): built again from what is left.
            let everything: Set<String> = ["<all_urls>", "*://*/*"]
            let held = context.grantedPermissionMatchPatterns
            let left = held.filter { !everything.contains($0.key.string) }
            guard left.count != held.count else { return true }
            context.grantedPermissionMatchPatterns = left
            Extensions.rebuildScripts(context)
            return true
        case "permissions.remove":
            let gone = Set((first as? [String]) ?? [])
            let had = owner.defaults.stringArray(forKey: "extensions.granted.\(id)") ?? []
            owner.defaults.set(had.filter { !gone.contains($0) }, forKey: "extensions.granted.\(id)")
            return true

        // MARK: clipboard for hidden or framed extension pages (#2311)
        case "clipboard.writeText", "clipboard.writeHTML":
            let text = first as? String ?? ""
            // writeHTML: the text, the HTML, then the token.
            let rest = args.dropFirst()
            let html = api == "clipboard.writeHTML" ? rest.first as? String : nil
            let token = (api == "clipboard.writeHTML" ? rest.dropFirst().first : rest.first) as? String ?? ""
            let hasWrite = context.hasPermission(.clipboardWrite) || allowed(id, context: context).contains("clipboardWrite")
            try await writeClipboard(
                text, html: html, id: id, token: token,
                hasWritePermission: hasWrite, activeShy: browser.active?.shy == true,
                context: context, owner: owner
            )
            return nil
        case "clipboard.readText":
            let name = context.webExtension.displayName ?? "An extension"
            let token = first as? String ?? ""
            let hasApprovedRead = hasApprovedClipboardRead(id, owner: owner)
            return try await readClipboard(
                id: id, token: token, hasApprovedRead: hasApprovedRead,
                context: context, owner: owner
            ) {
                await owner.ask(
                    "wants to read your clipboard",
                    detail: "Allow \u{201C}\(name)\u{201D} to read text on your clipboard when you press a key or click? Search remembers your choice until you remove the extension.",
                    context: context
                )
            }

        // MARK: tabs, by where they are in the row
        case "tabs.describe":
            let places: [Any] = first as? [Any] ?? []
            return places.map { place -> Any in
                guard let tab = located(place, context: context, owner: owner) else { return NSNull() }
                // Another extension's page stays blank, as WebKit keeps it
                // (see the refusal in Extensions.load); its own are its own.
                if let url = tab.address, let scheme = url.scheme?.lowercased(),
                   [Extensions.scheme, Extensions.formerScheme].contains(scheme), url.host() != id {
                    return ["url": "", "title": ""]
                }
                var described: [String: Any] = ["url": tab.address?.absoluteString ?? "", "title": tab.title]
                if let icon = favIconURL(tab) { described["favIconUrl"] = icon }
                return described
            }
        // Which of these places hold a private tab, for the shim's incognito
        // (`privacy` in the script); with no places, whether this extension
        // sees any. Only tabs it sees are found, so one not let in learns
        // nothing.
        case "tabs.private":
            guard let places = first as? [Any] else {
                return owner.browsers.contains { $0.tabs.contains { $0.shy && owner.seen($0, for: context) } }
            }
            // A place that finds no tab says so (null), for a caller that
            // has to count "not known" as private (see inPrivateTab).
            return places.map { place -> Any in located(place, context: context, owner: owner).map { $0.shy } ?? NSNull() }
        case "tabs.move", "tabs.discard", "tabs.activate":
            guard let tab = located(first, context: context, owner: owner), let browser = owner.browser(of: tab) else { throw Unsupported(what: "No tab there") }
            let visible = owner.visibleTabs(of: browser, for: context)
            switch api {
            case "tabs.move":
                let wanted = args.dropFirst().first as? Int ?? -1
                let target = visible[wanted < 0 || wanted >= visible.count ? visible.count - 1 : wanted]
                if let index = browser.tabs.firstIndex(where: { $0.id == target.id }) { browser.move(tab, to: index) }
            case "tabs.discard":
                if tab.id != browser.activeID { browser.sleep(tab) }
            default:
                browser.activateForExtension(tab)
            }
            return nil

        // MARK: search
        case "search.query":
            let spec = first as? [String: Any] ?? [:]
            // Words to search for, as in Chrome — never an address, file:
            // and data: included, which the address field would take.
            guard let url = browser.searchURL(for: spec["text"] as? String ?? "") else { return nil }
            switch spec["disposition"] as? String {
            case "NEW_TAB", "NEW_WINDOW": browser.open(url, foreground: true)
            default:
                guard browser.active.map({ owner.seen($0, for: context) }) ?? true else { throw Unsupported(what: "No tab there") }
                browser.visit(url)
            }
            return nil

        // MARK: idle
        case "idle.queryState":
            return ExtensionWatch.idleState(threshold: (first as? Double) ?? 60)
        case "idle.getAutoLockDelay":
            return 0

        // MARK: power
        case "power.requestKeepAwake":
            let display = (first as? String) == "display"
            if let old = awake[scope] { IOPMAssertionRelease(old) }
            var assertion: IOPMAssertionID = 0
            let kind = (display ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep) as CFString
            if IOPMAssertionCreateWithName(kind, IOPMAssertionLevel(kIOPMAssertionLevelOn), "An extension in Search" as CFString, &assertion) == kIOReturnSuccess {
                awake[scope] = assertion
            }
            return nil
        case "power.releaseKeepAwake":
            if let old = awake.removeValue(forKey: scope) { IOPMAssertionRelease(old) }
            return nil
        case "power.reportActivity":
            var assertion: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("An extension in Search" as CFString, kIOPMUserActiveLocal, &assertion)
            return nil

        // MARK: browsing data
        case "browsingData.settings":
            return ["options": ["since": 0], "dataToRemove": [:], "dataRemovalPermitted": [
                "cache": true, "cookies": true, "history": true, "downloads": true, "localStorage": true,
                "indexedDB": true, "serviceWorkers": true, "cacheStorage": true, "fileSystems": true, "webSQL": true,
            ]]
        case let api where api.hasPrefix("browsingData."):
            let options = first as? [String: Any] ?? [:]
            let what: [String: Bool]
            if api == "browsingData.remove" {
                what = (args.dropFirst().first as? [String: Any] ?? [:]).compactMapValues { $0 as? Bool }
            } else {
                let key = String(api.dropFirst("browsingData.remove".count))
                what = [key.prefix(1).lowercased() + key.dropFirst(): true]
            }
            try await clear(what, options: options, browser: browser)
            return nil

        // MARK: sessions — the tabs you closed
        case "sessions.getRecentlyClosed":
            // Never below none: prefix() stops the app on a negative length.
            let limit = max(0, (first as? [String: Any])?["maxResults"] as? Int ?? 25)
            return browser.ghosts.reversed().prefix(limit).map { ghost in
                ["lastModified": Int(Date().timeIntervalSince1970),
                 "tab": ["sessionId": ghost.id.uuidString, "url": ghost.url.absoluteString, "title": ghost.title,
                         "index": ghost.index, "windowId": 1, "active": false, "pinned": false, "highlighted": false,
                         "incognito": false, "selected": false, "discarded": false, "autoDiscardable": true, "groupId": -1]] as [String: Any]
            }
        case "sessions.getDevices":
            return []
        case "sessions.restore":
            let ghost = (first as? String).flatMap { key in browser.ghosts.first { $0.id.uuidString == key } } ?? browser.ghosts.last
            guard let ghost else { throw Unsupported(what: "Nothing to restore") }
            browser.reopen(ghost)
            return ["lastModified": Int(Date().timeIntervalSince1970),
                    "tab": ["url": ghost.url.absoluteString, "title": ghost.title, "index": ghost.index, "windowId": 1]]

        // MARK: top sites — the most visited in history
        case "topSites.get":
            var visits: [String: (url: URL, title: String, count: Int)] = [:]
            for trace in browser.history.everything() {
                guard let host = trace.url.host() else { continue }
                visits[host, default: (trace.url, trace.title, 0)].count += 1
            }
            return visits.values.sorted { $0.count > $1.count }.prefix(10).map {
                ["url": $0.url.absoluteString, "title": $0.title]
            }

        // MARK: reading list — none kept
        case "readingList.query":
            return []
        case "readingList.addEntry", "readingList.removeEntry", "readingList.updateEntry":
            throw Unsupported(what: "Search has no reading list")

        // MARK: system
        case "system.cpu.getInfo":
            #if arch(x86_64)
            let (arch, model) = ("x86_64", "Intel")
            #else
            let (arch, model) = ("arm64", "Apple silicon")
            #endif
            return ["numOfProcessors": ProcessInfo.processInfo.processorCount, "archName": arch,
                    "modelName": model, "features": [], "processors": [], "temperatures": []]
        case "system.memory.getInfo":
            return ["capacity": Double(ProcessInfo.processInfo.physicalMemory), "availableCapacity": Double(ProcessInfo.processInfo.physicalMemory) / 2]
        case "system.storage.getInfo":
            return []
        case "system.display.getInfo":
            return NSScreen.screens.enumerated().map { index, screen in
                let f = screen.frame, v = screen.visibleFrame
                return ["id": String(index), "name": screen.localizedName, "isPrimary": index == 0, "isInternal": index == 0,
                        "isEnabled": true, "dpiX": 96 * screen.backingScaleFactor, "dpiY": 96 * screen.backingScaleFactor,
                        "rotation": 0, "bounds": ["left": f.minX, "top": f.minY, "width": f.width, "height": f.height],
                        "workArea": ["left": v.minX, "top": v.minY, "width": v.width, "height": v.height]] as [String: Any]
            }

        // MARK: tab groups
        // Groups off in Settings › Tabs, an extension's groups are still
        // made and kept, as Chrome would, but the column shows no heading
        // for them, as for any group while they are off; turned on, they
        // are there. Claude in Chrome works only in a group of its own: a
        // refusal here left it unable to act on any tab. A group without a
        // tab is never shown.
        case "tabs.groups":
            let places: [Any] = first as? [Any] ?? []
            return places.map { place -> Int in
                guard let tab = located(place, context: context, owner: owner),
                      let home = owner.browser(of: tab), let group = home.group(of: tab) else { return -1 }
                return TabGroup.number(group)
            }
        // A group's number is the extension's in every window, as in
        // Chrome: one made in a window it opened is found from the window in
        // front too (#872).
        case "tabGroups.query":
            let spec = first as? [String: Any] ?? [:]
            return owner.browsers.flatMap(listedGroups).filter { group in
                (spec["title"] as? String).map { $0 == group.name } ?? true
                    && (spec["collapsed"] as? Bool).map { $0 == group.collapsed } ?? true
                    && (spec["color"] as? String).map { $0 == "grey" } ?? true
            }.map(chromeGroup)
        case "tabGroups.get":
            return chromeGroup(try listedGroup(first, owner: owner).group)
        case "tabGroups.update":
            let (group, browser) = try listedGroup(first, owner: owner)
            let props = args.dropFirst().first as? [String: Any] ?? [:]
            if let title = props["title"] as? String { browser.renameTabGroup(group.id, to: title) }
            if let collapsed = props["collapsed"] as? Bool, collapsed != group.collapsed { browser.toggleTabGroup(group.id) }
            return chromeGroup(browser.tabGroups.first { $0.id == group.id } ?? group)
        case "tabGroups.move":
            throw Unsupported(what: "Search can't move a tab group for an extension")
        case "tabs.group":
            let places: [Any] = first as? [Any] ?? []
            let tabs = places.compactMap { located($0, context: context, owner: owner) }
            guard !tabs.isEmpty else { throw Unsupported(what: "No tabs to group") }
            // A group is one window's, as in Chrome.
            guard let browser = owner.browser(of: tabs[0]), tabs.allSatisfy({ owner.browser(of: $0) === browser }) else {
                throw Unsupported(what: "Tabs from different windows can't share a group")
            }
            // Pins and private tabs are never in a group in Search.
            guard tabs.allSatisfy({ $0.pin == nil && !$0.shy }) else {
                throw Unsupported(what: "Pinned and private tabs can't be grouped")
            }
            let target: UUID
            if let number = args.dropFirst().first as? Int, number != -1 {
                target = try listedGroup(number, in: browser).id
            } else {
                // A new group, as its menu makes one, without its name to type.
                target = browser.addTabGroup(containing: tabs[0])
                browser.editingGroupID = nil
            }
            for tab in tabs { browser.move(tab, toGroup: target) }
            return TabGroup.number(target)
        case "tabs.ungroup":
            let places: [Any] = first as? [Any] ?? []
            for tab in places.compactMap({ located($0, context: context, owner: owner) }) {
                owner.browser(of: tab)?.move(tab, toGroup: nil)
            }
            return nil

        // MARK: identity
        case "identity.launchWebAuthFlow":
            let spec = first as? [String: Any] ?? [:]
            guard let url = (spec["url"] as? String).flatMap(URL.init(string:)) else { throw Unsupported(what: "No authorization url") }
            // As in Chrome, a flow is non-interactive unless it says otherwise:
            // run out of sight, it either comes straight back or fails.
            if spec["interactive"] as? Bool != true {
                let wait = (spec["timeoutMsForNonInteractive"] as? NSNumber).map { $0.doubleValue / 1000 }
                return try await ExtensionAuth.quietly(url, extension: id, browser: browser,
                                                       abortOnLoad: spec["abortOnLoadForNonInteractive"] as? Bool ?? true,
                                                       timeout: wait).absoluteString
            }
            return try await ExtensionAuth.run(url, extension: id, browser: browser) { [weak context] in
                guard let context, context.isLoaded, context.webExtension.hasBackgroundContent else { return }
                context.loadBackgroundContent { _ in }
            }.absoluteString
        case "identity.getProfileUserInfo":
            return ["email": "", "id": ""]
        case "identity.removeCachedAuthToken", "identity.clearAllCachedAuthTokens":
            return nil
        case "identity.getAuthToken":
            throw Unsupported(what: "getAuthToken needs a Google account signed into Chrome; this extension would need launchWebAuthFlow instead")

        default:
            throw Unsupported(what: "\(api) isn't available in Search")
        }
    }

    // MARK: - the side panel

    /// A function sent by an extension page inside a website's frame cannot
    /// survive the JSON message to its worker. Write it as a file for WebKit's
    /// scripting API, with its JSON arguments and final result intact.
    static func scriptingFile(_ function: String, arguments: [Any], in folder: URL) throws -> String {
        // A megabyte of source at most: a page gone wrong can't fill the
        // extension's folder with big files (Security).
        guard !function.isEmpty, function.utf8.count <= 1_000_000, JSONSerialization.isValidJSONObject(arguments),
              let data = try? JSONSerialization.data(withJSONObject: arguments),
              let args = String(data: data, encoding: .utf8)
        else { throw Unsupported(what: "Invalid script function or arguments") }
        let source = "(\(function))(...\(args))\n"
        let name = "script-" + SHA256.hash(data: Data(source.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() + ".js"
        let dir = folder.appendingPathComponent("_search", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: url.path) { try source.write(to: url, atomically: true, encoding: .utf8) }
        for old in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where old.lastPathComponent.hasPrefix("script-") && old != url {
            let age = (try? old.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { -$0.timeIntervalSinceNow } ?? 0
            if age > 60 { try? FileManager.default.removeItem(at: old) }
        }
        return "_search/" + name
    }

    /// A user script as a file WebKit can inject: its code — inline, or read
    /// from the extension's own files — inside a block that leaves at once
    /// on a page its globs rule out and, for Chrome's USER_SCRIPT world,
    /// gives the code a `chrome` whose messages are marked as a user
    /// script's. Named by what is in it, so a changed script is a new file
    /// and never a stale one WebKit has already read.
    static func userScriptFile(_ script: [String: Any], in folder: URL) throws -> String {
        let json = { (value: Any) in
            (try? JSONSerialization.data(withJSONObject: value)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        }
        var code = ""
        for source in script["js"] as? [[String: Any]] ?? [] {
            if let inline = source["code"] as? String {
                code += inline + "\n;\n"
            } else if let file = source["file"] as? String,
                      // One of the extension's own files, and nothing outside
                      // its folder: a name is resolved before it is read.
                      let path = inside(file, of: folder),
                      let text = try? String(contentsOf: path, encoding: .utf8) {
                code += text + "\n;\n"
            }
        }
        let userWorld = (script["world"] as? String) != "MAIN"
        let prelude = #"""
          const chrome = (() => {
            const runtime = globalThis.chrome.runtime;
            return { runtime: {
              id: runtime.id, getURL: (path) => runtime.getURL(path), get lastError() { return runtime.lastError; },
              sendMessage: (message, ...rest) => runtime.sendMessage({ __searchUserScript: true, message }, ...rest.filter((r) => typeof r === "function" || (r && typeof r === "object"))),
              connect: (info) => runtime.connect({ ...(info || {}), name: "search-us:" + ((info && info.name) || "") }),
            } };
          })();
          const browser = chrome;
        """#
        let text = #"""
        /* Search: a user script (chrome.userScripts) */
        search_user_script: {
          const __searchHref = location.href;
          const __searchGlob = (g) => new RegExp("^" + g.replace(/[.+^${}()|[\]\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".") + "$");
          const __searchIn = \#(json(script["includeGlobs"] ?? [])), __searchOut = \#(json(script["excludeGlobs"] ?? []));
          if ((__searchIn.length && !__searchIn.some((g) => __searchGlob(g).test(__searchHref))) || __searchOut.some((g) => __searchGlob(g).test(__searchHref))) break search_user_script;
        \#(userWorld ? prelude : "")
        \#(code)
        }
        """#
        let name = "us-" + SHA256.hash(data: Data(text.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() + ".js"
        let dir = folder.appendingPathComponent("_search", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: url.path) { try text.write(to: url, atomically: true, encoding: .utf8) }
        return "_search/" + name
    }

    /// Popups extensions set for their buttons: per tab, or "*" for all.
    static var popups: [String: [String: String]] = [:]
    /// The page an extension's downloads.download goes through: the tab in
    /// front, or another of yours, never a private tab — a download goes
    /// with the sign-ins of the page it's made through, and a private tab's
    /// are its own, whatever the extension may see.
    static func downloadPage(active: Tab?, tabs: [Tab]) -> WKWebView? {
        ([active].compactMap { $0 } + tabs).filter { !$0.shy }.lazy.compactMap(\.built).first
    }

    /// Keep-awake assertions, one per extension that asked.
    static var awake: [String: IOPMAssertionID] = [:]

    /// chrome.privacy and chrome.proxy: what each extension set, kept across
    /// launches as Chrome keeps it. Search acts on two of them — an
    /// extension turning the browser's own offer to save passwords off,
    /// which is how every password manager asks Chrome to step aside, and
    /// the proxy (ExtensionProxy.swift) — and refuses one it can't keep.
    private static func setting(_ api: String, _ details: [String: Any], extension id: String, owner: Extensions) throws -> Any? {
        let parts = api.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        let name = parts[1]
        var mine = owner.settings(for: id)
        switch parts[0] {
        case "setting.set":
            // A proxy Search can't follow is refused now, as Chrome refuses
            // a malformed one, rather than taken and never used.
            if name == "proxy.settings" { try ExtensionProxyRules.checkWhenSet(details["value"]) }
            try checkWhenSet(name, details["value"])
            mine[name] = details["value"]
        case "setting.clear":
            mine[name] = nil
        default:
            // One kept by an older Search, before it was refused, isn't
            // said to hold.
            if (try? checkWhenSet(name, mine[name])) == nil { mine[name] = nil }
            let value = mine[name] ?? defaultSetting(name, owner: owner)
            return ["value": value ?? NSNull(), "levelOfControl": levelOfControl(name, set: mine[name] != nil, by: id, owner: owner)]
        }
        owner.setSettings(mine, for: id)
        if name == "proxy.settings" { BrowserProxy.shared.extensionsChanged(owner) }
        owner.objectWillChange.send()
        return nil
    }

    /// WebRTC kept to the proxy ("disable_non_proxied_udp"), as Tailchrome
    /// asks with an exit node. Search's relay carries no WebRTC and calls
    /// are kept working, so it is refused, and the extension knows; WebKit
    /// already keeps local addresses from pages, as the other policies ask.
    nonisolated static func checkWhenSet(_ name: String, _ value: Any?) throws {
        guard name == "privacy.network.webRTCIPHandlingPolicy", value as? String == "disable_non_proxied_udp" else { return }
        throw Unsupported(what: "Search doesn't keep WebRTC to the proxy: video calls go around it.")
    }

    /// Whose a setting is, as Chrome says it. The proxy can be held by
    /// someone else: the proxy typed into Settings, which no extension
    /// overrides, or the extension installed last of those that set one.
    private static func levelOfControl(_ name: String, set: Bool, by id: String, owner: Extensions) -> String {
        if name == "proxy.settings" {
            if BrowserProxy.shared.value.mode != .system { return "not_controllable" }
            if heldAbove(id, by: BrowserProxy.controller(in: owner), order: owner.installed.map(\.id)) {
                return "controlled_by_other_extensions"
            }
        }
        return set ? "controlled_by_this_extension" : "controllable_by_this_extension"
    }

    /// Whether the proxy is held by an extension installed after this one,
    /// which it can't take over; one installed later can, as in Chrome.
    nonisolated static func heldAbove(_ id: String, by holder: String?, order: [String]) -> Bool {
        guard let holder, holder != id else { return false }
        guard let mine = order.firstIndex(of: id), let theirs = order.firstIndex(of: holder) else { return true }
        return theirs > mine
    }

    private static func defaultSetting(_ name: String, owner: Extensions) -> Any? {
        switch name {
        case "privacy.services.passwordSavingEnabled": return owner.browser?.prefs.savesPasswords ?? true
        case "privacy.network.webRTCIPHandlingPolicy": return "default"
        case "privacy.websites.doNotTrackEnabled", "privacy.websites.adMeasurementEnabled",
             "privacy.websites.fledgeEnabled", "privacy.websites.topicsEnabled",
             "privacy.services.safeBrowsingExtendedReportingEnabled": return false
        case "proxy.settings": return ["mode": "system"]
        default: return true
        }
    }

    /// chrome.browsingData, from what WebKit and Search keep.
    private static func clear(_ what: [String: Bool], options: [String: Any], browser: Browser) async throws {
        let since = Date(timeIntervalSince1970: (options["since"] as? Double ?? 0) / 1000)
        let origins = (options["origins"] as? [String])?.compactMap { URL(string: $0)?.host() }
        var types = Set<String>()
        let map: [String: [String]] = [
            "cache": [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeFetchCache],
            "cacheStorage": [WKWebsiteDataTypeFetchCache], "appcache": [WKWebsiteDataTypeOfflineWebApplicationCache],
            "cookies": [WKWebsiteDataTypeCookies], "localStorage": [WKWebsiteDataTypeLocalStorage, WKWebsiteDataTypeSessionStorage],
            "indexedDB": [WKWebsiteDataTypeIndexedDBDatabases], "serviceWorkers": [WKWebsiteDataTypeServiceWorkerRegistrations],
            "webSQL": [WKWebsiteDataTypeWebSQLDatabases], "fileSystems": [WKWebsiteDataTypeFileSystem],
        ]
        for (key, on) in what where on { types.formUnion(map[key] ?? []) }
        // As Clear Browsing Data does: no website kept behind the side panel
        // writes back what goes, nor is its address left with history gone.
        if what["history"] == true || !types.isEmpty { SidePanelPages.shared.forgetKept() }
        // The window's profile's sites: its spaces' stores, never another
        // profile's (see Profiles.swift).
        let stores = Spaces.stores(of: browser.profileID)
        for store in stores where !types.isEmpty {
            if let origins {
                let records = await store.dataRecords(ofTypes: types)
                let hit = records.filter { record in origins.contains { $0 == record.displayName || $0.hasSuffix("." + record.displayName) } }
                await store.removeData(ofTypes: types, for: hit)
            } else {
                await store.removeData(ofTypes: types, modifiedSince: since)
            }
        }
        if what["history"] == true, origins == nil {
            // Tabs Backups kept copies of are history too, whatever the range.
            await MainActor.run { Backups.wipe() }
            browser.history.forget(since: since)
            Shared.forgetDownloadAddresses(of: browser.profileID)
        }
    }

    static func defaultPanel(_ context: WKWebExtensionContext) -> String? {
        (context.webExtension.manifest["side_panel"] as? [String: Any])?["default_path"] as? String
    }

    /// One of the extension's own pages, from the path it gave: resolved
    /// rather than appended, since a path can carry a query (Claude's side
    /// panel names its tab, sidepanel.html?tabId=…), which appended would be
    /// escaped into the file's name. Never anywhere but inside the
    /// extension: a full address given as a "path" is refused.
    static func page(_ path: String, in context: WKWebExtensionContext) -> URL? {
        let base = context.baseURL
        guard let url = URL(string: path.trimmingCharacters(in: CharacterSet(charactersIn: "/")), relativeTo: base)?.absoluteURL,
              url.scheme == base.scheme, url.host == base.host
        else { return nil }
        return url
    }

    /// The panel the extension's button opens over `tab`, as Chrome decides
    /// it: the tab's own options over the extension's, and none where the
    /// panel is turned off. `own`: the tab's own page, which goes with it.
    static func actionPanel(_ context: WKWebExtensionContext, over tab: Tab.ID?) -> (url: URL, own: Bool)? {
        guard let owner = Extensions.owner(of: context) else { return nil }
        let id = owner.scoped(context.uniqueIdentifier)
        let number = tab.flatMap { tab in panelTabIDs[id]?.filter { $0.value == tab }.map(\.key).max() }
        let own = number.flatMap { panelTabs[id]?[$0] }
        guard own?.enabled ?? !panelOff.contains(id),
              let path = own?.path ?? panelPath[id] ?? defaultPanel(context),
              // Resolved, not appended: a path can carry a query — Claude's
              // names the tab its panel is for, sidepanel.html?tabId=… —
              // which appended would be escaped into the file's name.
              let url = ExtensionShims.page(path, in: context)
        else { return nil }
        return (url, own?.path != nil)
    }

    /// The extension's button, for one that asked for its panel on a
    /// press (openPanelOnActionClick): its panel up, or down again. False
    /// when it has no panel turned on over the tab in front: then, as in
    /// Chrome, the press is the extension's (action.onClicked). ChatGPT's
    /// keeps its panel off on every tab and turns it on for the one its
    /// button was pressed on.
    /// `popup`: the button has one as well. Beside a private tab the
    /// extension may not see, where its panel stays away, the press is the
    /// popup's rather than nothing (Chrome shows no button there at all).
    @discardableResult
    static func openPanel(_ context: WKWebExtensionContext, owner: Extensions, popup: Bool = false) -> Bool {
        guard let browser = owner.browser, let panel = actionPanel(context, over: browser.activeID) else { return false }
        if popup, browser.holdsPanel(of: context, for: panel.own ? browser.activeID : nil) { return false }
        // In the side panel; a tab of its own if the panel can't be made,
        // as before there was a panel to put it in. Beside a private tab
        // this extension may not see, the button does nothing.
        if browser.toggleSidePanel(context, url: panel.url, for: panel.own ? browser.activeID : nil) == .noPanel {
            browser.open(panel.url, foreground: true)
        }
        return true
    }

    // MARK: - bookmarks, as Chrome shapes them

    private typealias Hit = (node: Bookmark, parent: String, index: Int)

    private static func flat(_ nodes: [Bookmark], parent: String = "1") -> [Hit] {
        nodes.enumerated().flatMap { index, n -> [Hit] in
            [(n, parent, index)] + flat(n.children ?? [], parent: n.id.uuidString)
        }
    }

    private static func find(_ key: String, in nodes: [Bookmark]) -> Hit? {
        flat(nodes).first { $0.node.id.uuidString == key }
    }

    private static func node(_ n: Bookmark, parent: String, index: Int, deep: Bool) -> [String: Any] {
        var out: [String: Any] = ["id": n.id.uuidString, "parentId": parent, "index": index, "title": n.title,
                                  "dateAdded": 0, "syncing": false]
        if let url = n.url { out["url"] = url }
        if n.isFolder {
            out["dateGroupModified"] = 0
            if deep {
                out["children"] = (n.children ?? []).enumerated().map { node($1, parent: n.id.uuidString, index: $0, deep: true) }
            }
        }
        return out
    }

    private static func bar(_ roots: [Bookmark], deep: Bool = true) -> [String: Any] {
        var out: [String: Any] = ["id": "1", "parentId": "0", "index": 0, "title": "Bookmarks", "dateAdded": 0,
                                  "folderType": "bookmarks-bar", "syncing": false]
        if deep { out["children"] = roots.enumerated().map { node($1, parent: "1", index: $0, deep: true) } }
        return out
    }

    private static func root(_ roots: [Bookmark], deep: Bool = true) -> [String: Any] {
        var out: [String: Any] = ["id": "0", "title": "", "dateAdded": 0, "syncing": false]
        if deep { out["children"] = [bar(roots)] }
        return out
    }

    private static func visit(_ trace: History.Trace) -> [String: Any] {
        ["id": trace.key, "url": trace.url.absoluteString, "title": trace.title,
         "lastVisitTime": trace.last.timeIntervalSince1970 * 1000, "visitCount": trace.count, "typedCount": 0]
    }
}

/// chrome.identity.launchWebAuthFlow: a tab for the provider's sign-in, and
/// the moment it tries to go to https://<id>.chromiumapp.org/, that address
/// is the answer and the tab goes. Browser asks `intercept` about every
/// navigation; nothing is ever loaded from chromiumapp.org.
@MainActor
enum ExtensionAuth {
    private static var waiting: [String: (tab: Tab.ID, finish: (Result<URL, Error>) -> Void)] = [:]
    /// One per flow: whether its tab is still somewhere.
    private static var watches: [String: Timer] = [:]

    struct Declined: LocalizedError {
        var errorDescription: String? { "The user did not approve access." }
    }

    private static func scope(_ id: String, in browser: Browser) -> String {
        if #available(macOS 15.4, *) { return Extensions.of(browser.profileID).scoped(id) }
        return id
    }

    static func run(_ url: URL, extension id: String, browser: Browser, keepBackground: @escaping () -> Void) async throws -> URL {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw Quiet.failure("Authorization page could not be loaded.")
        }
        if #available(macOS 15.4, *) { try Extensions.mayOpen(url) }
        let key = scope(id, in: browser)
        return try await withCheckedThrowingContinuation { continuation in
            waiting[key]?.finish(.failure(Declined()))
            let tab = browser.open(url, foreground: true)
            waiting[key] = (tab.id, { result in continuation.resume(with: result) })
            // Closing the tab is saying no. Moved to another window, or to
            // a space not on screen, it is still there.
            watches[key]?.invalidate()
            let started = ProcessInfo.processInfo.systemUptime
            var lastWake = started
            watches[key] = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard let entry = waiting[key], entry.tab == tab.id else {
                        watches.removeValue(forKey: key)?.invalidate()
                        return
                    }
                    // So is ten minutes with nobody finishing: its address is
                    // no longer watched for.
                    let now = ProcessInfo.processInfo.systemUptime
                    if !exists(entry.tab) || now - started > 600 {
                        waiting[key] = nil
                        watches.removeValue(forKey: key)?.invalidate()
                        entry.finish(.failure(Declined()))
                    } else if now - lastWake >= 20 {
                        // WebKit can unload an idle background after 30 s,
                        // even while its native authorization call is pending.
                        // Reset the idle timer while the user is signing in.
                        lastWake = now
                        keepBackground()
                    }
                }
            }
        }
    }

    /// A non-interactive flow, as Chrome runs one: the provider's page loads
    /// in a view that is never on screen, signed in as the tabs are, and the
    /// flow ends the moment it heads for this extension's own
    /// https://<id>.chromiumapp.org/ — or fails, without a word to anyone,
    /// once the page has loaded (unless the extension asked to wait) or the
    /// time is up. Claude in Chrome restores its sign-in this way each time
    /// the browser starts; until now it got a tab in front instead.
    ///
    /// What it allows, no more than a tab opened behind would (which any
    /// extension may do, with no permission): an extension with "identity"
    /// has an http(s) page load out of sight, with the cookies of the space
    /// in front, for at most a minute. It learns only the address it is sent
    /// to on its own chromiumapp.org, never the page. The page gets no other
    /// extension, no popup, dialog, download or app launch, and no other
    /// scheme. One flow per extension at a time; a new one ends the last.
    static func quietly(_ url: URL, extension id: String, browser: Browser, abortOnLoad: Bool, timeout: TimeInterval?) async throws -> URL {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw Quiet.failure("Authorization page could not be loaded.")
        }
        let key = scope(id, in: browser)
        let limit = min(max(timeout ?? Quiet.longest, 0.5), Quiet.longest)
        return try await withCheckedThrowingContinuation { continuation in
            quiet[key]?.end(.failure(Quiet.failure("User interaction required.")))
            let flow = Quiet(extensionID: id, abortOnLoad: abortOnLoad) { result in
                quiet[key] = nil
                continuation.resume(with: result)
            }
            quiet[key] = flow
            flow.start(url, space: browser.spaceID, limit: limit)
        }
    }

    private static var quiet: [String: Quiet] = [:]

    /// The view and its watcher for one non-interactive flow.
    @MainActor
    final class Quiet: NSObject, WKNavigationDelegate, WKUIDelegate {
        /// The longest a flow may run out of sight, whatever it asks.
        static let longest: TimeInterval = 60

        static func failure(_ why: String) -> Error {
            NSError(domain: "Search", code: 1, userInfo: [NSLocalizedDescriptionKey: why])
        }

        let extensionID: String
        let abortOnLoad: Bool
        private var finish: ((Result<URL, Error>) -> Void)?
        private var view: WKWebView?
        private var timer: Timer?

        init(extensionID: String, abortOnLoad: Bool, finish: @escaping (Result<URL, Error>) -> Void) {
            self.extensionID = extensionID.lowercased()
            self.abortOnLoad = abortOnLoad
            self.finish = finish
        }

        func start(_ url: URL, space: UUID, limit: TimeInterval) {
            let config = WKWebViewConfiguration()
            // The front space's sign-ins, as the tab an interactive flow
            // opens would have; no extension's scripts, and the same user
            // agent as every other view (see Web.userAgentName).
            config.websiteDataStore = Spaces.store(for: space)
            config.processPool = Web.pool
            config.applicationNameForUserAgent = Web.userAgentName
            config.preferences.javaScriptCanOpenWindowsAutomatically = false
            // No sound or video from nowhere: nobody can click here.
            config.mediaTypesRequiringUserActionForPlayback = .all
            // WebKit's own passkey operation is never opened (see Passkeys.swift):
            // the page is told there are none, as with passkeys off.
            config.userContentController.addUserScript(
                WKUserScript(source: FormRelay.withoutPasskeys, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)
            )
            // In no window, ever: there is nothing to show.
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
            view.navigationDelegate = self
            // Without a UI delegate WebKit puts up its own question for the
            // camera, the microphone or the screen; here every one is no.
            view.uiDelegate = self
            Muter.set(true, on: view)
            self.view = view
            timer = Timer.scheduledTimer(withTimeInterval: limit, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.end(.failure(Quiet.failure("User interaction required."))) }
            }
            view.load(URLRequest(url: url))
        }

        /// The extension's own redirect address, and nobody else's.
        private func answer(_ url: URL?) -> Bool {
            guard let url, ExtensionAuth.callback(url, for: extensionID) else { return false }
            end(.success(url))
            return true
        }

        /// Any other chromiumapp.org address — another extension's, or this
        /// one's over http — never loads: what it carries (a code, a token)
        /// would go out over the network instead of to nobody.
        private static func chromiumapp(_ url: URL?) -> Bool {
            guard let host = url?.host()?.lowercased() else { return false }
            let bare = host.hasSuffix(".") ? String(host.dropLast()) : host
            return bare == "chromiumapp.org" || bare.hasSuffix(".chromiumapp.org")
        }

        func end(_ result: Result<URL, Error>) {
            guard let finish else { return }
            self.finish = nil
            timer?.invalidate(); timer = nil
            if let view {
                view.navigationDelegate = nil
                view.uiDelegate = nil
                view.stopLoading()
            }
            view = nil
            finish(result)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            let main = action.targetFrame?.isMainFrame ?? true
            if main, answer(action.request.url) { return decisionHandler(.cancel) }
            if Self.chromiumapp(action.request.url) {
                decisionHandler(.cancel)
                if main { end(.failure(Quiet.failure("Authorization page could not be loaded."))) }
                return
            }
            let scheme = action.request.url?.scheme?.lowercased() ?? ""
            let fine = main ? ["http", "https"] : ["http", "https", "about", "data", "blob"]
            guard !action.shouldPerformDownload, action.targetFrame != nil, fine.contains(scheme) else {
                return decisionHandler(.cancel)
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
            decisionHandler(response.canShowMIMEType ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
            if answer(webView.url) { webView.stopLoading(); return }
            if Self.chromiumapp(webView.url) {
                webView.stopLoading()
                end(.failure(Quiet.failure("Authorization page could not be loaded.")))
            }
        }

        // A site asking who you are, or holding out a client certificate,
        // gets no answer here: that is interaction. Only the certificate
        // check goes on as usual (and fails the load if it fails).
        func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                     completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
                completionHandler(.performDefaultHandling, nil)
            } else {
                completionHandler(.rejectProtectionSpace, nil)
            }
        }

        // MARK: nothing to show, nothing to ask

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            completionHandler()
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            completionHandler(false)
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
            completionHandler(nil)
        }

        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
            completionHandler(nil)
        }

        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                     decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            decisionHandler(.deny)
        }

        @objc(_webView:requestDisplayCapturePermissionForOrigin:initiatedByFrame:withSystemAudio:decisionHandler:)
        func displayCapture(_ web: WKWebView, origin: WKSecurityOrigin, frame: WKFrameInfo, systemAudio: Bool,
                            decisionHandler: @escaping (Int) -> Void) {
            decisionHandler(0)
        }

        @objc(_webView:requestGeolocationPermissionForOrigin:initiatedByFrame:decisionHandler:)
        func location(_ webView: WKWebView, origin: WKSecurityOrigin, frame: WKFrameInfo,
                      decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            decisionHandler(.deny)
        }

        @objc(_webView:requestNotificationPermissionForSecurityOrigin:decisionHandler:)
        func notifications(_ webView: WKWebView, origin: WKSecurityOrigin, decisionHandler: @escaping (Bool) -> Void) {
            decisionHandler(false)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // A page meant to be seen: Chrome's non-interactive flow ends
            // here unless the extension asked to wait for a script to move on.
            if abortOnLoad { end(.failure(Quiet.failure("User interaction required."))) }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            failed(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            failed(error)
        }

        private func failed(_ error: Error) {
            // A navigation cancelled here, or replaced by the page's next one,
            // isn't the page failing.
            let error = error as NSError
            if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return }
            if error.domain == "WebKitErrorDomain", error.code == 102 { return }
            end(.failure(Quiet.failure("Authorization page could not be loaded.")))
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            end(.failure(Quiet.failure("Authorization page could not be loaded.")))
        }
    }

    private static func exists(_ id: Tab.ID) -> Bool {
        Browsers.all.contains { browser in
            browser.tabs.contains { $0.id == id } || browser.parked.values.contains { $0.tabs.contains { $0.id == id } }
        }
    }

    nonisolated static func callback(_ url: URL, for id: String) -> Bool {
        url.scheme?.lowercased() == "https" && (url.port == nil || url.port == 443)
            && url.user == nil && url.password == nil
            && url.host()?.lowercased() == id.lowercased() + ".chromiumapp.org"
    }

    /// True when the address is an extension's OAuth redirect arriving in
    /// the tab that began the sign-in, which is then handed over and never
    /// loaded. Any page can go to an address shaped like one of these, and
    /// what it carries would be delivered as the flow's answer: only the
    /// tab the flow was started in may finish it, or a window that tab's
    /// page opened, since some providers finish the sign-in in a popup.
    static func intercept(_ url: URL, mainFrame: Bool, browser: Browser, from webView: WKWebView) -> Bool {
        guard let host = url.host()?.lowercased(), host.hasSuffix(".chromiumapp.org") else { return false }
        let id = String(host.dropLast(".chromiumapp.org".count))
        let key = scope(id, in: browser)
        guard let entry = waiting[key], let from = browser.tab(for: webView),
               from.id == entry.tab || from.opener == entry.tab
        else { return false }
        // Fail closed inside the authorization tab: a nested or malformed
        // callback must neither complete the flow nor load on the network.
        guard mainFrame, callback(url, for: id) else { return true }
        waiting.removeValue(forKey: key)
        entry.finish(.success(url))
        // The popup, when the answer came in one, goes with the flow's tab:
        // left behind, it would hold a redirect that never loads.
        watches.removeValue(forKey: key)?.invalidate()
        if from.id != entry.tab { browser.close(from) }
        // The flow's tab, in whichever window it is now.
        for home in Browsers.all {
            if let tab = home.tabs.first(where: { $0.id == entry.tab }) { home.close(tab) }
        }
        return true
    }

    /// The same redirect with no launchWebAuthFlow waiting for it. Some
    /// extensions open the provider's page with tabs.create and watch that
    /// tab's address until it reaches their chromiumapp.org one, then close
    /// the tab (Figma's does). In Chrome the navigation fails onto an error
    /// page that still carries the address, and tabs.onUpdated reports it;
    /// in WebKit a failed load never commits, so nothing would. The tab takes
    /// the address without loading anything, for an installed extension
    /// that asked for identity. What each extension sees of it is WebKit's
    /// call, as for any address: tabs or host access, as in Chrome. Left
    /// open, the tab says what Chrome's would.
    static func handOver(_ url: URL, mainFrame: Bool, browser: Browser, from webView: WKWebView) -> Bool {
        guard mainFrame, url.scheme?.lowercased() == "https", let host = url.host()?.lowercased(),
              host.hasSuffix(".chromiumapp.org") else { return false }
        let id = String(host.dropLast(".chromiumapp.org".count))
        guard #available(macOS 15.4, *), let context = Extensions.of(browser.profileID).contexts[id],
              ExtensionShims.allowed(id, context: context).contains("identity"),
              let tab = browser.tab(for: webView)
        else { return false }
        tab.hold(url)
        Task { @MainActor [weak tab] in
            try? await Task.sleep(for: .seconds(4))
            guard let tab, tab.held == url else { return }
            tab.failure = DNSRetryPolicy.gaveUp
        }
        return true
    }
}
