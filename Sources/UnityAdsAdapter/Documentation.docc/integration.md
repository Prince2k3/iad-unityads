# Integrating Unity Ads

Install the independent `iad-unityads` repository and select `UnityAdsAdapter` alongside the SDK-free iAd UI products. This private candidate pins a cleaned core commit that must be published before remote-only installation works. See the package README for current compatibility and local Xcode override instructions.

## Configure placements and eligibility

The first adapter supports `.standardBanner` (320 by 50 points), `.interstitial`, and `.rewarded`. Unsupported adaptive and rectangle placements fail inert preflight. Supply nonempty game and unit IDs; rewarded placements require an explicit positive `AdReward`. Choose test mode explicitly. Configuration is inert; the client validates its routed placements before provider startup.

Every provider configuration requires an explicit privacy snapshot. Select the targeting signal using the application's actual decision, then independently set that provider's eligibility. The adapter does not show a consent form, infer a choice from ATT, or reuse another network's consent. Block eligibility before updating settings; call `try provider.updatePrivacy(...)`, then allow a new revision when appropriate. A conflicting process-wide SDK configuration throws before any privacy setter runs.

## Use shared UI hosts

Retain one `AdClient` for the application and one context per actual window. SwiftUI uses `.adHost(client:)`, the scene environment, and `AdBanner`; UIKit uses `AdContainerViewController` and its scene-local presenter. Reserve 50 points for standard banners. Rotation or navigation between fitting slots retains the creative; actual SDK expiry/failure uses the core delayed retry path.

## Keep rewards independent of dismissal

Prepare rewarded inventory ahead of the user's explicit action. Grant only in `onReward`; the asynchronous presentation outcome describes UI completion and does not prove that all reward callbacks ended. `onRewardDeliveryFinished` marks receipt finality. Keep fulfillment and its recipient reservation outside the screen, and persist an idempotent grant keyed by opportunity ID.

Unity's authoritative earned callback may arrive after dismissal. The adapter retains a separate receipt channel through the SDK callback delegate lifetime, then finishes it after queued receipts. No timer or completed-video state synthesizes a reward. UI exclusion can end while receipt delivery remains pending. See the README for the SDK lifetime boundary and real-creative validation requirements.

## Run test-mode examples

The examples remain inert until caller-owned test IDs are supplied. Add the untracked configuration file or scheme environment values documented in README. Both examples force test mode and show earned-reward counters. Tests use injected facades and actual callback bridge seams without network requests.
