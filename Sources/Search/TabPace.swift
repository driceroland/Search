import Combine
import QuartzCore

// What pages out of sight say about themselves, told to the window together.
//
// A mail or a chat left open keeps changing its title, its icon and its
// address, and each change told the window by itself. Its row is little to
// draw, but SwiftUI goes through the whole window for any change at all:
// with 40 tabs, three pages counting in their titles ten times a second cost
// Search twenty times the work the pages did (#2878).
//
// So the tabs behind share one clock: the first change is on screen by the
// next frame, along with whatever came with it, and the ones after wait for
// the next beat, half a second on. Only the drawing waits. The values are
// always the page's own, and what listens to them ($title, $address) hears
// each one as it comes. The page in front, and any not in the row (a peek, a
// small window), are told at once, as before.

@MainActor
enum TabPace {
    static let every: TimeInterval = 0.5
    /// A page's title, address and icon come one after the other.
    static let together: TimeInterval = 1.0 / 60

    private static let waiting = NSHashTable<Tab>.weakObjects()
    private static var last: TimeInterval = -.infinity
    private static var queued = false

    static func changing(_ tab: Tab) {
        guard let browser = tab.delegate as? Browser, browser.keepsBehind(tab) else {
            tab.objectWillChange.send()
            return
        }
        waiting.add(tab)
        guard !queued else { return }
        queued = true
        let wait = max(together, last + every - CACurrentMediaTime())
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            MainActor.assumeIsolated { tell() }
        }
    }

    private static func tell() {
        queued = false
        last = CACurrentMediaTime()
        let tabs = waiting.allObjects
        waiting.removeAllObjects()
        tabs.forEach { $0.objectWillChange.send() }
    }
}

/// `@Published` for what a page changes by itself: the same to read, set and
/// listen to, the window told through TabPace.
@MainActor
@propertyWrapper
struct Paced<Value> {
    private var value: Value
    private let heard: CurrentValueSubject<Value, Never>

    init(wrappedValue: Value) {
        value = wrappedValue
        heard = CurrentValueSubject(wrappedValue)
    }

    @available(*, unavailable, message: "a tab's own")
    var wrappedValue: Value {
        get { fatalError() }
        set { fatalError() }
    }

    var projectedValue: AnyPublisher<Value, Never> { heard.eraseToAnyPublisher() }

    static subscript(_enclosingInstance tab: Tab, wrapped _: ReferenceWritableKeyPath<Tab, Value>,
                     storage storage: ReferenceWritableKeyPath<Tab, Paced<Value>>) -> Value {
        get { tab[keyPath: storage].value }
        set {
            // In @Published's order: told, then heard, then set.
            TabPace.changing(tab)
            tab[keyPath: storage].heard.send(newValue)
            tab[keyPath: storage].value = newValue
        }
    }
}

extension Browser {
    /// A tab of this window's row, or of a space put away, whose page isn't
    /// on screen: what it says about itself can wait a beat to be drawn.
    func keepsBehind(_ tab: Tab) -> Bool {
        tab.id != activeID && !tab.floating && activeSplit?.contains(tab.id) != true
            && (tabs.contains { $0 === tab } || parkedTabs.contains { $0 === tab })
    }
}
