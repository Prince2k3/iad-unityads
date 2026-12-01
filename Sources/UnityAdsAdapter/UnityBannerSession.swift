import UIKit
import AdCore
import AdRuntime

@MainActor final class UnityBannerSession: ProviderBannerSession {
    let viewController = UIViewController()
    private let unitID: String
    private let facade: any UnityAdsFacade
    private let providerID: ProviderID
    private var banner: (any UnityBanner)?
    private var disposed = false
    private var cycle: UUID?
    private var observers: [UUID: @MainActor (ProviderBannerEvent) -> Void] = [:]
    init(unitID: String, facade: any UnityAdsFacade, providerID: ProviderID) { self.unitID = unitID; self.facade = facade; self.providerID = providerID }
    func observe(_ callback: @escaping @MainActor (ProviderBannerEvent) -> Void) -> AdSubscription {
        guard !disposed else { return AdSubscription {} }; let id = UUID(); observers[id] = callback
        return AdSubscription { [weak self] in self?.observers[id] = nil }
    }
    func load(width: CGFloat, requestID: RequestID) {
        guard !disposed, banner == nil, width.isFinite, width >= 320 else { return }
        let banner = facade.makeBanner(unitID: unitID); self.banner = banner
        banner.event = { [weak self] event in self?.receive(event) }
        banner.load(into: viewController.view)
    }
    func requiresReload(previousWidth: CGFloat, newWidth: CGFloat) -> Bool { false }
    func updateVisibility(_ isVisible: Bool) { viewController.view.isHidden = !isVisible }
    func dispose() { guard !disposed else { return }; disposed = true; banner?.dispose(); banner = nil; observers.removeAll(); cycle = nil }
    private func receive(_ event: UnityBannerEvent) {
        guard !disposed else { return }
        switch event {
        case .ready: guard cycle == nil else { return }; let cycle = UUID(); self.cycle = cycle; emit(.ready(size: CGSize(width: 320, height: 50), cycle: cycle))
        case .impression: if let cycle { emit(.impression(cycle: cycle)) }
        case .clicked: emit(.clicked)
        case .expired: banner?.dispose(); banner = nil; cycle = nil; emit(.contentInvalidated)
        case .failed(let error): banner?.dispose(); banner = nil; cycle = nil; emit(.failed(error.failure(providerID), contentStillValid: false))
        }
    }
    private func emit(_ event: ProviderBannerEvent) { for (id, callback) in observers where observers[id] != nil { callback(event) } }
}
