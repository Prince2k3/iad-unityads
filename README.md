# iAd Unity Ads

Unity Ads integration for [iAd](https://github.com/Prince2k3/iad), with SwiftUI and UIKit support. Supports 320 × 50 banners, interstitials, and rewarded ads.

## Requirements

- iOS / iPadOS 18 or later.
- Swift 6.
- Swift Package Manager.

## Installation

In Xcode, choose **File → Add Package Dependencies** and enter:

```text
https://github.com/Prince2k3/iad-unityads.git
```

Select version **0.6.0** and add the `UnityAdsAdapter` product.

For a Swift package:

```swift
.package(url: "https://github.com/Prince2k3/iad-unityads.git", exact: "0.6.0")
```

Reference the product with `.product(name: "UnityAdsAdapter", package: "iad-unityads")`. Add [iAd](https://github.com/Prince2k3/iad#installation) and select its `iAd` product for SwiftUI and UIKit APIs.

The package uses Unity Ads 4.22.0.

## Configuration

Create a Unity Ads project and ad units, then map your placement IDs to those units:

```swift
import iAd
import UnityAdsAdapter

enum Placements {
    static let footer = PlacementID("home-footer")
    static let completed = PlacementID("item-completed")
    static let bonus = PlacementID("bonus")
}

@MainActor
func makeUnityClient(privacy: UnityAdsPrivacySettings) throws -> (client: AdClient, provider: UnityAdsProvider) {
    let provider = UnityAdsProvider(configuration: UnityAdsConfiguration(
        gameID: "YOUR_GAME_ID",
        adUnitIDs: [
            Placements.footer: "YOUR_BANNER_AD_UNIT_ID",
            Placements.completed: "YOUR_INTERSTITIAL_AD_UNIT_ID",
            Placements.bonus: "YOUR_REWARDED_AD_UNIT_ID"
        ],
        rewardedValues: [Placements.bonus: AdReward(amount: 1, type: "coin")],
        testMode: true,
        privacy: privacy
    ))
    let route = AdRoute(providerIDs: [provider.id])
    let client = try AdClient(placements: [
        AdPlacement(id: Placements.footer, format: .standardBanner, route: route),
        AdPlacement(id: Placements.completed, format: .interstitial, route: route),
        AdPlacement(id: Placements.bonus, format: .rewarded, route: route)
    ], providers: [provider])
    return (client, provider)
}
```

Pass your application's privacy decision into the configuration. Keep test mode enabled during development and disable it for production delivery. After your privacy flow permits ad requests, call `client.setEligibility(.allowed(revision: 1), for: provider.id)`.

Retain the client at application scope. Use iAd's `.adHost(client:)` and `AdBanner` in SwiftUI, or `AdContainerViewController` in UIKit. See the [iAd usage examples](https://github.com/Prince2k3/iad#swiftui) for scene setup and presentation.

Adaptive banners and medium rectangles are not supported by this adapter.

### Privacy

`UnityAdsPrivacySettings` requires a targeting choice and a `nonBehavioral` flag:

- `.optIn(consented:)` supplies a user consent decision.
- `.optOut(optedOut:)` supplies a user opt-out decision.
- `.notApplicable` omits consent and opt-out signals.

The adapter does not present consent UI. When a decision changes, block provider eligibility, call `try provider.updatePrivacy(...)`, then allow requests with a new eligibility revision if appropriate. Unity initialization and privacy settings are shared across compatible provider instances in the process.

### Rewarded ads

Fulfill rewards through the reward callback, which can arrive after the presentation has dismissed:

```swift
_ = await sceneAds.presentRewardedIfReady(
    Placements.bonus,
    opportunity: OpportunityID(),
    onRewardDeliveryFinished: {
        // All reward callbacks for this opportunity have ended.
    },
    onReward: { receipt in
        // Grant the reward once, using receipt.opportunityID for deduplication.
    }
)
```

Dismissal alone does not earn a reward. Use `onRewardDeliveryFinished` when you need to know that no further reward callbacks will arrive.

## Documentation and examples

Build documentation in Xcode for `UnityAdsAdapter` to browse API guides and tutorials.

To run the SwiftUI and UIKit examples, install XcodeGen and check out iAd beside this repository:

```sh
xcodegen generate --spec Examples/project.yml
open Examples/UnityAdsExamples.xcodeproj
```

Set these scheme environment variables with your Unity test IDs:

- `IAD_UNITY_TEST_GAME_ID`
- `IAD_UNITY_TEST_BANNER_ID`
- `IAD_UNITY_TEST_INTERSTITIAL_ID`
- `IAD_UNITY_TEST_REWARDED_ID`

The examples use test mode and make no ad requests until IDs are configured. Run the verification suite with a simulator UDID:

```sh
Scripts/test.sh "$SIMULATOR_UDID"
```
