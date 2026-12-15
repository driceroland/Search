import WebKit

/// Apple Pay on checkout pages (#2498, idea 2096), as in Safari.
///
/// WebKit has Apple Pay, but leaves it off in an app's web views: its
/// feature flag, ApplePayEnabled, is on in Safari only, so a page found no
/// `ApplePaySession` and a shop (Shopify's checkout, Stripe's) never showed
/// its Apple Pay button. Turned on, the page gets what Safari's gets: it can
/// ask whether Apple Pay can be used, and a payment goes through macOS's own
/// sheet, which names the shop and the amount and waits for Touch ID or the
/// iPhone or Watch. The card never reaches Search or the page; the shop gets
/// the token Apple Pay makes for that one payment.
///
/// Not in the public framework, so each step is asked first, and a WebKit
/// without the flag is left as it was. Looked up once, as FrameRate's is.
enum ApplePay {
    static let flag: NSObject? = {
        let list = NSSelectorFromString("_features")
        let type: AnyObject = WKPreferences.self
        guard type.responds(to: list),
              let all = type.perform(list)?.takeUnretainedValue() as? [NSObject]
        else { return nil }
        return all.first { $0.value(forKey: "key") as? String == "ApplePayEnabled" }
    }()

    /// Before a tab's page is made (Tab.build).
    @MainActor static func apply(to preferences: WKPreferences) {
        let set = NSSelectorFromString("_setEnabled:forFeature:")
        guard let flag, preferences.responds(to: set) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool, AnyObject) -> Void
        unsafeBitCast(preferences.method(for: set), to: Setter.self)(preferences, set, true, flag)
    }
}
