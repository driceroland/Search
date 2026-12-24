import XCTest
@testable import Search

/// Which Manifest V3 backgrounds run as a document, where WebKit can keep a
/// CryptoKey in IndexedDB: those that keep one and use nothing only a service
/// worker has. NordPass's was taken for a worker's by words that only read
/// like one, and lost its storage key at every launch.
@available(macOS 15.4, *)
final class ExtensionKeyStorageTests: XCTestCase {
    private let keeps = "indexedDB.open('a');crypto.subtle.generateKey({name:'AES-GCM'},false,[]);"

    private let nordPass = "eiaeiblijfjekdanodkjadfinkhbfgcd"

    private func document(_ more: String) -> Bool { ExtensionShims.needsKeyStorage(keeps + more, id: nordPass) }

    func testOnlyOneThatKeepsKeys() {
        XCTAssertTrue(document(""))
        XCTAssertFalse(ExtensionShims.needsKeyStorage("indexedDB.open('a')", id: nordPass))
        XCTAssertFalse(ExtensionShims.needsKeyStorage("crypto.subtle.importKey('raw')", id: nordPass))
    }

    func testWordsThatOnlyReadLikeAWorkers() {
        XCTAssertTrue(document("fetch('/v1/registration/start');"))
        XCTAssertTrue(document("const t={registration:'x'};t.registration.update();"))
        XCTAssertTrue(document("throw Error('no clients connected');"))
        XCTAssertTrue(document("api.clients.get(1);"))
        XCTAssertTrue(document("t['clients'].get(1);const {clients:c}=api;"))
        XCTAssertTrue(document("e.addEventListener(\"message\",f);port.onmessage=f;"))
        XCTAssertTrue(document("w.onmessage=f;if(onmessage==null){}"))
        XCTAssertTrue(document("const t=['self.clients','importScripts(',\"skipWaiting()\"];"))
    }

    /// The global under another name reads like any other object. Kept a
    /// worker, for one that is would break as a page.
    func testInDoubtAWorkers() {
        for used in ["(function(e){e.addEventListener('install',f)})(self)", "const g=self;g.skipWaiting()", "registration.update()"] {
            XCTAssertFalse(document(";" + used), used)
        }
    }

    func testAWorkersOwn() {
        for used in ["importScripts('a.js')", "self instanceof ServiceWorkerGlobalScope", "self.skipWaiting()", "skipWaiting()",
                     "self.clients.claim()", "clients.matchAll({})", "const c=self.clients", "self.registration.scope",
                     "registration.showNotification('a')", "globalThis.registration.pushManager",
                     "self.addEventListener('install',f)", "addEventListener(\"activate\",f)", "g.addEventListener('fetch',f)",
                     "self.addEventListener('message',f)", ";addEventListener(`message`,f)",
                     "self.onmessage=f", "onfetch = f", "self.onactivate=f", "oninstall=f",
                     // Zoho Vault's way, and taken out of the global by name.
                     "await globalThis[\"clients\"].matchAll()", "self['registration'].scope", "self[`onfetch`]=f",
                     "const {clients:c}=self", "const { a, registration } = globalThis"] {
            XCTAssertFalse(document(";" + used), used)
        }
    }

    /// Read that closely only where it has been tried: for any other, a word
    /// that reads like a worker's keeps it one, as before.
    func testAnyOtherIsReadAsBefore() {
        for id in [nil, "igkpcodhieompeloncfnbekccinhapdb", "egjidjbpglichdcondbcbdnbeeppgdph", String(nordPass.reversed())] {
            XCTAssertTrue(ExtensionShims.needsKeyStorage(keeps, id: id))
            for word in ["fetch('/v1/registration/start')", "throw Error('no clients connected')", "e.addEventListener(\"message\",f)",
                         "globalThis[\"clients\"].matchAll()"] {
                XCTAssertFalse(ExtensionShims.needsKeyStorage(keeps + word, id: id), word)
            }
        }
    }
}
