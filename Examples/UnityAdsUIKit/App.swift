import UIKit
import AdCore
import AdRuntime
import AdUIKit

@main final class UnityUIKitApp: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default", sessionRole: session.role); configuration.delegateClass = UnitySceneDelegate.self; return configuration
    }
}
final class UnitySceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    var ads: SceneAds?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene); self.window = window
        if let client = DemoComposition.shared.client {
            let ads = client.makeScene(); self.ads = ads
            let content = DemoController(ads: ads)
            window.rootViewController = AdContainerViewController(content: content, banner: DemoComposition.banner, ads: ads, spacePolicy: .reserve(height: 50))
        } else {
            let controller = UIViewController(); controller.view.backgroundColor = .systemBackground
            let label = UILabel(); label.text = DemoComposition.shared.configurationMessage; label.numberOfLines = 0; label.accessibilityIdentifier = "configuration-required"; label.translatesAutoresizingMaskIntoConstraints = false
            controller.view.addSubview(label); NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.leadingAnchor, constant: 24), label.trailingAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.trailingAnchor, constant: -24), label.centerYAnchor.constraint(equalTo: controller.view.centerYAnchor)])
            window.rootViewController = controller
        }
        window.makeKeyAndVisible()
    }
    func sceneDidBecomeActive(_ scene: UIScene) { ads?.setActive(true) }
    func sceneWillResignActive(_ scene: UIScene) { ads?.setActive(false) }
    func sceneDidDisconnect(_ scene: UIScene) { ads?.dispose(); ads = nil; window = nil }
}
final class DemoController: UIViewController {
    let ads: SceneAds
    let status = UILabel()
    private let rewards = UILabel()
    private var earnedCount = 0
    init(ads: SceneAds) { self.ads = ads; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemBackground; status.text = "Unity Ads test mode"; status.numberOfLines = 0
        let stack = UIStackView(); stack.axis = .vertical; stack.spacing = 20; stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(status)
        rewards.text = "Rewards earned: 0"; stack.addArrangedSubview(rewards)
        for (title, action) in [("Prepare interstitial", #selector(prepareInterstitial)), ("Show interstitial", #selector(showInterstitial)), ("Prepare reward", #selector(prepareReward)), ("Show reward", #selector(showReward))] {
            let button = UIButton(type: .system); button.setTitle(title, for: .normal); button.addTarget(self, action: action, for: .touchUpInside); stack.addArrangedSubview(button)
        }
        view.addSubview(stack); NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24), stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24), stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24)])
    }
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); _ = ads.registerAnchor(self) }
    @objc func prepareInterstitial() { Task { status.text = await ads.prepare(DemoComposition.interstitial) ? "Interstitial ready" : "Interstitial unavailable" } }
    @objc func showInterstitial() { Task { status.text = String(describing: await ads.presentIfReady(DemoComposition.interstitial, opportunity: .init(), from: self)) } }
    @objc func prepareReward() { Task { status.text = await ads.prepare(DemoComposition.rewarded) ? "Reward ready" : "Reward unavailable" } }
    @objc func showReward() { Task { _ = await ads.presentRewardedIfReady(DemoComposition.rewarded, opportunity: .init(), from: self, onRewardDeliveryFinished: { [weak self] in self?.status.text = (self?.status.text ?? "") + " · Reward callbacks finished" }, onReward: { [weak self] receipt in guard let self else { return }; earnedCount += 1; rewards.text = "Rewards earned: \(earnedCount)"; status.text = "Earned \(receipt.reward.type)" }) } }
}
