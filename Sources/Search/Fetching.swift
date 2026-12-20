import AppKit
import SwiftUI
import WebKit

/// A download visible in the Downloads panel. Resume data and the cookie
/// store it was asked with live only for this process; neither is part of
/// the saved history.
@MainActor
final class FetchEntry: ObservableObject, Identifiable {
    enum State: Equatable {
        case downloading
        case pausing
        case paused
        case resuming
        case failed
    }

    enum StopAction: Equatable {
        case pause
        case cancel
    }

    let id = UUID()
    @Published private(set) var state: State = .downloading {
        didSet { resetSpeed() }
    }
    @Published private(set) var name: String
    @Published private(set) var fraction: Double?
    @Published private(set) var completedBytes: Int64 = 0
    @Published private(set) var totalBytes: Int64 = 0
    @Published private(set) var errorDescription: String?
    /// Still downloading, but nothing has come in for `stallAfter`: a
    /// server gone quiet or a connection dropped without an error, which
    /// WebKit can take minutes to give up on. Only the row's word changes.
    @Published private(set) var stalled = false
    var stallAfter: TimeInterval = 10
    private var stallWatch: Task<Void, Never>?
    private var speedSample: (bytes: Int64, time: TimeInterval)?
    private var bytesPerSecond: Double?

    var speedLabel: String? {
        guard let bytesPerSecond else {
            return nil
        }
        let megabytes = bytesPerSecond >= 1_000_000
        let rate = bytesPerSecond / (megabytes ? 1_000_000 : 1_000)
        let number = max(rate, 0.1).formatted(.number.precision(.fractionLength(0...1)))
        return (rate < 0.1 ? "<" : "") + number + (megabytes ? " MB/s" : " KB/s")
    }

    private func resetSpeed() {
        speedSample = nil
        bytesPerSecond = nil
    }

    /// Sample on the row's existing progress updates. Half a second of
    /// bytes smooths out bursts without a timer or another redraw.
    private func measureSpeed(_ completed: Int64, at time: TimeInterval) {
        guard let sample = speedSample, completed > completedBytes else {
            speedSample = (completed, time)
            bytesPerSecond = nil
            return
        }
        let elapsed = time - sample.time
        guard elapsed >= 0.5 else {
            return
        }
        bytesPerSecond = Double(completed - sample.bytes) / elapsed
        speedSample = (completed, time)
    }

    private struct PartialFileVersion: Equatable {
        let volume: UInt64
        let inode: UInt64
        let size: UInt64
        let modified: Date
    }

    /// What the row says while WebKit is stopping it.
    var stopping: String {
        pendingStop == .cancel ? "Cancelling…" : "Pausing…"
    }
    var canPause: Bool {
        state == .downloading && request.map(Self.replayable) == true
    }
    var canResume: Bool {
        (state == .paused || state == .failed) && resumeData != nil && store != nil
            && request.map(Self.replayable) != false
    }
    /// Asked again from the start: only a plain GET or HEAD. A download a
    /// form sent (a POST, a body) would send the form again.
    var canRetry: Bool {
        state == .failed && store != nil && request.map(Self.replayable) == true
    }

    static func replayable(_ request: URLRequest) -> Bool {
        ["GET", "HEAD"].contains((request.httpMethod ?? "GET").uppercased())
            && request.httpBody == nil && request.httpBodyStream == nil
    }

    // These are deliberately in-memory only. The store carries the cookies
    // the download was asked with, and a resume or retry asks with the same
    // ones: a private tab's never reach the others, nor theirs a private one.
    var resumeData: Data?
    var request: URLRequest?
    /// History cleared while it was under way. `request` stays, for Resume
    /// and Retry, but its address is no longer offered or kept.
    @Published var addressForgotten = false
    /// The profile of the window it was asked from: only that profile's
    /// Downloads lists it.
    var profile: UUID?
    /// When it was asked for: a partial Clear History forgets the
    /// addresses of the ones asked for in its range only.
    let began = Date()
    /// For Copy Address on the row.
    var address: String? {
        addressForgotten ? nil : Keep.address(of: request?.url)
    }
    /// The page's own view while it is there; the row never keeps it, nor
    /// its web process, alive once its tab has closed.
    weak var webView: WKWebView?
    private(set) var store: WKWebsiteDataStore?
    var destination: URL?
    /// The name asked for, before " 2" and so on: a retry is numbered afresh.
    var retryName: String
    /// Going to the downloads folder of its own accord, not to one you
    /// picked: a refusal there is the folder's, and is asked about once.
    var inDefaultFolder = false
    /// Already asked about once after the folder refused it (idea 1324).
    var askedAfterRefusal = false
    var download: WKDownload?
    @Published var pendingStop: StopAction?
    /// Lit for a moment when its link was clicked again while it was
    /// still coming in (idea 512): the row you were sent to see.
    @Published var spotlit = false
    var operationID = UUID()
    private var destinationWasAbsent: Bool?
    private var partialFileVersion: PartialFileVersion?

