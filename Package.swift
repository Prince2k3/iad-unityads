// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "iAdUnityAds", platforms: [.iOS(.v18)], products: [.library(name: "UnityAdsAdapter", type: .static, targets: ["UnityAdsAdapter"])], dependencies: [
    .package(name: "iAd", url: "https://github.com/Prince2k3/iad.git", revision: "8a2cf7ec6545b5bf62b39842c45218b7f67123c2"),
    .package(url: "https://github.com/Unity-Technologies/Unity-Ads-Swift-Package", exact: "4.22.0")
], targets: [.target(name: "UnityAdsAdapter", dependencies: [.product(name: "AdCore", package: "iAd"), .product(name: "AdRuntime", package: "iAd"), .product(name: "UnityAds", package: "Unity-Ads-Swift-Package")]), .testTarget(name: "UnityAdsAdapterTests", dependencies: ["UnityAdsAdapter", .product(name: "AdTesting", package: "iAd")])], swiftLanguageModes: [.v6])
