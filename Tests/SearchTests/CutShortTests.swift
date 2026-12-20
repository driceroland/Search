import AppKit
import Darwin
import WebKit
import XCTest
@testable import Search

/// A page whose connection drops halfway through its document: WebKit shows
/// and runs what came, then calls didFail (not didFailProvisional) with
/// -1005. Search keeps such a page when it has something on it, rather than
/// covering it with "No connection." (a YouTube page kept playing under it).
@MainActor
final class CutShortTests: XCTestCase {
    func testAnswers() {
        XCTAssertTrue(CutShort.keepsPage(true))
        XCTAssertTrue(CutShort.keepsPage(NSNumber(value: true)))
        XCTAssertFalse(CutShort.keepsPage(false))
        XCTAssertFalse(CutShort.keepsPage(nil))
        XCTAssertFalse(CutShort.keepsPage("true"))
    }

    private final class Watch: NSObject, WKNavigationDelegate {
        var failed: (provisional: Bool, code: Int)?
        var done: XCTestExpectation
        init(_ done: XCTestExpectation) {
            self.done = done
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            failed = (false, (error as NSError).code)
            done.fulfill()
        }
        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            failed = (true, (error as NSError).code)
            done.fulfill()
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            done.fulfill()
        }
    }

    /// One connection: headers promising more than is sent, part of the
    /// body, then closed.
    private func cutServer(body: String) -> (UInt16, Int32) {
        let server = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        _ = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(
                    server,
                    $0,
                    socklen_t(MemoryLayout<sockaddr_in>.size)
                )
            }
        }
        Darwin.listen(server, 8)
        var named = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &named) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(
                    server,
                    $0,
                    &length
                )
            }
        }
        Thread.detachNewThread {
            while true {
                let client = Darwin.accept(server, nil, nil)
                guard client >= 0 else {
                    return
                }
                var request = [UInt8](repeating: 0, count: 4096)
                _ = read(client, &request, request.count)
                if String(decoding: request, as: UTF8.self).hasPrefix("GET /favicon") {
                    close(client)
                    continue
                }
                let head = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(body.utf8.count * 4)\r\n\r\n"
                let bytes = Array((head + body).utf8)
                _ = bytes.withUnsafeBufferPointer { write(client, $0.baseAddress, $0.count) }
                usleep(500_000)
                close(client)
            }
        }
        return (UInt16(bigEndian: named.sin_port), server)
    }

    private func cutShort(_ body: String) throws -> Any? {
        let (port, server) = cutServer(body: body)
        defer {
            shutdown(server, SHUT_RDWR)
            close(server)
        }
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        let ended = expectation(description: "load ended")
        let watch = Watch(ended)
        web.navigationDelegate = watch
        web.load(URLRequest(url: URL(string: "http://127.0.0.1:\(port)/")!))
        wait(for: [ended], timeout: 15)
        let failed = try XCTUnwrap(watch.failed, "the cut load should fail")
        XCTAssertFalse(failed.provisional, "a document cut short has arrived: didFail, not didFailProvisional")
        XCTAssertEqual(failed.code, NSURLErrorNetworkConnectionLost)
        let asked = expectation(description: "asked")
        var answer: Any?
        web.evaluateJavaScript(CutShort.script, in: nil, in: .page) { result in
            answer = try? result.get()
            asked.fulfill()
        }
        wait(for: [asked], timeout: 5)
        return answer
    }

    func testPageWithTextCutShortIsKept() throws {
        let body = "<html><body><h1>Here already</h1>" + String(repeating: "<p>more</p>", count: 2000)
        XCTAssertTrue(CutShort.keepsPage(try cutShort(body)))
    }

    func testBlankPageCutShortIsCovered() throws {
        let body = "<html><head><style>" + String(repeating: "p{}", count: 8000)
        XCTAssertFalse(CutShort.keepsPage(try cutShort(body)))
    }
}