    init(name: String, request: URLRequest?, webView: WKWebView?) {
        self.name = name
        self.retryName = name
        self.request = request
        self.webView = webView
        self.store = webView?.configuration.websiteDataStore
    }

    func began(_ download: WKDownload, operationID: UUID? = nil) {
        if let operationID, self.operationID != operationID {
            return
        }
        self.download = download
        pendingStop = nil
        resumeData = nil
        errorDescription = nil
        state = .downloading
        self.operationID = UUID()
        watchForStall()
    }

    /// Starts the count again from now; each byte that comes in calls it.
    private func watchForStall() {
        stallWatch?.cancel()
        if stalled {
            stalled = false
        }
        let wait = stallAfter
        stallWatch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, self.state == .downloading else {
                return
            }
            self.resetSpeed()
            self.stalled = true
        }
    }

    func record(
        _ progress: Progress,
        trackFile: Bool = true,
        at time: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        // Set only on a change: each one draws the download's row again.
        let completed = max(0, progress.completedUnitCount)
        let total = max(0, progress.totalUnitCount)
        if total > 0 && completed >= total {
            resetSpeed()
        } else if state == .downloading, completedBytes != completed {
            measureSpeed(completed, at: time)
        }
        if completedBytes != completed {
            completedBytes = completed
            if state == .downloading {
                watchForStall()
            }
        }
        if totalBytes != total {
            totalBytes = total
        }
        let now = total > 0 ? min(1, max(0, Double(completed) / Double(total))) : nil
        if fraction != now {
            fraction = now
        }
        if trackFile {
            trackPartialFile()
        }
    }

    /// At a terminal callback progress can be ahead of the last queued KVO
    /// measurement. Refresh size and date only for a file identity already
    /// claimed during active progress; never claim an unknown path here.
    func recordTerminal(_ progress: Progress) {
        record(progress, trackFile: false)
        guard destinationWasAbsent == true,
              let destination,
              let expected = partialFileVersion,
              let current = Self.partialFileVersion(at: destination),
              current.volume == expected.volume,
              current.inode == expected.inode else {
            return
        }
        partialFileVersion = current
    }

    func reached(_ file: URL) {
        if destination != file {
            destinationWasAbsent = !FileManager.default.fileExists(atPath: file.path)
            partialFileVersion = nil
        } else if destinationWasAbsent == nil {
            destinationWasAbsent = !FileManager.default.fileExists(atPath: file.path)
        }
        destination = file
        name = file.lastPathComponent
    }

    /// The output URL is initially required to be absent. Claim it only after
    /// WebKit reports real byte progress, then keep the latest file identity
    /// observed during that transfer. Discard paths only while that identity,
    /// size and modification time still match.
    func discardOwnedPartialFile() {
        guard destinationWasAbsent == true,
              let destination,
              let expected = partialFileVersion,
              Self.partialFileVersion(at: destination) == expected else {
            return
        }
        try? FileManager.default.removeItem(at: destination)
    }

    /// Whether a resume would go on writing the file this download began and
    /// nothing else: WebKit appends to whatever is at the path. A file put
    /// there meanwhile, or the partial one changed, and it starts over instead.
    var partialFileIsOurs: Bool {
        guard let destination else {
            return true
        }
        let current = Self.partialFileVersion(at: destination)
        guard let expected = partialFileVersion else {
            return current == nil
        }
        return destinationWasAbsent == true && current == expected
    }

    /// The partial file is not ours any more: its resume data is let go, and
    /// only Retry, to a name of its own, is left.
    func lostPartialFile() {
        resumeData = nil
        errorDescription = "The file changed while the download was stopped."
        state = .failed
    }

    func stopped(_ action: StopAction, data: Data?) {
        download = nil
        pendingStop = nil
        resumeData = action == .pause ? data : nil
        if action == .cancel {
            clear()
            return
        }
        if data != nil {
            errorDescription = nil
            state = .paused
        } else {
            // WKDownload explicitly returns nil when its server cannot
            // produce resume data. Retry stays, where it may.
            errorDescription = "The server doesn't let this download pause."
            state = .failed
        }
    }

    func failed(_ error: Error, resumeData: Data?) {
        download = nil
        pendingStop = nil
        // Resuming picks up the same partial file, so a failure writing that
        // file would only fail again: Retry starts it fresh instead.
        self.resumeData = Self.failedWritingFile(error) ? nil : resumeData
        errorDescription = Self.reason(for: error)
        state = .failed
    }

    func preparingToStop(_ action: StopAction) -> UUID {
        state = .pausing
        pendingStop = action
        operationID = UUID()
        return operationID
    }

    func preparingToStart(destination: URL? = nil) -> UUID {
        state = .resuming
        errorDescription = nil
        // A retry writes a file of its own, even at the same path: nothing
        // claimed for the last attempt is claimed for this one.
        if let destination {
            self.destination = destination
            destinationWasAbsent = nil
            partialFileVersion = nil
        }
        operationID = UUID()
        return operationID
    }

    func resetProgress() {
        resetSpeed()
        fraction = 0
        completedBytes = 0
        totalBytes = 0
    }

    func clear() {
        resumeData = nil
        request = nil
        webView = nil
        store = nil
        destination = nil
        destinationWasAbsent = nil
        partialFileVersion = nil
        download = nil
        pendingStop = nil
        operationID = UUID()
        errorDescription = nil
        stallWatch?.cancel()
        resetSpeed()
        stalled = false
        fraction = nil
        completedBytes = 0
        totalBytes = 0
    }

    static func failedWritingFile(_ error: Error) -> Bool {
        let error = error as NSError
        guard error.domain == NSURLErrorDomain else {
            return false
        }
        return [
            NSURLErrorCannotCreateFile,
            NSURLErrorCannotOpenFile,
            NSURLErrorCannotWriteToFile,
            NSURLErrorCannotMoveFile,
            NSURLErrorCannotRemoveFile,
        ].contains(error.code)
    }

    /// The folder said no: WebKit's "Cannot create file" (the Networking
    /// process writes the file, and macOS's Files and Folders privacy can
    /// keep it out of Downloads even when Search itself may write there),
    /// or a permission error from the file system, as itself or beneath.
    nonisolated static func refusedByFolder(_ error: Error) -> Bool {
        var error: NSError? = error as NSError
        while let found = error {
            switch found.domain {
            case NSURLErrorDomain where [
                NSURLErrorCannotCreateFile,
                NSURLErrorCannotOpenFile,
                NSURLErrorNoPermissionsToReadFile,
            ].contains(found.code):
                return true
            case NSCocoaErrorDomain where [
                NSFileWriteNoPermissionError,
                NSFileNoSuchFileError,
                NSFileWriteVolumeReadOnlyError,
                NSFileWriteUnknownError,
            ]
            .contains(found.code):
                return true
            case NSPOSIXErrorDomain where [Int(EPERM), Int(EACCES), Int(EROFS)].contains(found.code):
                return true
            default:
                error = found.userInfo[NSUnderlyingErrorKey] as? NSError
            }
        }
        return false
    }

    private static func reason(for error: Error) -> String {
        let text = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "The download failed for an unknown reason." : text
    }

    private func trackPartialFile() {
        guard completedBytes > 0,
              destinationWasAbsent == true,
              let destination,
              let current = Self.partialFileVersion(at: destination) else {
            return
        }
        if let previous = partialFileVersion,
           (previous.volume != current.volume || previous.inode != current.inode) {
            return
        }
        partialFileVersion = current
    }

    private static func partialFileVersion(at url: URL) -> PartialFileVersion? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let volume = (attributes[.systemNumber] as? NSNumber)?.uint64Value,
              let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
              let size = (attributes[.size] as? NSNumber)?.uint64Value,
              let modified = attributes[.modificationDate] as? Date else {
            return nil
        }
        return PartialFileVersion(volume: volume, inode: inode, size: size, modified: modified)
    }
}

