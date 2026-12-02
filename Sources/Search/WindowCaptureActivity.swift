import Foundation
import WebKit

/// Scheduling can be held by both a share and Spoof Mode on the same page.
@MainActor final class InactiveSchedulingActivity {
    private struct SchedulingRecord {
        let preferences: WKPreferences
        let originalPolicy: WKPreferences.InactiveSchedulingPolicy
        var count: Int
    }
    private static var scheduling: [ObjectIdentifier: SchedulingRecord] = [:]
    private var key: ObjectIdentifier?

    init(preferences: WKPreferences) {
        let key = ObjectIdentifier(preferences)
        self.key = key
        if var record = Self.scheduling[key] {
            record.count += 1
            Self.scheduling[key] = record
        } else {
            Self.scheduling[key] = SchedulingRecord(preferences: preferences,
                originalPolicy: preferences.inactiveSchedulingPolicy, count: 1)
            preferences.inactiveSchedulingPolicy = .none
        }
    }

    static func originalPolicy(for preferences: WKPreferences) -> WKPreferences.InactiveSchedulingPolicy {
        scheduling[ObjectIdentifier(preferences)]?.originalPolicy ?? preferences.inactiveSchedulingPolicy
    }

    func end() {
        guard let key, var record = Self.scheduling[key] else { return }
        self.key = nil
        record.count -= 1
        if record.count == 0 {
            record.preferences.inactiveSchedulingPolicy = record.originalPolicy
            Self.scheduling.removeValue(forKey: key)
        } else {
            Self.scheduling[key] = record
        }
    }
}

/// Keeps a user-started share running without changing idle tabs' scheduling.
@MainActor final class WindowCaptureActivity {
    private let scheduling: InactiveSchedulingActivity
    private var activity: NSObjectProtocol?

    init(preferences: WKPreferences) {
        scheduling = InactiveSchedulingActivity(preferences: preferences)
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                        reason: "Sharing a tab")
    }

    func end() {
        guard let activity else { return }
        ProcessInfo.processInfo.endActivity(activity)
        self.activity = nil
        scheduling.end()
    }
}
