# iAd Unity Ads

Private implementation candidate; publication is pending. The canonical core dependency pins the reviewed, cleaned core commit; that commit is not yet published. This package is not ready for external installation until that revision is available remotely.

A direct Unity Ads provider for iAd. Swift 6, iOS 18+, Unity Ads **4.22.0**, static `UnityAdsAdapter` product. No Google mediation dependency. Supports fixed **320 × 50** standard banners, interstitials, and rewarded ads. Adaptive banners and medium rectangles fail validation before SDK startup.

```swift
import AdCore
import AdRuntime
import UnityAdsAdapter

let slot = PlacementID("bonus")
let provider = UnityAdsProvider(configuration: .init(
    gameID: "YOUR_GAME_ID",
    adUnitIDs: [slot: "YOUR_REWARDED_PLACEMENT_ID"],
    rewardedValues: [slot: AdReward(amount: 1, type: "coin")],
    testMode: true,
    privacy: .init(targeting: .optIn(consented: false), nonBehavioral: true)
))
let client = try AdClient(placements: [
    AdPlacement(id: slot, format: .rewarded,
                route: AdRoute(providerIDs: [provider.id]))
], providers: [provider])
// After your application has resolved its advertising eligibility:
client.setEligibility(.allowed(revision: 1), for: provider.id)
```

Retain the client at application scope and use iAd's scene hosts for preparation and presentation. Reward values must be explicit, positive, and have a nonempty type. IDs must be nonempty. Configuration is a value type; `validate(placement:)` and client construction perform preflight validation before SDK startup. Unity supplies the earned signal; the configured value describes the app's reward.

## Privacy

Every configuration requires a privacy snapshot and an explicit test-mode choice. `.optIn(consented:)` applies Unity user consent, `.optOut(optedOut:)` applies Unity user opt-out, and `.notApplicable` makes no consent/opt-out setter call. Every snapshot also applies the explicit `nonBehavioral` flag. The adapter never assumes consent or presents a consent UI. Choose these settings using your application's actual privacy decision.

Call `try provider.updatePrivacy(...)` on the main actor when that decision changes. The first initialization or explicit update claims the process-global game ID, test-mode choice, and initial privacy configuration. Updates from an incompatible provider throw a fixed configuration error before changing SDK settings or the shared snapshot. An update before initialization preserves that new decision through startup. Accepted updates apply immediately and the newest snapshot is reapplied after initialization before any waiting load proceeds. Unity's initialization is global: compatible provider instances share initialization; different game IDs, test-mode choices, or initial privacy snapshots fail with a fixed configuration error. Explicit privacy updates govern all compatible instances and are never reverted by a subsequent load. Failed initialization is retryable. Cancelling a caller does not cancel other callers' shared initialization.

## Deferred rewarded delivery

Unity 4.22 does not promise reward-versus-dismissal callback ordering. This adapter supplies iAd's independent `ProviderRewardDelivery` channel. Only `showDidReceiveReward` earns the configured reward, at most once. Completion/dismissal never earns a reward.

```swift
_ = await sceneAds.presentRewardedIfReady(slot, opportunity: OpportunityID(),
    onRewardDeliveryFinished: {
        // All reward callbacks for this opportunity have ended.
    }, onReward: { receipt in
        // Persist idempotent fulfillment keyed by receipt.opportunityID.
    })
```

The async presentation result describes UI termination. The reward callback may run later. A delegate independent of the UI handle forwards earned callbacks to one serial main queue. Once Unity/in-flight callbacks release that delegate, its deinitializer queues channel completion after queued rewards. There is no reward timeout, inferred reward, or fabricated SDK finality callback. If the SDK retains a delegate indefinitely, delivery completion remains pending; apps should not interpret presentation dismissal as reward-delivery completion.

Fullscreen handles are single use, reject unattached or occupied presenters, track SDK expiry, and conservatively expire 1,800 seconds after request start. Cancelled late loads are disposed. Banners retain their creative while hidden or resized to another fitting width; invalid widths never issue a load. Reported impressions come only from the SDK. The runtime owns delayed retry after SDK expiry or a show failure invalidates a mounted banner. There is no success refresh timer.

## Examples and verification

`Examples/project.yml` generates **UnityAdsSwiftUI**, **UnityAdsUIKit**, and the minimal **UnityAdsVerification** hosted test scheme with XcodeGen. The example project overrides the canonical remote iAd package with sibling `../../iad`; the package manifest itself has no path dependency.

Examples are inert until test IDs are supplied. Set scheme environment variables `IAD_UNITY_TEST_GAME_ID`, `IAD_UNITY_TEST_BANNER_ID`, `IAD_UNITY_TEST_INTERSTITIAL_ID`, and `IAD_UNITY_TEST_REWARDED_ID`. Alternatively add an untracked `Examples/Shared/LocalConfiguration.plist` with string keys `GAME_ID`, `BANNER_ID`, `INTERSTITIAL_ID`, `REWARDED_ID` before generating the project. Use IDs from your own Unity test setup. Both apps always initialize Unity with `testMode: true` and explicitly request opt-out/nonbehavioral behavior. Their configuration-required screens make no SDK request.

```sh
xcodegen generate --spec Examples/project.yml
Scripts/test.sh SIMULATOR_UDID
```

Tests inject a typed facade and exercise actual live reward-delegate ownership without requesting network ads. SDK imports are isolated to `LiveUnityAdsFacade.swift`; views have no SDK dependency. Runtime verification does not prove network fill, real-device creative rendering, production privacy decisions, or store submission readiness. App owners must complete those checks with their own test credentials before shipping.