/// One profile's downloads button: its circle shows only the downloads asked
/// for from that profile's windows (Fetches.gauge).
@MainActor
final class FetchGauge: ObservableObject {
    /// A running download, or one just done: the circle is up.
    @Published fileprivate(set) var showing = false
    /// How far the running ones are, together; nil while none says its size.
    @Published fileprivate(set) var fraction: Double?
    /// Everything finished, and the circle says so for a moment before it goes.
    @Published fileprivate(set) var done = false
    /// How many downloads have begun, for the button's pulse. A resume or a
    /// retry is the same download going on, asked for from its own row, and
    /// isn't counted. A private one is: it puts up the same circle.
    @Published fileprivate(set) var started = 0
    /// Rows in its Downloads list, which keep the button there.
    @Published fileprivate(set) var listed = false
    fileprivate var leaving: DispatchWorkItem?
}

// Downloads, seen while they happen. Successful files are recorded by Loot;
// these entries only describe active and recoverable downloads.
@MainActor
final class Fetches: ObservableObject {
    @Published private(set) var entries: [FetchEntry] = [] {
        didSet { relist() }
    }

    private var gauges: [UUID: FetchGauge] = [:]

    /// A profile's button, made the first time it is asked for.
    func gauge(of profile: UUID) -> FetchGauge {
        if let made = gauges[profile] {
            return made
        }
        let made = FetchGauge()
        made.listed = entries.contains { $0.profile == profile }
        // A download can still report progress after its window and
        // profile have gone (#2118). Don't put its button back.
        if !Loot.wasDeleted(profile) {
            gauges[profile] = made
        }
        return made
    }

