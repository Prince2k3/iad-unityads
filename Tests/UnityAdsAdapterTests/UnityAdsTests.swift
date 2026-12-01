import Testing
import UIKit
import AdCore
import AdRuntime
import AdTesting
@testable import UnityAdsAdapter

@MainActor final class SpyFacade: UnityAdsFacade {
    var privacy: [UnityAdsPrivacySettings] = []
    var starts = 0
    var fail = false
    var suspended = false
    var continuation: CheckedContinuation<Void, Error>?
    var loads = 0
    var loadContinuation: CheckedContinuation<Void, Never>?
    var suspendLoad = false
    let ad = SpyAd()
    let banner = SpyBanner()
    func applyPrivacy(_ value: UnityAdsPrivacySettings) { privacy.append(value) }
    func initialize(gameID: String, testMode: Bool) async throws {
        starts += 1
        if suspended { try await withCheckedThrowingContinuation { continuation = $0 } }
        if fail { throw UnityFailure(kind: .initialization, code: 99) }
    }
    func load(unitID: String, rewarded: Bool) async throws -> any UnityFullScreen { loads += 1; if suspendLoad { await withCheckedContinuation { loadContinuation = $0 } }; return ad }
    func makeBanner(unitID: String) -> any UnityBanner { banner }
}
@MainActor final class SpyAd: UnityFullScreen {
    var event: (@MainActor (UnityFullScreenEvent) -> Void)?
    var isReady = true
    var shows = 0
    var disposed = false
    var delegate: UnityRewardDelegate?
    func show(from: UIViewController, delivery: ProviderRewardDelivery?, reward: AdReward?) {
        shows += 1; isReady = false
        if let delivery, let reward { delegate = UnityRewardDelegate(delivery: delivery, reward: reward, lifecycle: { [weak self] in self?.event?($0) }) }
    }
    func dispose() { disposed = true; isReady = false; event = nil; delegate = nil }
}
@MainActor final class SpyBanner: UnityBanner {
    var event: (@MainActor (UnityBannerEvent) -> Void)?
    var loads = 0
    func load(into: UIView) { loads += 1; event?(.ready) }
    func dispose() { event = nil }
}
@MainActor struct UnityAdsTests {
    let placementID = PlacementID("slot")
    var privacy: UnityAdsPrivacySettings { .init(targeting: .optIn(consented: false), nonBehavioral: true) }
    func placement(_ format: AdFormat) -> AdPlacement { .init(id: placementID, format: format, route: .init(providerIDs: [ProviderID("unityads")])) }
    func provider(_ facade: SpyFacade, coordinator: UnityInitializationCoordinator = .init(), gameID: String = "test", reward: AdReward = .init(amount: 1, type: "coin")) -> UnityAdsProvider {
        .init(configuration: .init(gameID: gameID, adUnitIDs: [placementID: "unit"], rewardedValues: [placementID: reward], testMode: true, privacy: privacy), facade: facade, coordinator: coordinator)
    }
    func drain() async { await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } } }
    func presenter() -> (UIWindow, UIViewController) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800)); let controller = UIViewController()
        window.rootViewController = controller; window.makeKeyAndVisible(); controller.loadViewIfNeeded(); return (window, controller)
    }
    @Test func validationIsInert() throws {
        let spy = SpyFacade(); let provider = provider(spy)
        for format in [AdFormat.adaptiveBanner, .mediumRectangle] { #expect(throws: AdFailure.self) { try provider.validate(placement: placement(format)) } }
        #expect(throws: AdFailure.self) { try self.provider(spy, gameID: "  ").validate(placement: placement(.interstitial)) }
        #expect(throws: AdFailure.self) { try self.provider(spy, reward: .init(amount: 0, type: "coin")).validate(placement: placement(.rewarded)) }
        #expect(spy.starts == 0); #expect(spy.loads == 0)
    }
    @Test func privacyConcurrencyConflictAndRetry() async throws {
        let spy = SpyFacade(); spy.suspended = true; let coordinator = UnityInitializationCoordinator(); let provider = provider(spy, coordinator: coordinator)
        let first = Task { try await provider.initialize() }; let second = Task { try await provider.initialize() }
        while spy.continuation == nil { await Task.yield() }
        let updated = UnityAdsPrivacySettings(targeting: .optOut(optedOut: true), nonBehavioral: false)
        try provider.updatePrivacy(updated); spy.continuation?.resume(); spy.continuation = nil
        try await first.value; try await second.value
        #expect(spy.starts == 1); #expect(spy.privacy.first == privacy); #expect(spy.privacy.last == updated)
        do { try await self.provider(spy, coordinator: coordinator, gameID: "other").initialize(); Issue.record("Expected identity conflict") } catch { #expect((error as? AdFailure)?.kind == .invalidConfiguration) }
        let retrySpy = SpyFacade(); retrySpy.fail = true; let retry = self.provider(retrySpy)
        do { try await retry.initialize(); Issue.record("Expected failure") } catch {}
        retrySpy.fail = false; try await retry.initialize(); #expect(retrySpy.starts == 2)
    }
    @Test func bannerFitsWithoutReloadOrFabricatedImpression() throws {
        let spy = SpyFacade(); let banner = try provider(spy).makeBanner(placement: placement(.standardBanner)); var events: [ProviderBannerEvent] = []
        let token = banner.observe { events.append($0) }
        for width in [CGFloat.nan, .infinity, 319] { banner.load(width: width, requestID: .init()) }; #expect(spy.banner.loads == 0)
        banner.load(width: 320, requestID: .init()); banner.updateVisibility(false); banner.updateVisibility(true); banner.load(width: 700, requestID: .init())
        #expect(spy.banner.loads == 1); #expect(events.count == 1); #expect(!banner.requiresReload(previousWidth: 320, newWidth: 700))
        if case .ready(let size, _) = events.first { #expect(size == CGSize(width: 320, height: 50)) } else { Issue.record("Missing ready") }
        token.cancel()
    }
    @Test func rewardedLateDeliverySurvivesDismissalAndDisposal() async throws {
        let spy = SpyFacade(); let handle = try await provider(spy).loadRewarded(placement: placement(.rewarded), requestID: .init())
        let (window, controller) = presenter(); defer { window.isHidden = true }
        var retained: UnityRewardDelegate?
        let scenario = ProviderRewardedScenario(handle: handle, earn: {
            retained?.earned(); await drain()
        }, dismiss: {
            retained = spy.ad.delegate; retained?.completed(); await drain()
        }, finishDelivery: { retained = nil; await drain() })
        let result = await scenario.run(from: controller, steps: [.dismiss, .earn, .earn, .finishDelivery])
        #expect(result.earnedRewards == [.init(amount: 1, type: "coin")]); #expect(result.dismissalCount == 1)
        #expect(result.deliveryEvents.last == .finished); #expect(spy.ad.disposed)
    }
    @Test func delegateOffMainFIFOAndFinality() async {
        let delivery = ProviderRewardDelivery(); var events: [ProviderRewardDelivery.Event] = []
        let token = delivery.observe { events.append($0) }
        var delegate: UnityRewardDelegate? = UnityRewardDelegate(delivery: delivery, reward: .init(amount: 2, type: "coin"), lifecycle: { _ in })
        await Task.detached { [delegate] in delegate?.earned(); delegate?.earned() }.value
        delegate = nil
        await drain(); #expect(events == [.earned(.init(amount: 2, type: "coin")), .finished]); #expect(delivery.isFinished)
        token.cancel()
    }
    @Test func dismissalDoesNotRewardAndHandleSingleUse() async throws {
        let spy = SpyFacade(); let handle = try await provider(spy).loadRewarded(placement: placement(.rewarded), requestID: .init())
        let (window, controller) = presenter(); defer { window.isHidden = true }
        #expect(handle.canPresent(from: controller)); handle.present(from: controller); #expect(!handle.canPresent(from: controller)); handle.present(from: controller)
        let callback = spy.ad.delegate; callback?.completed(); await drain()
        #expect(handle.rewardDelivery?.hasEarnedReward == false); #expect(spy.ad.shows == 1)
    }
    @Test func cancelledLateLoadDisposesInventory() async throws {
        let spy = SpyFacade(); spy.suspendLoad = true; let provider = provider(spy)
        let task = Task { try await provider.loadInterstitial(placement: placement(.interstitial), requestID: .init()) }
        while spy.loadContinuation == nil { await Task.yield() }
        task.cancel(); spy.loadContinuation?.resume(); spy.loadContinuation = nil
        do { _ = try await task.value; Issue.record("Expected cancellation") } catch { #expect((error as? AdFailure)?.kind == .cancelled) }
        #expect(spy.ad.disposed)
    }
    @Test func cancelledInitializationDoesNotCancelSharedStartup() async throws {
        let spy = SpyFacade(); spy.suspended = true; let provider = provider(spy)
        let first = Task { try await provider.initialize() }; let second = Task { try await provider.initialize() }
        while spy.continuation == nil { await Task.yield() }
        first.cancel(); spy.continuation?.resume(); spy.continuation = nil
        do { try await first.value; Issue.record("Expected cancellation") } catch { #expect((error as? AdFailure)?.kind == .cancelled) }
        try await second.value; #expect(spy.starts == 1)
    }
    @Test func expiryAndInvalidPresenterPreventShow() async throws {
        let clock = ManualAdClock(); let spy = SpyFacade()
        let handle = UnityPresentation(ad: spy.ad, providerID: ProviderID("unityads"), expiresAt: 1800, clock: clock, reward: .init(amount: 1, type: "coin"))
        var events: [ProviderRewardedEvent] = []
        let token = handle.observe { (event: ProviderRewardedEvent) in events.append(event) }
        spy.ad.event?(.dismissed); #expect(events.isEmpty)
        let (window, controller) = presenter(); defer { window.isHidden = true }
        #expect(handle.canPresent(from: controller)); spy.ad.isReady = false; #expect(!handle.canPresent(from: controller))
        spy.ad.isReady = true; clock.advance(by: .seconds(1800)); #expect(!handle.canPresent(from: controller))
        handle.present(from: UIViewController()); #expect(spy.ad.shows == 0); #expect(handle.rewardDelivery?.isFinished == true)
        #expect(events.count == 1); token.cancel()
    }
    @Test func privacyUpdateIsNotRevertedByLaterLoadOrProvider() async throws {
        let spy = SpyFacade(); let coordinator = UnityInitializationCoordinator(); let provider = provider(spy, coordinator: coordinator)
        try await provider.initialize()
        let updated = UnityAdsPrivacySettings(targeting: .optIn(consented: true), nonBehavioral: false)
        try provider.updatePrivacy(updated)
        _ = try await provider.loadInterstitial(placement: placement(.interstitial), requestID: .init())
        try await self.provider(spy, coordinator: coordinator).initialize()
        #expect(spy.privacy.last == updated); #expect(spy.starts == 1)
        let conflicting = UnityAdsProvider(configuration: .init(gameID: "test", adUnitIDs: [placementID: "unit"], testMode: true, privacy: updated), facade: spy, coordinator: coordinator)
        do { try await conflicting.initialize(); Issue.record("Expected explicit initial-privacy conflict") } catch { #expect((error as? AdFailure)?.kind == .invalidConfiguration) }
    }

    @Test func liveBridgeOwnershipSurvivesTerminalOffMainRewardThenEOF() async {
        var sdkRetained: UnityRewardDelegate?
        weak var lifetime: UnityRewardDelegate?
        let ad = LiveUnityFullScreen(testShow: { sdkRetained = $0; lifetime = $0 })
        let handle = UnityPresentation(ad: ad, providerID: ProviderID("unityads"), expiresAt: 1800, clock: ManualAdClock(), reward: .init(amount: 3, type: "coin"))
        var deliveries: [ProviderRewardDelivery.Event] = []
        let token = handle.rewardDelivery?.observe { deliveries.append($0) }
        let (window, controller) = presenter(); defer { window.isHidden = true }
        handle.present(from: controller)
        await Task.detached { [sdkRetained] in sdkRetained?.completed() }.value
        await drain(); #expect(!ad.isReady); #expect(lifetime != nil); #expect(deliveries.isEmpty)
        // UI/runtime has disposed its handle; SDK/in-flight callback retains the actual delegate.
        handle.dispose()
        await Task.detached { [sdkRetained] in sdkRetained?.earned(); sdkRetained?.earned() }.value
        sdkRetained = nil; await drain()
        #expect(lifetime == nil)
        #expect(deliveries == [.earned(.init(amount: 3, type: "coin")), .finished])
        token?.cancel()
    }

    @Test func liveBridgeDisposalBeforeTerminalKeepsCallbackSourceAlive() async {
        weak var lifetime: UnityRewardDelegate?
        var bridge: LiveUnityFullScreen? = LiveUnityFullScreen(testShow: { lifetime = $0 })
        let delivery = ProviderRewardDelivery()
        let (window, controller) = presenter(); defer { window.isHidden = true }
        bridge?.show(from: controller, delivery: delivery, reward: .init(amount: 1, type: "coin"))
        bridge?.dispose(); bridge = nil
        #expect(lifetime != nil); #expect(!delivery.isFinished)
        lifetime?.earned(); lifetime?.completed(); await drain(); await drain()
        #expect(lifetime == nil); #expect(delivery.hasEarnedReward); #expect(delivery.isFinished)
    }

    @Test func failedPresentationIsTerminalBeforeReentrantObserver() async throws {
        let spy = SpyFacade(); let handle = try await provider(spy).loadInterstitial(placement: placement(.interstitial), requestID: .init())
        let (window, controller) = presenter(); defer { window.isHidden = true }
        var failures = 0
        let token = handle.observe { event in
            if case .failedToPresent = event { failures += 1; handle.present(from: controller) }
        }
        handle.present(from: UIViewController())
        #expect(failures == 1); #expect(spy.ad.shows == 0); #expect(!handle.canPresent(from: controller))
        token.cancel()
    }

    @Test(arguments: [true, false]) func runtimeReacquiresMountedBannerAfterSDKInvalidation(expired: Bool) async throws {
        let clock = ManualAdClock(); let spy = SpyFacade(); let provider = provider(spy)
        let client = try AdClient(placements: [placement(.standardBanner)], providers: [provider], clock: clock)
        client.setEligibility(.allowed(revision: 1), for: provider.id)
        let scene = client.makeScene(); scene.setActive(true)
        let session = try scene.makeBanner(placementID)
        let (window, controller) = presenter()
        defer { scene.dispose(); window.isHidden = true }
        session.update(width: 320, visible: true)
        for _ in 0..<100 { await Task.yield() }
        let child = try #require(session.providerController)
        controller.addChild(child); controller.view.addSubview(child.view); child.didMove(toParent: controller)
        #expect(session.displaySize.height == 50); #expect(spy.banner.loads == 1)
        // Successful inventory is stable across time and fitting resize/hide/show.
        session.update(width: 700, visible: false); session.update(width: 700, visible: true)
        clock.advance(by: .seconds(1000)); for _ in 0..<60 { await Task.yield() }
        #expect(spy.banner.loads == 1)
        spy.banner.event?(expired ? .expired : .failed(.init(kind: .presentation, code: 44)))
        #expect(session.displaySize == .zero)
        for _ in 0..<60 { await Task.yield() }
        clock.advance(by: .seconds(29)); for _ in 0..<60 { await Task.yield() }
        #expect(spy.banner.loads == 1)
        clock.advance(by: .seconds(1)); for _ in 0..<100 { await Task.yield() }
        #expect(spy.banner.loads == 2); #expect(session.displaySize == CGSize(width: 320, height: 50))
    }

    @Test(arguments: ["game", "test-mode", "initial-privacy"])
    func incompatiblePrivacyUpdateCannotMutateGlobalSDK(conflict: String) async throws {
        let spy = SpyFacade(); let coordinator = UnityInitializationCoordinator(); let owner = provider(spy, coordinator: coordinator)
        try await owner.initialize()
        let changed = UnityAdsPrivacySettings(targeting: .optOut(optedOut: true), nonBehavioral: false)
        let rejected = UnityAdsProvider(configuration: .init(gameID: conflict == "game" ? "other" : "test", adUnitIDs: [placementID: "unit"], testMode: conflict != "test-mode", privacy: conflict == "initial-privacy" ? changed : privacy), facade: spy, coordinator: coordinator)
        let before = spy.privacy
        #expect(throws: AdFailure.self) { try rejected.updatePrivacy(changed) }
        #expect(spy.privacy == before)
        try await owner.initialize()
        #expect(spy.privacy.last == privacy)
    }
    @Test func explicitPrivacyUpdateBeforeInitializationClaimsOwnership() async throws {
        let spy = SpyFacade(); let coordinator = UnityInitializationCoordinator(); let owner = provider(spy, coordinator: coordinator)
        let changed = UnityAdsPrivacySettings(targeting: .optOut(optedOut: true), nonBehavioral: false)
        try owner.updatePrivacy(changed)
        #expect(spy.starts == 0); #expect(spy.privacy == [changed])
        let incompatible = provider(spy, coordinator: coordinator, gameID: "other")
        #expect(throws: AdFailure.self) { try incompatible.updatePrivacy(privacy) }
        #expect(spy.privacy == [changed])
        try await owner.initialize()
        #expect(spy.privacy == [changed, changed, changed])
        #expect(spy.starts == 1)
        let empty = provider(spy, coordinator: .init(), gameID: " ")
        let before = spy.privacy
        #expect(throws: AdFailure.self) { try empty.updatePrivacy(privacy) }
        #expect(spy.privacy == before)
    }

}
