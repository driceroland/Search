import Foundation

/// Google's web translation endpoint. No browser cookies, history, page URL
/// or referrer. Reject redirects so the body cannot go to a different host.
enum GoogleTranslation {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 15
        config.httpMaximumConnectionsPerHost = 3
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func eligible(_ url: URL?, privateTab: Bool) -> Bool {
        guard !privateTab, let url, ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              host.contains("."), !host.contains(":"), host.last?.isNumber == false,
              ![".local", ".localhost", ".internal", ".lan", ".home.arpa"].contains(where: host.hasSuffix)
        else { return false }
        return true
    }

    static func language(_ code: String) -> String {
        switch code {
        case "zh-Hant": return "zh-TW"
        case "zh-Hans": return "zh-CN"
        case "sr-Cyrl", "sr-Latn": return "sr"
        default: return code
        }
    }

    static func request(_ texts: [String], from: String, to: String) -> URLRequest {
        var url = URLComponents(string: "https://translate.googleapis.com/translate_a/t")!
        url.queryItems = [URLQueryItem(name: "client", value: "gtx"),
                          URLQueryItem(name: "sl", value: language(from)),
                          URLQueryItem(name: "tl", value: language(to))]
        var request = URLRequest(url: url.url!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        let body = texts.map { "q=" + ($0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "") }
        request.httpBody = Data(body.joined(separator: "&").utf8)
        return request
    }

    static func translate(_ texts: [String], from: String, to: String, permitted: @MainActor () -> Bool = { true }) async throws -> [String] {
        var result = Array(repeating: "", count: texts.count)
        var batch: [String] = [], indices: [Int] = []
        var size = 0
        func flush() async throws {
            guard !batch.isEmpty else { return }
            try Task.checkCancellation()
            guard await permitted() else { throw URLError(.cancelled) }
            let (data, response) = try await session.data(for: request(batch, from: from, to: to))
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let translated = try? JSONDecoder().decode([String].self, from: data),
                  translated.count == batch.count, !translated.contains(where: { $0.isEmpty })
            else { throw URLError(.cannotParseResponse) }
            for (index, text) in zip(indices, translated) { result[index] += text }
            batch.removeAll()
            indices.removeAll()
            size = 0
        }
        for (index, text) in texts.enumerated() {
            var rest = text[...]
            while !rest.isEmpty {
                let piece = rest.prefix(1800)
                let length = piece.utf16.count
                if size + length > 4000 || batch.count == 40 { try await flush() }
                batch.append(String(piece))
                indices.append(index)
                size += length
                rest = rest[piece.endIndex...]
            }
        }
        try await flush()
        return result
    }
}