    func forgetGauge(of profile: UUID) {
        gauges.removeValue(forKey: profile)?.leaving?.cancel()
    }

    private func relist() {
        for (profile, gauge) in gauges {
            let listed = entries.contains { $0.profile == profile }
            if gauge.listed != listed {
                gauge.listed = listed
            }
        }
    }

    /// How long the circle stays once the last download is in.
    static let linger: TimeInterval = 5

    struct StopOperation {
        let download: WKDownload
        let entry: FetchEntry?
        let operationID: UUID
    }

    struct StartOperation {
        let entry: FetchEntry
        /// The page's view if it is still there; otherwise one made for this
        /// attempt on the same store, kept only until the attempt ends.
        let webView: WKWebView
        let helper: Bool
        let request: URLRequest?
        let resumeData: Data?
        let operationID: UUID
    }

    struct Ended {
        let owner: Browser
        let announceFailure: Bool
    }

    private final class Running {
        let download: WKDownload
        let entry: FetchEntry?
        // WKDownload.delegate is weak. Keep its Browser alive while it needs
        // to receive callbacks, then release it as soon as the attempt stops.
        let owner: Browser
        /// The view made for a resume or retry, whose page is gone: kept for
        /// this attempt only. A tab's own view is never kept here.
        let helper: WKWebView?
        let listed: Bool
        /// Whose button shows it: the profile of the window it was asked from.
        var profile: UUID {
            owner.profileID
        }
        var watch: NSKeyValueObservation?
        var shown: Progress?
        var stopAction: FetchEntry.StopAction?
        var operationID = UUID()

        init(_ download: WKDownload, entry: FetchEntry?, owner: Browser, helper: WKWebView?, listed: Bool) {
            self.download = download
            self.entry = entry
            self.owner = owner
            self.helper = helper
            self.listed = listed
        }
    }

    private var running: [ObjectIdentifier: Running] = [:]

    /// The same file asked for again (idea 512, #829): one already coming
    /// in, or one downloaded before whose file is still where it was saved.
    enum Twice {
        case underWay(FetchEntry)
        case kept(Keep)
    }

