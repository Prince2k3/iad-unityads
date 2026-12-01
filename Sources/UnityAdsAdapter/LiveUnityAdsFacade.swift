import UIKit
import AdCore
import AdRuntime
@preconcurrency import UnityAds

// The SDK completion owns these opaque non-Sendable objects. Transfer exactly once to main;
// all reads and SDK calls after that transfer remain main-actor isolated.
private final class SDKTransfer<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
private func onMain(_ action: @escaping @MainActor @Sendable () -> Void) { DispatchQueue.main.async(execute: action) }

@MainActor final class LiveUnityAdsFacade: UnityAdsFacade {
    func applyPrivacy(_ value: UnityAdsPrivacySettings) {
        switch value.targeting {
        case .optIn(let consented): UnityAds.setUserConsent(consented)
        case .optOut(let optedOut): UnityAds.setUserOptOut(optedOut)
        case .notApplicable: break
        }
        UnityAds.setNonBehavioral(value.nonBehavioral)
    }
    func initialize(gameID: String, testMode: Bool) async throws {
        let configuration = UADSInitializationConfigurationBuilder(gameId: gameID).with(testMode: testMode).with(logLevel: .disabled).build()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            UnityAds.initialize(configuration) { error in
                if let error { continuation.resume(throwing: UnityFailure(kind: .initialization, code: Int(error.code))) }
                else { continuation.resume() }
            }
        }
    }
    func load(unitID: String, rewarded: Bool) async throws -> any UnityFullScreen {
        let configuration = UADSLoadConfigurationBuilder(placementId: unitID).build()
        return try await withCheckedThrowingContinuation { continuation in
            if rewarded {
                UADSRewardedAd.load(configuration) { ad, error in
                    let code = error.map { Int($0.code) } ?? -6
                    let transfer = SDKTransfer(ad)
                    onMain { if let ad = transfer.value { continuation.resume(returning: LiveUnityFullScreen(rewarded: ad)) } else { continuation.resume(throwing: UnityFailure(kind: .load, code: code)) } }
                }
            } else {
                UADSInterstitialAd.load(configuration) { ad, error in
                    let code = error.map { Int($0.code) } ?? -6
                    let transfer = SDKTransfer(ad)
                    onMain { if let ad = transfer.value { continuation.resume(returning: LiveUnityFullScreen(interstitial: ad)) } else { continuation.resume(throwing: UnityFailure(kind: .load, code: code)) } }
                }
            }
        }
    }
    func makeBanner(unitID: String) -> any UnityBanner { LiveUnityBanner(unitID: unitID) }
}

