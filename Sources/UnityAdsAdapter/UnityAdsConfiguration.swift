import AdCore
import Foundation

public struct UnityAdsPrivacySettings: Equatable, Sendable {
    public enum Targeting: Equatable, Sendable { case optIn(consented: Bool), optOut(optedOut: Bool), notApplicable }
    public let targeting: Targeting
    public let nonBehavioral: Bool
    public init(targeting: Targeting, nonBehavioral: Bool) { self.targeting = targeting; self.nonBehavioral = nonBehavioral }
}
public struct UnityAdsConfiguration: Sendable {
    public let gameID: String
    public let adUnitIDs: [PlacementID: String]
    public let rewardedValues: [PlacementID: AdReward]
    public let testMode: Bool
    public let privacy: UnityAdsPrivacySettings
    public init(gameID: String, adUnitIDs: [PlacementID: String], rewardedValues: [PlacementID: AdReward] = [:], testMode: Bool, privacy: UnityAdsPrivacySettings) {
        self.gameID = gameID; self.adUnitIDs = adUnitIDs; self.rewardedValues = rewardedValues; self.testMode = testMode; self.privacy = privacy
    }
}
struct UnityFailure: Error, Sendable {
    enum Kind: Sendable { case initialization, load, presentation, configuration, cancelled }
    let kind: Kind
    let code: Int
    func failure(_ provider: ProviderID) -> AdFailure {
        let message: String
        let failureKind: AdFailure.Kind
        switch kind {
        case .initialization: message = "Unity Ads initialization failed"; failureKind = .provider
        case .load: message = "Unity Ads load failed"; failureKind = .provider
        case .presentation: message = "Unity Ads presentation failed"; failureKind = .presentation
        case .configuration: message = "Invalid Unity Ads configuration"; failureKind = .invalidConfiguration
        case .cancelled: message = "Unity Ads request cancelled"; failureKind = .cancelled
        }
        return AdFailure(kind: failureKind, message: message, providerID: provider, code: String(code))
    }
}