    /// What `url` was asked for before, in `profile`'s Downloads: matched
    /// on the address as the Completed list keeps it (no password, never a
    /// blob: or data: one), so a file whose address went with the history
    /// is never matched. `besides`: the download asking, never its own twin.
    static func twice(
        of url: URL?,
        profile: UUID,
        besides own: FetchEntry?,
        entries: [FetchEntry],
        kept: [Keep],
        exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> Twice? {
        guard let address = Keep.address(of: url) else {
            return nil
        }
        if let going = entries.first(where: { entry in
            entry !== own && entry.profile == profile && !entry.addressForgotten && entry.state != .failed
                && Keep.address(of: entry.request?.url) == address
        }) {
            return .underWay(going)
        }
        if let keep = kept.first(where: { $0.address == address && exists($0.path) }) {
            return .kept(keep)
        }
        return nil
    }

    /// How many downloads are actively transferring right now, private ones
    /// included, so Quit can warn before stopping them (#1528, idea 1154).
    var activeCount: Int {
        running.count
    }

    /// A download has begun. Private downloads are tracked for cleanup and
    /// aggregate progress, but never become entries in the shared panel.
    @discardableResult
    func start(
        _ download: WKDownload,
        owner: Browser,
        webView: WKWebView?,
        listed: Bool,
        entry continuing: FetchEntry? = nil,
        operationID: UUID? = nil,
        helper: WKWebView? = nil
    ) -> Bool {
        if let continuing, let operationID, continuing.operationID != operationID {
            return false
        }

        let entry: FetchEntry?
        if let continuing {
            continuing.request = continuing.request ?? download.originalRequest.map { $0 as URLRequest }
            continuing.began(download, operationID: operationID)
            entry = continuing
        } else {
            let request = download.originalRequest.map { $0 as URLRequest }
            let suggested = request?.url?.lastPathComponent
            let name = suggested.flatMap { $0.isEmpty ? nil : $0 } ?? "download"
            let made = FetchEntry(name: name, request: request, webView: webView)
            made.download = download
            made.profile = owner.profileID
            if listed {
                entries.append(made)
            }
            entry = made
            gauge(of: owner.profileID).started += 1
        }

        let item = Running(download, entry: entry, owner: owner, helper: helper, listed: listed || continuing != nil)
        running[ObjectIdentifier(download)] = item
        let gauge = gauge(of: owner.profileID)
        gauge.leaving?.cancel()
        gauge.leaving = nil
        gauge.done = false
        gauge.showing = true
        item.watch = download.progress.observe(\.fractionCompleted) { [weak self] _, _ in
            DispatchQueue.main.async { self?.measureSoon() }
        }
        measure()
        return true
    }

    /// Destination chosen by the browser, or remembered for a resumed attempt.
    func destination(for download: WKDownload) -> URL? {
        running[ObjectIdentifier(download)]?.entry?.destination
    }

    /// Where the file is going, known: its progress is put on it, for the
    /// Finder's bar under the file and the Dock's Downloads stack.
    func going(_ download: WKDownload, to file: URL, cancel: @escaping @Sendable () -> Void) {
        guard let item = running[ObjectIdentifier(download)] else {
            return
        }
        if let shown = item.shown, shown.fileURL == file {
            shown.completedUnitCount = download.progress.completedUnitCount
            item.entry?.record(download.progress)
            return
        }
        item.entry?.reached(file)
        let shown = Progress(totalUnitCount: max(1, download.progress.totalUnitCount))
        shown.kind = .file
        shown.fileOperationKind = .downloading
        shown.fileURL = file
        shown.isCancellable = true
        // Finder cancellation can complete without a WKDownload delegate
        // failure callback, so its handler owns the same cleanup path.
        shown.cancellationHandler = cancel
        shown.completedUnitCount = download.progress.completedUnitCount
        shown.publish()
        item.shown = shown
        item.entry?.record(download.progress)
    }

    func entry(for download: WKDownload) -> FetchEntry? {
        running[ObjectIdentifier(download)]?.entry
    }

    func beginStop(_ entry: FetchEntry, action: FetchEntry.StopAction) -> StopOperation? {
        guard entry.state == .downloading,
              let download = entry.download,
              let item = running[ObjectIdentifier(download)],
              item.entry === entry else {
            return nil
        }
        let token = entry.preparingToStop(action)
        item.stopAction = action
        item.operationID = token
        return StopOperation(download: download, entry: entry, operationID: token)
    }

    /// The Finder can cancel a private download too, so this overload works
    /// from the active WebKit download rather than requiring a visible row.
    func beginFinderStop(_ download: WKDownload) -> StopOperation? {
        guard let item = running[ObjectIdentifier(download)] else {
            return nil
        }
        if let entry = item.entry {
            if entry.state == .pausing {
                _ = upgradeStopToCancel(entry)
                return nil
            }
            return beginStop(entry, action: .cancel)
        }
        let token = UUID()
        item.stopAction = .cancel
        item.operationID = token
        return StopOperation(download: download, entry: nil, operationID: token)
    }

    /// Finish a pause or cancellation even when WebKit sends no delegate
    /// callback. The operation token rejects a late completion from an older
    /// attempt after the user has already resumed or retried it.
    func stopped(_ operation: StopOperation, resumeData: Data?) -> Ended? {
        let key = ObjectIdentifier(operation.download)
        guard let item = running[key],
              item.operationID == operation.operationID,
              let action = item.stopAction else {
            return nil
        }
        if let entry = operation.entry {
            guard entry.operationID == operation.operationID,
                  entry.pendingStop == action else {
                return nil
            }
            catchUp()
            entry.recordTerminal(operation.download.progress)
            if action == .cancel {
                entry.discardOwnedPartialFile()
            }
            entry.stopped(action, data: resumeData)
            if action == .cancel {
                remove(entry)
            }
        }
        guard let ended = take(operation.download) else {
            return nil
        }
        settle(ended.profile, succeeded: false)
        return Ended(owner: ended.owner, announceFailure: false)
    }

    func beginResume(_ entry: FetchEntry) -> StartOperation? {
        guard entry.canResume, let data = entry.resumeData, let store = entry.store else {
            return nil
        }
        guard entry.partialFileIsOurs else {
            entry.lostPartialFile()
            return nil
        }
        let (webView, helper) = Self.view(for: entry, store: store)
        let token = entry.preparingToStart()
        return StartOperation(
            entry: entry,
            webView: webView,
            helper: helper,
            request: entry.request,
            resumeData: data,
            operationID: token
        )
    }

    /// `destination` is asked for once the partial file is let go, so a
    /// retry can have the name back.
    func beginRetry(_ entry: FetchEntry, destination: () -> URL) -> StartOperation? {
        guard entry.canRetry, let request = entry.request, let store = entry.store else {
            return nil
        }
        entry.discardOwnedPartialFile()
        let (webView, helper) = Self.view(for: entry, store: store)
        let token = entry.preparingToStart(destination: destination())
        entry.resumeData = nil
        entry.resetProgress()
        return StartOperation(
            entry: entry,
            webView: webView,
            helper: helper,
            request: request,
            resumeData: nil,
            operationID: token
        )
    }

    /// The page's view while its tab is open; once it has closed, a view of
    /// the attempt's own on the same store, so the same cookies go with it
    /// and no others. It shows no page and runs no extension.
    private static func view(for entry: FetchEntry, store: WKWebsiteDataStore) -> (WKWebView, Bool) {
        if let page = entry.webView, page.configuration.websiteDataStore === store {
            return (page, false)
        }
        Store.network()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        configuration.processPool = Web.pool
        configuration.applicationNameForUserAgent = Web.userAgentName
        return (WKWebView(frame: .zero, configuration: configuration), true)
    }

    /// A new WKDownload returned from either WebKit resume API joins the same
    /// row. An obsolete callback is canceled before it can replace newer work.
    func accepts(_ operation: StartOperation) -> Bool {
        operation.entry.state == .resuming && operation.entry.operationID == operation.operationID
    }

    /// Cancel can race the small interval after WebKit accepted resume/retry
    /// but before it returned the new WKDownload. Invalidating this token
    /// makes that callback cancel its download instead of reviving this row.
    func removeStarting(_ entry: FetchEntry) {
        guard entry.state == .resuming else {
            return
        }
        entry.discardOwnedPartialFile()
        remove(entry)
    }

    /// Turn an in-flight pause into a discard while keeping the original
    /// cancel completion token, which is the reliable cleanup callback.
    func upgradeStopToCancel(_ entry: FetchEntry) -> Bool {
        guard entry.state == .pausing,
              let download = entry.download,
              let item = running[ObjectIdentifier(download)],
              item.entry === entry else {
            return false
        }
        entry.pendingStop = .cancel
        item.stopAction = .cancel
        return true
    }

    /// Arrived. The Dock's Downloads stack is told, as Safari tells it, and
    /// bounces. Successful files move to Loot and no longer remain as entries.
    func finish(_ download: WKDownload, file: URL?) -> Ended? {
        guard let item = running[ObjectIdentifier(download)] else {
            return nil
        }
        if let entry = item.entry {
            remove(entry)
        }
        guard let ended = take(download) else {
            return nil
        }
        if let file {
            DistributedNotificationCenter.default().post(
                name: Notification.Name("com.apple.DownloadFileFinished"),
                object: file.path
            )
        }
        settle(ended.profile, succeeded: true)
        return Ended(owner: ended.owner, announceFailure: false)
    }

    /// Failed or canceled. Preserve resume data and the real WebKit error for
    /// visible entries, while intentional pause/cancel callbacks stay quiet.
    func fail(_ download: WKDownload, error: Error, resumeData: Data?) -> Ended? {
        guard let item = running[ObjectIdentifier(download)] else {
            return nil
        }
        // The cancel completion provides authoritative resume data. A
        // delegate failure may arrive first with nil, so keep tracking until
        // that completion decides whether this was a pause or a discard.
        if item.stopAction != nil {
            return nil
        }
        if let entry = item.entry {
            catchUp()
            entry.recordTerminal(download.progress)
            entry.failed(error, resumeData: resumeData)
            // A private download has no row to resume it from: what it
            // left half-written goes.
            if !item.listed {
                entry.discardOwnedPartialFile()
            }
        }
        guard let ended = take(download) else {
            return nil
        }
        settle(ended.profile, succeeded: false)
        return Ended(owner: ended.owner, announceFailure: true)
    }

    /// Destination selection canceled, so remove the provisional row and all
    /// active bookkeeping without presenting an error.
    func destinationCancelled(_ download: WKDownload) -> Ended? {
        guard let item = running[ObjectIdentifier(download)] else {
            return nil
        }
        if let entry = item.entry {
            remove(entry)
        }
        guard let ended = take(download) else {
            return nil
        }
        settle(ended.profile, succeeded: false)
        return Ended(owner: ended.owner, announceFailure: false)
    }

    /// Remove a paused or failed row, discarding its in-memory resume state.
    func removeStopped(_ entry: FetchEntry) {
        guard entry.state == .paused || entry.state == .failed else {
            return
        }
        entry.discardOwnedPartialFile()
        remove(entry)
    }

    private func remove(_ entry: FetchEntry) {
        entries.removeAll { $0 === entry }
        entry.clear()
    }

    private func take(_ download: WKDownload) -> Running? {
        guard let item = running.removeValue(forKey: ObjectIdentifier(download)) else {
            return nil
        }
        item.watch?.invalidate()
        item.shown?.unpublish()
        item.entry?.download = nil
        return item
    }

    /// The profile's last one in: its circle says so, then goes. One that
    /// failed with nothing else of the profile's running takes the circle
    /// away at once. Stopped entries do not count as activity and cannot
    /// leave a spinning ring behind.
    private func settle(_ profile: UUID, succeeded: Bool) {
        guard !running.values.contains(where: { $0.profile == profile }) else {
            return measure()
        }
        guard let gauge = gauges[profile] else {
            return
        }
        guard succeeded else {
            gauge.showing = false
            gauge.done = false
            gauge.fraction = nil
            return
        }
        gauge.fraction = 1
        gauge.done = true
        let work = DispatchWorkItem { [weak self, weak gauge] in
            guard let self, let gauge, !running.values.contains(where: { $0.profile == profile }) else {
                return
            }
            gauge.showing = false
            gauge.done = false
            gauge.fraction = nil
        }
        gauge.leaving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Fetches.linger, execute: work)
    }

