// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "iAdUnityAds", platforms: [.iOS(.v18)], products: [.library(name: "UnityAdsAdapter", type: .static, targets: ["UnityAdsAdapter"])], dependencies: [
    .package(url: "https://github.com/Prince2k3/iad.git", exact: "0.5.0"),
    .package(url: "https://github.com/Unity-Technologies/Unity-Ads-Swift-Package", exact: "4.22.0")
], targets: [.target(name: "UnityAdsAdapter", dependencies: [.product(name: "AdCore", package: "iad"), .product(name: "AdRuntime", package: "iad"), .product(name: "UnityAds", package: "Unity-Ads-Swift-Package")]), .testTarget(name: "UnityAdsAdapterTests", dependencies: ["UnityAdsAdapter", .product(name: "AdTesting", package: "iad")])], swiftLanguageModes: [.v6])
