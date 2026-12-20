import Foundation

// Address parsing and display without building the app.

enum InternalPage { static let scheme = "search" }

private var failures = 0

private func expect(_ typed: String, _ wanted: String?) {
    let got = Address.url(from: typed)?.absoluteString
    guard got != wanted else {
        return
    }
    failures += 1
    fputs("FAIL: \(typed) became \(got ?? "nothing"), expected \(wanted ?? "nothing")\n", stderr)
}

// A server on this Mac or on the local network, which almost never has a
// certificate: plain http.
expect("localhost:3000", "http://localhost:3000")
expect("printer.local", "http://printer.local")
expect("Umbrel.local", "http://Umbrel.local")
expect("umbrel.lan", "http://umbrel.lan")
expect("nas.home:5000", "http://nas.home:5000")
expect("router.home.arpa", "http://router.home.arpa")
expect("pi.localdomain", "http://pi.localdomain")
expect("wiki.internal/x", "http://wiki.internal/x")
expect("127.0.0.1:8080", "http://127.0.0.1:8080")
expect("0.0.0.0:8080", "http://0.0.0.0:8080")
expect("10.0.0.1", "http://10.0.0.1")
expect("10.255.255.254:9000", "http://10.255.255.254:9000")
expect("192.168.1.1", "http://192.168.1.1")
expect("172.16.0.1", "http://172.16.0.1")
expect("172.31.255.254", "http://172.31.255.254")

// A website, whatever its name looks like: https.
expect("example.com", "https://example.com")
expect("lan.example.com", "https://lan.example.com")
expect("homework.com", "https://homework.com")
expect("172.15.0.1", "https://172.15.0.1")
expect("172.32.0.1", "https://172.32.0.1")
// 10.io, 10.ai and 10.org are registered domains, and a name whose first
// labels read as a private address is still a name.
expect("10.io", "https://10.io")
expect("10.org/about", "https://10.org/about")
expect("10.0.0.1.example.com", "https://10.0.0.1.example.com")
expect("192.168.1.1.example.com", "https://192.168.1.1.example.com")

// Not a place at all.
expect("hello world", nil)
expect("todo", nil)

private func same(_ actual: String?, _ wanted: String, _ detail: String) {
    guard actual != wanted else {
        return
    }
    failures += 1
    fputs("FAIL: \(detail): got \(actual ?? "nothing"), expected \(wanted)\n", stderr)
}

if InternationalDomain.canCheckDisplay {
    let names = [
        "münchen.de",
        "straße.de",
        "日本語.jp",
        "互联网.中国",
        "한국.한국",
        "مثال.السعودية",
        "דוגמה.ישראל",
        "उदाहरण.भारत",
        "ตัวอย่าง.ไทย",
    ]
    for name in names {
        guard let page = URL(string: "https://\(name)/"), let ascii = page.host(percentEncoded: false) else {
            failures += 1
            fputs("FAIL: couldn't construct URL for \(name)\n", stderr)
            continue
        }
        expect(name + "/", page.absoluteString)
        expect(ascii + "/", page.absoluteString)
        let editable = Address.editable(page)
        same(Address.displayed(page), "https://\(name)/", "full address")
        same(Address.displayed(page, siteOnly: true), name, "site only")
        same(editable, name, "editing the root address")
        same(
            Address.copied(editable, selection: NSRange(location: 0, length: editable.utf16.count), from: page),
            page.absoluteString,
            "copying the root address"
        )
    }

    // Scripts outside Search's own list stay encoded even when ICU passes
    // them: IPA small capitals, Cherokee, and (for now) Cyrillic and Greek.
    for name in [
        "gοοgle.com",
        "ạpple.com",
        "аррӏе.com",
        "аррӏе.рф",
        "appᅵe.com",
        "goo一gle.com",
        "xn--google-.com",
        "xn--a.com",
        "ɢoogle.com",
        "ʙank.com",
        "ᏟᎾᎾᎵ.com",
        "οκ.gr",
        "раураӏж.com",
        "объясняем.рф",
        "папка.дети",
        "δοκιμή.gr",
        "উদাহরণ.বাংলা",
    ] {
        guard let page = URL(string: "https://\(name)/") else {
            continue
        }
        same(Address.displayed(page), page.absoluteString, "look-alike or invalid label stays encoded")
    }

    let page = URL(string: "https://user:pass@日本語.jp:8443/новости?q=a%2Fb#part")!
    if let clean = Address.withoutCredentials(page) {
        same(
            Address.displayed(clean),
            "https://日本語.jp:8443/%D0%BD%D0%BE%D0%B2%D0%BE%D1%81%D1%82%D0%B8?q=a%2Fb#part",
            "full field keeps port and path and omits credentials"
        )
    } else {
        failures += 1
        fputs("FAIL: couldn't remove credentials from the test URL\n", stderr)
    }
}

expect("xn--e1aybc.xn--/", nil)
expect("xn--a.xn--p1ai/", nil)

if failures > 0 {
    fputs("\(failures) address assertion(s) failed.\n", stderr)
    exit(1)
}
print("Address regressions passed.")