    /// A download's progress changes hundreds of times a second on a fast
    /// line; the rows, the button and the Dock are brought up to date ten
    /// times a second at most, each time with the file checked on disk. The
    /// first change at once: it is what claims the file being written, and a
    /// download that fails in its first moments is resumed from that file.
    private var measuring = false
    private func measureSoon() {
        guard !measuring else {
            return
        }
        measure()
        measuring = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.measuring = false
            self?.measure()
        }
    }

    /// Anything a download did since the last measuring, before its end is
    /// taken down: the end reads what was last measured.
    private func catchUp() {
        if measuring {
            measure()
        }
    }

    /// Each profile's running downloads, together, in whole percents; each
    /// file's own progress and row are brought up to date on the way.
    private func measure() {
        var sums: [UUID: (total: Int64, completed: Int64, sized: Bool)] = [:]
        for item in running.values {
            let progress = item.download.progress
            var sum = sums[item.profile] ?? (0, 0, true)
            if progress.totalUnitCount > 0 {
                sum.total += progress.totalUnitCount
                sum.completed += progress.completedUnitCount
            } else {
                sum.sized = false
            }
            sums[item.profile] = sum
            if let shown = item.shown {
                if progress.totalUnitCount > 0, shown.totalUnitCount != progress.totalUnitCount {
                    shown.totalUnitCount = progress.totalUnitCount
                }
                shown.completedUnitCount = progress.completedUnitCount
            }
            item.entry?.record(progress)
        }
        for (profile, sum) in sums {
            let now: Double? = sum.sized && sum.total > 0
                ? (Double(sum.completed) / Double(sum.total) * 100).rounded() / 100 : nil
            guard let gauge = gauges[profile] else {
                continue
            }
            if now != gauge.fraction {
                gauge.fraction = now
            }
        }
    }
}

