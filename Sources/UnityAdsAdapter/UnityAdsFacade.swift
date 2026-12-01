import UIKit
import AdCore
import AdRuntime

enum UnityFullScreenEvent: Sendable { case started, clicked, dismissed, failed(UnityFailure) }
enum UnityBannerEvent: Sendable { case ready, impression, clicked, expired, failed(UnityFailure) }
@MainActor protocol UnityFullScreen: AnyObject, Sendable {
    var event: (@MainActor (UnityFullScreenEvent) -> Void)? { get set }
    var isReady: Bool { get }
    func show(from: UIViewController, delivery: ProviderRewardDelivery?, reward: AdReward?)
    func dispose()
}
@MainActor protocol UnityBanner: AnyObject {
    var event: (@MainActor (UnityBannerEvent) -> Void)? { get set }
    func load(into: UIView)
    func dispose()
}
@MainActor protocol UnityAdsFacade: AnyObject {
    func applyPrivacy(_ value: UnityAdsPrivacySettings)
    func initialize(gameID: String, testMode: Bool) async throws
    func load(unitID: String, rewarded: Bool) async throws -> any UnityFullScreen
    func makeBanner(unitID: String) -> any UnityBanner
}

/// The SDK is process global. Failed attempts are retryable; caller cancellation never cancels shared initialization.
@MainActor final class UnityInitializationCoordinator {
    static let shared = UnityInitializationCoordinator()
    struct Identity: Equatable { let gameID: String; let testMode: Bool }
    private var identity: Identity?
    private var task: Task<Void, Error>?
    private var ready = false
    private var initialPrivacy: UnityAdsPrivacySettings?
    private var latestPrivacy: UnityAdsPrivacySettings?
    private func claim(identity requested: Identity, initialPrivacy requestedPrivacy: UnityAdsPrivacySettings) throws {
        if let identity, identity != requested { throw UnityFailure(kind: .configuration, code: -2) }
        if let initialPrivacy, initialPrivacy != requestedPrivacy { throw UnityFailure(kind: .configuration, code: -7) }
        identity = requested
        initialPrivacy = requestedPrivacy
    }
    func update(_ privacy: UnityAdsPrivacySettings, identity: Identity,
                initialPrivacy: UnityAdsPrivacySettings, facade: any UnityAdsFacade) throws {
        // Ownership validation precedes both the shared snapshot mutation and every SDK setter.
        try claim(identity: identity, initialPrivacy: initialPrivacy)
        latestPrivacy = privacy
        facade.applyPrivacy(privacy)
    }
    func initialize(identity requested: Identity, privacy: UnityAdsPrivacySettings, facade: any UnityAdsFacade) async throws {
        try claim(identity: requested, initialPrivacy: privacy)
        if ready { if let latestPrivacy { facade.applyPrivacy(latestPrivacy) }; return }
        if let task { try await task.value; return }
        if latestPrivacy == nil { latestPrivacy = privacy }
        facade.applyPrivacy(latestPrivacy!)
        let attempt = Task { @MainActor [self] in
            try await facade.initialize(gameID: requested.gameID, testMode: requested.testMode)
            if let latestPrivacy { facade.applyPrivacy(latestPrivacy) }
        }
        task = attempt
        do {
            try await attempt.value
            // No load is released until the newest explicit privacy snapshot is applied.
            ready = true; task = nil
        } catch { task = nil; throw error }
    }
}
