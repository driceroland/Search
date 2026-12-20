import Foundation

/// One question per bad certificate at a time (#2054). A page opens several
/// connections to its own site at once, and each one that meets a
/// certificate the Mac doesn't trust asks. Each asked for itself, so
/// "can't prove who it is" came back right after Go Back or Continue Anyway,
/// once for every connection still waiting. Now the first one asks; the
/// others wait on its answer, and one given a moment ago is the answer for
/// those that come just after it.
///
/// Waiting is per tab: a page only ever waits on a question asked over
/// its own tab. One held for a tab in the background (see Browser.ask)
/// never leaves the page in front loading with nothing to answer.
///
/// Continue Anyway is only ever the answer for the exact certificate shown
/// (the excuse: the site and its leaf's hash, see Dialogs.excuse). Go Back
/// is the answer for the whole site for a moment: refusing more never lets
/// anything through.
@MainActor
final class TrustAnswers {
    static let shared = TrustAnswers()

    /// How long an answer stands for the connections that come after it.
    static let lingers: TimeInterval = 5

    private var waiting: [String: [(Bool) -> Void]] = [:]
    private var accepted: [String: Date] = [:]
    private var refused: [String: Date] = [:]

    private static func host(of excuse: String) -> String {
        String(excuse.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
    }

    /// A question waited on: the tab it is over, and the certificate.
    private static func key(_ excuse: String, _ tab: UUID) -> String {
        tab.uuidString + "#" + excuse
    }

    private static func parts(_ key: String) -> (tab: Substring, excuse: Substring) {
        let split = key.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        return (split.first ?? "", split.count > 1 ? split[1] : "")
    }

    /// Whether the caller should ask. If not, `then` has its answer: now,
    /// from one just given, or later, when the question up already is answered.
    func join(_ excuse: String, tab: UUID, now: Date = Date(), then: @escaping (Bool) -> Void) -> Bool {
        if let at = refused[Self.host(of: excuse)], now.timeIntervalSince(at) < Self.lingers {
            then(false)
            return false
        }
        if let at = accepted[excuse], now.timeIntervalSince(at) < Self.lingers {
            then(true)
            return false
        }
        let key = Self.key(excuse, tab)
        if waiting[key] != nil {
            waiting[key]?.append(then)
            return false
        }
        waiting[key] = [then]
        return true
    }

    /// The question for `excuse` was answered: everyone waiting on it has
    /// the answer. A no answers the site's other certificates waiting in
    /// that tab too.
    func answer(_ excuse: String, tab: UUID, ok: Bool, now: Date = Date()) {
        let host = Self.host(of: excuse)
        var handlers = waiting.removeValue(forKey: Self.key(excuse, tab)) ?? []
        if ok {
            accepted[excuse] = now
        } else {
            refused[host] = now
            let mine = Substring(tab.uuidString)
            for key in Array(waiting.keys) {
                let (owner, other) = Self.parts(key)
                guard owner == mine, Self.host(of: String(other)) == host else {
                    continue
                }
                handlers += waiting.removeValue(forKey: key) ?? []
            }
        }
        handlers.forEach { $0(ok) }
    }

    /// For tests.
    func reset() {
        waiting = [:]
        accepted = [:]
        refused = [:]
    }
}