/// The circle in the chrome, beside the other doors: filling while files
/// come, an arrow a moment once they are in. A click opens Downloads,
/// wherever Settings says (see Browser.showDownloads) — beside it, as the
/// side panel's card floating there (DownloadsFloat), among them.
struct FetchDoor: View {
    /// How far the icon swells when a download starts, and how long it takes
    /// each way. Under Reduce Motion it goes nowhere, for the same length: a
    /// keyframe of no length comes out as not a number, and AppKit stops the
    /// whole app over a transform like that.
    static func pulse(reduced: Bool, light: Bool) -> (peak: CGFloat, up: Double, down: Double) {
        let seconds = light ? 0.16 : 0.3
        return (reduced ? 1 : 1.35, seconds * 0.4, seconds * 0.6)
    }

    @ObservedObject var browser: Browser
    @ObservedObject var gauge: FetchGauge
    @ObservedObject var prefs: Preferences
    /// Which side of it the floating card stands on: under it in the row,
    /// beside it at the column's foot.
    let arrowEdge: Edge
    /// Whether this is the copy the person can see. With the doors up or at
    /// the foot, the column draws both rows and hides the one not in use, and
    /// both copies hear the list being asked for: the hidden one standing the
    /// card beside a button nobody sees put it at the column's top (#1350).
    let live: Bool
    @Environment(\.greys) private var greys

    @State private var hovering = false
    /// The check a finished download shows for a moment, with Settings ›
    /// Appearance › Animate downloads (DownloadFlight.check).
    @State private var checkGone = false
    /// Its view, for the card to stand beside. Held, not drawn from.
    @State private var spot = Spot()

    private final class Spot {
        weak var view: NSView?
    }

    init(browser: Browser, gauge: FetchGauge, arrowEdge: Edge = .bottom, live: Bool = true) {
        self.browser = browser
        self.gauge = gauge
        self.prefs = browser.prefs
        self.arrowEdge = arrowEdge
        self.live = live
    }

    /// Whether it is in the row, for those that make room for it. Its list
    /// hanging keeps it there: ⇧⌘J asks for the list with nothing coming in
    /// and the button otherwise away, and the list needs it to hang from.
    static func shows(_ gauge: FetchGauge, _ prefs: Preferences, hanging: Bool = false) -> Bool {
        gauge.showing || gauge.listed || prefs.alwaysShowsDownloads || hanging
    }

