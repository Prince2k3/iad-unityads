import UIKit
import AdCore
import AdRuntime

@MainActor public final class UnityAdsProvider: BannerProviding, InterstitialProviding, RewardedProviding, PlacementValidating {
    public let id: ProviderID
    public let capabilities = ProviderCapabilities(formats: [.standardBanner, .interstitial, .rewarded], bannerRefreshOwnership: .runtime)
    private let configuration: UnityAdsConfiguration
    private let facade: any UnityAdsFacade
    private let coordinator: UnityInitializationCoordinator
    private let clock: any AdClock
    public convenience init(configuration: UnityAdsConfiguration, id: ProviderID = ProviderID("unityads"), clock: any AdClock = SystemAdClock()) {
        self.init(configuration: configuration, id: id, clock: clock, facade: LiveUnityAdsFacade(), coordinator: .shared)
    }
    init(configuration: UnityAdsConfiguration, id: ProviderID = ProviderID("unityads"), clock: any AdClock = SystemAdClock(), facade: any UnityAdsFacade, coordinator: UnityInitializationCoordinator) {
        self.configuration = configuration; self.id = id; self.clock = clock; self.facade = facade; self.coordinator = coordinator
    }
    /// Applies a new explicit decision only when this configuration owns the process-global SDK.
    /// The first update claims that ownership even before initialization.
    public func updatePrivacy(_ value: UnityAdsPrivacySettings) throws {
        guard !configuration.gameID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw invalid() }
        do {
            try coordinator.update(value, identity: .init(gameID: configuration.gameID, testMode: configuration.testMode),
                                   initialPrivacy: configuration.privacy, facade: facade)
        } catch { throw normalize(error) }
    }
    public func initialize() async throws {
        guard !configuration.gameID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw invalid() }
        do { try Task.checkCancellation(); try await coordinator.initialize(identity: .init(gameID: configuration.gameID, testMode: configuration.testMode), privacy: configuration.privacy, facade: facade); try Task.checkCancellation() }
        catch { throw normalize(error) }
    }
    public func validate(placement: AdPlacement) throws {
        guard capabilities.formats.contains(placement.format), !configuration.gameID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let unit = configuration.adUnitIDs[placement.id], !unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw invalid() }
        if placement.format == .rewarded {
            guard let reward = configuration.rewardedValues[placement.id], reward.amount > 0, !reward.amount.isNaN,
                  !reward.type.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw invalid() }
        }
    }
    public func makeBanner(placement: AdPlacement) throws -> any ProviderBannerSession {
        try validate(placement: placement); guard placement.format == .standardBanner else { throw invalid() }
        return UnityBannerSession(unitID: configuration.adUnitIDs[placement.id]!, facade: facade, providerID: id)
    }
    private func load(_ placement: AdPlacement, rewarded: Bool) async throws -> UnityPresentation {
        try validate(placement: placement)
        guard placement.format == (rewarded ? .rewarded : .interstitial) else { throw invalid() }
        let started = clock.now
        do {
            try await initialize()
            let ad = try await facade.load(unitID: configuration.adUnitIDs[placement.id]!, rewarded: rewarded)
            if Task.isCancelled { ad.dispose(); throw CancellationError() }
            return UnityPresentation(ad: ad, providerID: id, expiresAt: started + 1800, clock: clock, reward: rewarded ? configuration.rewardedValues[placement.id] : nil)
        } catch { throw normalize(error) }
    }
    public func loadInterstitial(placement: AdPlacement, requestID: RequestID) async throws -> any ProviderInterstitial { try await load(placement, rewarded: false) }
    public func loadRewarded(placement: AdPlacement, requestID: RequestID) async throws -> any ProviderRewarded { try await load(placement, rewarded: true) }
    private func invalid() -> AdFailure { UnityFailure(kind: .configuration, code: -1).failure(id) }
    private func normalize(_ error: Error) -> AdFailure {
        if let error = error as? AdFailure { return error }
        if error is CancellationError { return UnityFailure(kind: .cancelled, code: -3).failure(id) }
        return (error as? UnityFailure ?? UnityFailure(kind: .load, code: -4)).failure(id)
    }
}