/// Independent callback lifetime. No reference to SDK ad, presentation handle, scene, or client.
/// SDK-retained/in-flight callbacks keep this delegate alive after UI termination.
final class UnityRewardDelegate: NSObject, UADSRewardedShowDelegate, @unchecked Sendable {
    let delivery: ProviderRewardDelivery
    let reward: AdReward
    let lifecycle: @MainActor @Sendable (UnityFullScreenEvent) -> Void
    init(delivery: ProviderRewardDelivery, reward: AdReward, lifecycle: @escaping @MainActor @Sendable (UnityFullScreenEvent) -> Void) {
        self.delivery = delivery; self.reward = reward; self.lifecycle = lifecycle
    }
    deinit { let delivery = delivery; onMain { delivery.finish() } }
    // Always enqueue on the same serial queue, including when SDK calls back on main.
    func earned() { let delivery = delivery; let reward = reward; onMain { delivery.earn(reward) } }
    func showDidReceiveReward(_ unityAd: UADSRewardedAd) { earned() }
    func showDidStart(_ unityAd: UADSRewardedAd) { let lifecycle = lifecycle; onMain { lifecycle(.started) } }
    func showDidClick(_ unityAd: UADSRewardedAd) { let lifecycle = lifecycle; onMain { lifecycle(.clicked) } }
    func showDidComplete(_ unityAd: UADSRewardedAd, with state: UADSShowFinishState) { completed() }
    func completed() { let lifecycle = lifecycle; onMain { lifecycle(.dismissed) } }
    func showDidFail(_ unityAd: UADSRewardedAd, error: any UnityAdsError) {
        let lifecycle = lifecycle; let code = Int(error.code); onMain { lifecycle(.failed(.init(kind: .presentation, code: code))) }
    }
}
private final class UnityInterstitialDelegate: NSObject, UADSInterstitialShowDelegate, @unchecked Sendable {
    let lifecycle: @MainActor @Sendable (UnityFullScreenEvent) -> Void
    init(_ lifecycle: @escaping @MainActor @Sendable (UnityFullScreenEvent) -> Void) { self.lifecycle = lifecycle }
    func showDidStart(_ unityAd: UADSInterstitialAd) { let lifecycle = lifecycle; onMain { lifecycle(.started) } }
    func showDidClick(_ unityAd: UADSInterstitialAd) { let lifecycle = lifecycle; onMain { lifecycle(.clicked) } }
    func showDidComplete(_ unityAd: UADSInterstitialAd, with state: UADSShowFinishState) { let lifecycle = lifecycle; onMain { lifecycle(.dismissed) } }
    func showDidFail(_ unityAd: UADSInterstitialAd, error: any UnityAdsError) { let lifecycle = lifecycle; let code = Int(error.code); onMain { lifecycle(.failed(.init(kind: .presentation, code: code))) } }
}
@MainActor final class LiveUnityFullScreen: UnityFullScreen {
    var event: (@MainActor (UnityFullScreenEvent) -> Void)?
    private var interstitial: UADSInterstitialAd?
    private var rewarded: UADSRewardedAd?
    private var delegate: NSObject?
    private var invoked = false
    private var terminal = false
    private var presentationLease: LiveUnityFullScreen?
    private var testShow: (@MainActor (UnityRewardDelegate) -> Void)?
    private(set) var isReady = true
    init(testShow: @escaping @MainActor (UnityRewardDelegate) -> Void) { self.testShow = testShow }
    init(interstitial: UADSInterstitialAd) { self.interstitial = interstitial; interstitial.onAdExpired = { [weak self] _ in onMain { self?.isReady = false } } }
    init(rewarded: UADSRewardedAd) { self.rewarded = rewarded; rewarded.onAdExpired = { [weak self] _ in onMain { self?.isReady = false } } }
    func show(from presenter: UIViewController, delivery: ProviderRewardDelivery?, reward: AdReward?) {
        guard isReady else { delivery?.finish(); return }; isReady = false; invoked = true; presentationLease = self
        let callback: @MainActor @Sendable (UnityFullScreenEvent) -> Void = { [weak self] event in
            guard let self else { return }
            switch event {
            case .dismissed, .failed:
                self.terminal = true
                self.delegate = nil; self.interstitial = nil; self.rewarded = nil; self.testShow = nil
            default: break
            }
            self.event?(event)
            if self.terminal { self.presentationLease = nil }
        }
        let configuration = UADSShowConfigurationBuilder().with(viewController: presenter).build()
        if let delivery, let reward, rewarded != nil || testShow != nil {
            let delegate = UnityRewardDelegate(delivery: delivery, reward: reward, lifecycle: callback); self.delegate = delegate
            if let rewarded { rewarded.show(configuration, delegate: delegate) } else { testShow?(delegate) }
        }
        else if let interstitial { let delegate = UnityInterstitialDelegate(callback); self.delegate = delegate; interstitial.show(configuration, delegate: delegate) }
        else { terminal = true; delivery?.finish(); presentationLease = nil }
    }
    func dispose() {
        isReady = false; event = nil
        // Once invoked, keep the SDK and delegate alive through its terminal callback.
        // A caller disposing UI ownership cannot truncate pending SDK callback delivery.
        if !invoked || terminal { interstitial = nil; rewarded = nil; delegate = nil; testShow = nil; presentationLease = nil }
    }
}
private final class UnityBannerDelegate: NSObject, UADSBannerAdDelegate, @unchecked Sendable {
    let callback: @MainActor @Sendable (UnityBannerEvent) -> Void
    init(_ callback: @escaping @MainActor @Sendable (UnityBannerEvent) -> Void) { self.callback = callback }
    func bannerImpression(_ banner: UADSBannerAd) { let callback = callback; onMain { callback(.impression) } }
    func bannerDidClick(_ banner: UADSBannerAd) { let callback = callback; onMain { callback(.clicked) } }
    func bannerDidFailShow(_ banner: UADSBannerAd, error: any UnityAdsError) { let callback = callback; let code = Int(error.code); onMain { callback(.failed(.init(kind: .presentation, code: code))) } }
}
@MainActor private final class LiveUnityBanner: UnityBanner {
    var event: (@MainActor (UnityBannerEvent) -> Void)?
    private let unitID: String
    private var ad: UADSBannerAd?
    private var delegate: UnityBannerDelegate?
    private var disposed = false
    init(unitID: String) { self.unitID = unitID }
    func load(into container: UIView) {
        let delegate = UnityBannerDelegate { [weak self] in self?.event?($0) }; self.delegate = delegate
        let configuration = UADSBannerLoadConfigurationBuilder(placementId: unitID, bannerSize: CGSize(width: 320, height: 50), delegate: delegate).build()
        UADSBannerAd.load(configuration) { [weak self, weak container] ad, error in
            let code = error.map { Int($0.code) } ?? -6; let transfer = SDKTransfer(ad)
            onMain {
                guard let self, !self.disposed, let container else { return }
                guard let ad = transfer.value else { self.event?(.failed(.init(kind: .load, code: code))); return }
                self.ad = ad
                ad.onAdExpired = { [weak self] _ in onMain { self?.event?(.expired) } }
                let view = ad.view; view.translatesAutoresizingMaskIntoConstraints = false; container.addSubview(view)
                NSLayoutConstraint.activate([view.centerXAnchor.constraint(equalTo: container.centerXAnchor), view.centerYAnchor.constraint(equalTo: container.centerYAnchor), view.widthAnchor.constraint(equalToConstant: 320), view.heightAnchor.constraint(equalToConstant: 50)])
                self.event?(.ready)
            }
        }
    }
    func dispose() { disposed = true; ad?.view.removeFromSuperview(); ad = nil; delegate = nil; event = nil }
}
