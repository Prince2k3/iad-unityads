import Foundation
import AdCore
import AdRuntime
import UnityAdsAdapter

@MainActor final class DemoComposition {
    static let shared = DemoComposition()
    static let banner = PlacementID("footer")
    static let interstitial = PlacementID("transition")
    static let rewarded = PlacementID("bonus")
    let client: AdClient?
    let configurationMessage = "Configuration required: add local Unity test game and placement IDs. No ad requests are made until configured."
    private init() {
        let file = Bundle.main.url(forResource: "LocalConfiguration", withExtension: "plist")
        let local = file.flatMap { NSDictionary(contentsOf: $0) as? [String: String] } ?? [:]
        func value(_ key: String) -> String? {
            let candidate = ProcessInfo.processInfo.environment["IAD_UNITY_TEST_" + key] ?? local[key]
            guard let candidate, !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }; return candidate
        }
        guard let game = value("GAME_ID"), let banner = value("BANNER_ID"), let interstitial = value("INTERSTITIAL_ID"), let rewarded = value("REWARDED_ID") else { client = nil; return }
        let provider = UnityAdsProvider(configuration: .init(gameID: game, adUnitIDs: [Self.banner: banner, Self.interstitial: interstitial, Self.rewarded: rewarded], rewardedValues: [Self.rewarded: .init(amount: 1, type: "demo-coin")], testMode: true, privacy: .init(targeting: .optOut(optedOut: true), nonBehavioral: true)))
        let route = AdRoute(providerIDs: [provider.id])
        client = try? AdClient(placements: [.init(id: Self.banner, format: .standardBanner, route: route), .init(id: Self.interstitial, format: .interstitial, route: route), .init(id: Self.rewarded, format: .rewarded, route: route)], providers: [provider])
        client?.setEligibility(.allowed(revision: 1), for: provider.id)
    }
}
