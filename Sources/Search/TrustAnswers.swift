import Foundation

/// One question per bad certificate at a time (#2054). A page opens several
/// connections to its own site at once, and each one that meets a
/// certificate the Mac doesn't trust asks. Each asked for itself, so
/// "can't prove who it is" came back right after Go Back or Continue Anyway,
/// once for every connection still waiting. Now the first one asks; the
/// others wait on its answer, and one given a moment ago is the answer for
/// those that come just after it.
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

    /// Whether the caller should ask. If not, `then` has its answer: now,
    /// from one just given, or later, when the question up already is answered.
    func join(_ excuse: String, now: Date = Date(), then: @escaping (Bool) -> Void) -> Bool {
        if let at = refused[Self.host(of: excuse)], now.timeIntervalSince(at) < Self.lingers {
            then(false)
            return false
        }
        if let at = accepted[excuse], now.timeIntervalSince(at) < Self.lingers {
            then(true)
            return false
        }
        if waiting[excuse] != nil {
            waiting[excuse]?.append(then)
            return false
        }
        waiting[excuse] = [then]
        return true
    }

    /// The question for `excuse` was answered: everyone waiting on it has
    /// the answer. A no answers the site's other certificates waiting too.
    func answer(_ excuse: String, ok: Bool, now: Date = Date()) {
        let host = Self.host(of: excuse)
        var handlers = waiting.removeValue(forKey: excuse) ?? []
        if ok {
            accepted[excuse] = now
        } else {
            refused[host] = now
            for key in waiting.keys where Self.host(of: key) == host {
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
