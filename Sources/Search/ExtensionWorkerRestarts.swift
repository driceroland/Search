import Foundation

/// When an extension whose worker died, or won't start, is taken up afresh
/// (unloaded and loaded, as a relaunch would), one extension at a time.
///
/// WebKit can take a worker down while it is busy (1Password's module
/// worker, #2592), and the next start can then fail, or hang, again and
/// again. A fresh start used to happen at most once a minute and a request
/// inside that minute was dropped: nothing asked again, and the extension
/// stayed dead until Search quit. Requests that come too early now wait
/// for their turn instead, each turn further off than the last (one, two,
/// four, eight minutes), and after `limit` fresh starts that didn't hold it
/// stops asking: an extension that can never start doesn't go round in
/// circles. A worker found running `healthy` or more after its last fresh
/// start gets a clean slate (Search asks once, that long after each fresh
/// start), as does a reload, or switching it off and on, in Settings. Once
/// it has given up, only a reload, switching it off and on, or relaunching
/// Search starts the count again: a start WebKit reports later, long after,
/// doesn't, so one that comes up and dies again can't begin a new round.
///
/// Pure bookkeeping: the caller supplies the time and does the starting.
struct ExtensionWorkerRestarts: Equatable {
    /// Never two fresh starts closer than this.
    static let spacing: TimeInterval = 60
    /// The longest wait between two fresh starts.
    static let longest: TimeInterval = 8 * 60
    /// Fresh starts in a row before giving up.
    static let limit = 5
    /// How long a worker must stay up after a fresh start for the count to
    /// begin again.
    static let healthy: TimeInterval = 10 * 60

    enum Decision: Equatable {
        /// Start it afresh now (counted).
        case now
        /// Too soon: ask again then (the caller schedules it once).
        case later(Date)
        /// A turn is already waiting; nothing to do.
        case waiting
        /// The limit was just reached: say so, once.
        case giveUp
        /// Given up earlier; nothing to do.
        case stopped
    }

    /// Fresh starts since the count last began.
    private(set) var attempts = 0
    /// The last fresh start.
    private(set) var last: Date?
    /// The turn already handed out, if any.
    private(set) var pending: Date?
    private(set) var gaveUp = false

    /// The wait after `attempts` fresh starts in a row before the next one.
    static func wait(after attempts: Int) -> TimeInterval {
        guard attempts > 0 else { return 0 }
        return min(longest, spacing * pow(2, Double(min(attempts, 16) - 1)))
    }

    /// Someone wants the worker started afresh.
    mutating func ask(at now: Date) -> Decision {
        if gaveUp { return .stopped }
        if attempts >= Self.limit {
            gaveUp = true
            pending = nil
            return .giveUp
        }
        let earliest = last.map { $0.addingTimeInterval(max(Self.spacing, Self.wait(after: attempts))) } ?? .distantPast
        if now >= earliest {
            attempts += 1
            last = now
            pending = nil
            return .now
        }
        if pending != nil { return .waiting }
        pending = earliest
        return .later(earliest)
    }

    /// Its worker started (a load WebKit answered without an error). A turn
    /// still waiting is no longer needed. Only a start `healthy` or more
    /// after the last fresh start begins the count again: one that starts
    /// and dies a minute later is still counted. Never after giving up.
    mutating func started(at now: Date) {
        pending = nil
        guard !gaveUp else { return }
        if last.map({ now.timeIntervalSince($0) >= Self.healthy }) ?? true { clear() }
    }

    /// A turn handed out by `later` that its caller is now taking up.
    func isPending(_ date: Date) -> Bool { pending == date }

    private mutating func clear() {
        attempts = 0
        gaveUp = false
        pending = nil
    }
}
