import UIKit
import AdCore
import AdRuntime

@MainActor final class UnityPresentation: ProviderInterstitial, ProviderRewarded {
    let expiresAt: TimeInterval
    let rewardDelivery: ProviderRewardDelivery?
    private var ad: (any UnityFullScreen)?
    private let clock: any AdClock
    private let providerID: ProviderID
    private let reward: AdReward?
    private var invoked = false
    private var terminal = false
    private var started = false
    private var interstitial: [UUID: @MainActor (ProviderInterstitialEvent) -> Void] = [:]
    private var rewarded: [UUID: @MainActor (ProviderRewardedEvent) -> Void] = [:]
    init(ad: any UnityFullScreen, providerID: ProviderID, expiresAt: TimeInterval, clock: any AdClock, reward: AdReward?) {
        self.ad = ad; self.providerID = providerID; self.expiresAt = expiresAt; self.clock = clock; self.reward = reward
        rewardDelivery = reward == nil ? nil : ProviderRewardDelivery()
        ad.event = { [weak self] in self?.receive($0) }
    }
    func canPresent(from presenter: UIViewController) -> Bool {
        !terminal && !invoked && clock.now < expiresAt && ad?.isReady == true && presenter.viewIfLoaded?.window != nil && presenter.presentedViewController == nil
    }
    func observe(_ callback: @escaping @MainActor (ProviderInterstitialEvent) -> Void) -> AdSubscription {
        guard !terminal else { return AdSubscription {} }; let id = UUID(); interstitial[id] = callback
        return AdSubscription { [weak self] in self?.interstitial[id] = nil }
    }
    func observe(_ callback: @escaping @MainActor (ProviderRewardedEvent) -> Void) -> AdSubscription {
        guard !terminal else { return AdSubscription {} }; let id = UUID(); rewarded[id] = callback
        return AdSubscription { [weak self] in self?.rewarded[id] = nil }
    }
    func present(from presenter: UIViewController) {
        guard !terminal, !invoked else { return }
        guard canPresent(from: presenter), let ad else { receiveFailure(); return }
        invoked = true
        ad.show(from: presenter, delivery: rewardDelivery, reward: reward)
    }
    func dispose() {
        guard !terminal else { return }; terminal = true
        if !invoked { rewardDelivery?.finish() }
        ad?.dispose(); ad = nil; interstitial.removeAll(); rewarded.removeAll()
    }
    private func receiveFailure() {
        let failure = UnityFailure(kind: .presentation, code: -5).failure(providerID)
        finish(.failedToPresent(failure), .failedToPresent(failure))
    }
    private func receive(_ event: UnityFullScreenEvent) {
        guard invoked, !terminal else { return }
        switch event {
        case .started: guard !started else { return }; started = true; emit(.presentationStarted, .presentationStarted)
        case .clicked: emit(.clicked, .clicked)
        case .dismissed: finish(.dismissed, .dismissed)
        case .failed(let error): let failure = error.failure(providerID); finish(.failedToPresent(failure), .failedToPresent(failure))
        }
    }
    private func finish(_ first: ProviderInterstitialEvent, _ second: ProviderRewardedEvent) {
        guard !terminal else { return }
        terminal = true
        if !invoked { rewardDelivery?.finish() }
        ad?.dispose(); ad = nil
        emit(first, second)
        interstitial.removeAll(); rewarded.removeAll()
    }
    private func emit(_ first: ProviderInterstitialEvent, _ second: ProviderRewardedEvent) {
        for (id, callback) in interstitial where interstitial[id] != nil { callback(first) }
        for (id, callback) in rewarded where rewarded[id] != nil { callback(second) }
    }
}