    private var wantsCheck: Bool {
        prefs.animatesDownloads && !Motion.reduced
    }
    private var checking: Bool {
        gauge.done && wantsCheck && !checkGone
    }

    private func float(_ on: Bool) {
        guard on else {
            return DownloadsFloat.hide(for: browser, animated: true)
        }
        guard live, let view = spot.view, view.window != nil else {
            return
        }
        DownloadsFloat.show(browser, from: view, edge: arrowEdge)
    }

    var body: some View {
        // Always there with Settings › Downloads › Always show the downloads
        // button: an arrow at rest, the circle while a file comes in.
        if Self.shows(gauge, prefs, hanging: browser.downloadsHanging) {
            Button { browser.showDownloads(toggles: true) } label: {
                FetchGlyph(
                    gauge: gauge,
                    rest: hovering ? Palette.ink.opacity(0.7) : Palette.muted,
                    check: checking
                )
                // A quick file's ring is gone before anyone looks, and people
                // click again. A timeline rather than a state set and set back:
                // it rests at 1 however it ends, a second download only takes
                // over from where the first has got to, and nothing runs after.
                // A download beginning beats it (below), and the button that
                // a download brings in hears none: it has its scale-in alone.
                // A download's flight beats it as it lands (DownloadFlight).
                .keyframeAnimator(initialValue: CGFloat(1), trigger: browser.doorBeat) { icon, scale in
                    icon.scaleEffect(scale)
                } keyframes: { _ in
                    let pulse = Self.pulse(reduced: Motion.reduced, light: Motion.light)
                    CubicKeyframe(pulse.peak, duration: pulse.up)
                    CubicKeyframe(1, duration: pulse.down)
                }
                .frame(width: 26, height: 26)
                .background(
                    // A door's hover (Door), on any ground: an opaque grey
                    // stood darker than its neighbours' on glass (idea 1034).
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(hovering ? greys.hover : .clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .shortcutHelp("Downloads", "history.downloads")
            .background(ButtonSpot { view in
                spot.view = view
                if live {
                    browser.doorSpot.view = view
                }
                if browser.downloadsHanging {
                    float(true)
                }
            })
            // Every button of the profile's windows pulses as one of its downloads begins;
            // the window a flight is coming to waits for it to land.
            .onChange(of: gauge.started) { _, _ in
                if live, browser.flight == nil {
                    browser.doorBeat += 1
                }
            }
            .onChange(of: gauge.done) { _, done in
                checkGone = false
                guard done, wantsCheck else {
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + DownloadFlight.check) {
                    withAnimation(.easeOut(duration: DownloadFlight.checkFade)) { checkGone = true }
                }
            }
            .onChange(of: browser.downloadsHanging) { _, on in float(on) }
            // The doors moving while the list hangs: it follows them.
            .onChange(of: live) { _, live in
                float(browser.downloadsHanging)
                if live {
                    browser.doorSpot.view = spot.view
                }
            }
            .onDisappear {
                DownloadsFloat.hide(for: browser)
                if browser.doorSpot.view === spot.view {
                    browser.doorSpot.view = nil
                }
            }
            .transition(.scale(scale: 0.6).combined(with: .opacity))
            .animation(Motion.quick, value: gauge.done)
            .animation(.easeOut(duration: DownloadFlight.checkFade), value: checkGone)
            .animation(Motion.quick, value: gauge.showing)
            .animation(Motion.quick, value: hovering)
        }
    }
}

/// What the downloads button shows: an arrow at rest, the ring while files
/// come in, and once they are in an arrow, or with Settings › Appearance ›
/// Animate downloads, a check for a moment. Also the tab at the window's
/// edge, the column folded away (DownloadsEdge).
struct FetchGlyph: View {
    @ObservedObject var gauge: FetchGauge
    /// The resting arrow's colour.
    var rest: Color = Palette.muted
    var ink: Color = Palette.ink
    var check = false

    var body: some View {
        ZStack {
            if !gauge.showing {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(rest)
                    .transition(.opacity)
            } else if gauge.done {
                if check {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ink.opacity(0.75))
                        .transition(.opacity)
                } else {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ink.opacity(0.75))
                        .transition(.opacity)
                }
            } else if let fraction = gauge.fraction {
                Circle()
                    .stroke(Palette.muted.opacity(0.3), lineWidth: 1.5)
                Circle()
                    .trim(from: 0, to: max(0.02, fraction))
                    .stroke(ink.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(Motion.timed(.easeOut(duration: 0.2)), value: fraction)
            } else {
                // No size given: turning, on Core Animation's time.
                Ring(size: 12)
            }
        }
        .frame(width: 12, height: 12)
    }
}
