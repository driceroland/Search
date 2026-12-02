import Foundation

// SoundCloud's ads, which Shield's third-party list never reached (idea
// 1669). The audio ads between tracks come from SoundCloud's own API, on
// its own site: the player asks api-v2.soundcloud.com/audio-ads before a
// monetized track, and the answer holds the ad's sound and its companion
// picture. Blocked, the request fails and the player takes the path it
// takes when there is no ad: the ad break is rejected and the track plays
// at once. It asks again before the next monetized track, one blocked
// request each time. The banners are slots filled by Aditude's header
// bidding script (htlbid.com) and Google Ad Manager's, which Shield already
// blocks as doubleclick.net; what stayed was their box, SoundCloud's "Go
// ad-free" line over an empty slot, hidden here on SoundCloud alone. The
// Aditude script and AdsWizz's listener id scripts, loaded only for ads,
// are blocked from SoundCloud's pages only: podcast players elsewhere fetch
// their episodes through AdsWizz and must keep working.
@MainActor
enum SoundCloudAds {
    static var sites: [String] {
        let extra = Store.testing ? (Store.settings.stringArray(forKey: "test.soundcloudHosts") ?? []) : []
        return ["*soundcloud.com"] + extra.map { "*" + $0 }
    }

    /// The audio ads endpoint, and nothing else of the API.
    static let audioAds = "^https?://api-v2\\.soundcloud\\.com(:[0-9]+)?/audio-ads"

    /// The banner boxes SoundCloud draws around an ad slot.
    static let boxes = [".bannerAd"]

    static var rules: [[String: Any]] {
        [
            ["trigger": ["url-filter": audioAds], "action": ["type": "block"]],
            [
                "trigger": ["url-filter": Shield.networkFilter(for: "adswizz.com"), "if-domain": sites],
                "action": ["type": "block"],
            ],
            [
                "trigger": ["url-filter": Shield.networkFilter(for: "htlbid.com"), "if-domain": sites],
                "action": ["type": "block"],
            ],
            [
                "trigger": ["url-filter": ".*", "if-domain": sites],
                "action": ["type": "css-display-none", "selector": boxes.joined(separator: ", ")],
            ],
        ]
    }
}
