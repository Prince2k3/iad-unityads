import SwiftUI
import AdCore
import AdRuntime
import AdSwiftUI

@main struct UnityDemoApp: App {
    var body: some Scene { WindowGroup {
        if let client = DemoComposition.shared.client { DemoView().adHost(client: client) }
        else { Text(DemoComposition.shared.configurationMessage).padding().accessibilityIdentifier("configuration-required") }
    } }
}
struct DemoView: View {
    @Environment(\.sceneAds) private var ads
    @State private var earnedCount = 0
    @State private var status = "Unity Ads test mode"
    var body: some View {
        VStack(spacing: 20) {
            Text(status)
            Text("Rewards earned: \(earnedCount)")
            Button("Prepare interstitial") { Task { status = await ads?.prepare(DemoComposition.interstitial) == true ? "Interstitial ready" : "Interstitial unavailable" } }
            Button("Show interstitial") { Task { if let ads { status = String(describing: await ads.presentIfReady(DemoComposition.interstitial, opportunity: .init())) } } }
            Button("Prepare reward") { Task { status = await ads?.prepare(DemoComposition.rewarded) == true ? "Reward ready" : "Reward unavailable" } }
            Button("Show reward") { Task { if let ads { _ = await ads.presentRewardedIfReady(DemoComposition.rewarded, opportunity: .init(), onRewardDeliveryFinished: { status += " · Reward callbacks finished" }, onReward: { receipt in earnedCount += 1; status = "Earned \(receipt.reward.type)" }) } } }
            Spacer()
            AdBanner(DemoComposition.banner, spacePolicy: .reserve(height: 50))
        }.padding()
    }
}
